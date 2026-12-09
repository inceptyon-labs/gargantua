import Foundation

/// Offers extension folders that no registry of their editor lists, holding back
/// anything that might still be in use (editor running with a recent registry
/// change, a process running from inside the folder) or that the user pinned.
public struct EditorExtensionResidueScanAdapter: ScanAdapter {
    public static let resultIDPrefix = "editor-extension-residue:"
    public static let category = "dev_artifacts"

    private let editors: [EditorDefinition]
    private let inventory: EditorExtensionInventory
    private let processes: any ProcessSnapshotProviding
    private let policy: StaleVersionRetentionPolicy
    private let categories: Set<String>?
    private let now: @Sendable () -> Date
    private let recentInstallWindow: TimeInterval

    public init(
        editors: [EditorDefinition],
        inventory: EditorExtensionInventory = EditorExtensionInventory(),
        processes: any ProcessSnapshotProviding = DefaultProcessSnapshotProvider(),
        pinnedPaths: Set<String> = [],
        categories: Set<String>? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        recentInstallWindow: TimeInterval = 600
    ) {
        self.now = now
        self.recentInstallWindow = recentInstallWindow
        self.editors = editors
        self.inventory = inventory
        self.processes = processes
        self.policy = StaleVersionRetentionPolicy(pinnedPaths: pinnedPaths)
        self.categories = categories
    }

    public static func loadDefaults(
        categories: Set<String>? = nil,
        pinnedPaths: Set<String> = []
    ) -> EditorExtensionResidueScanAdapter {
        EditorExtensionResidueScanAdapter(
            editors: EditorDefinition.defaults(),
            pinnedPaths: pinnedPaths,
            categories: categories
        )
    }

    public func scan(progress: ScanProgress?) async throws -> [ScanResult] {
        guard categories == nil || categories?.contains(Self.category) == true else { return [] }
        let samples = processes.snapshot()
        // An empty snapshot means enumeration failed; running editors can't be ruled out.
        guard !samples.isEmpty else { return [] }
        let current = now()
        let taken = editors.map { ($0, inventory.snapshot(for: $0)) }
        var groupOrder: [String] = []
        var groups: [String: [(editor: EditorDefinition, snapshot: EditorExtensionSnapshot?)]] = [:]
        for (editor, snapshot) in taken {
            let key = editor.extensionsDirectory.resolvingSymlinksInPath().path
            if groups[key] == nil { groupOrder.append(key) }
            groups[key, default: []].append((editor, snapshot))
        }
        return groupOrder.flatMap { key -> [ScanResult] in
            let members = groups[key] ?? []
            let snapshots = members.compactMap(\.snapshot)
            guard snapshots.count == members.count,
                  let snapshot = members.count == 1 ? snapshots.first : EditorExtensionSnapshot.merged(snapshots)
            else { return [] }
            let starts = members.compactMap { Self.runningStart(of: $0.editor, in: samples) }
            let start = starts.min()
            return snapshot.folders
                .filter { !snapshot.registeredFolderNames.contains($0.folderName.lowercased()) }
                .compactMap { makeResult(folder: $0, snapshot: snapshot, start: start, samples: samples,
                                         clock: (current, recentInstallWindow)) }
        }
    }
}

private extension EditorExtensionResidueScanAdapter {
    static func runningStart(of editor: EditorDefinition, in samples: [RawProcessSample]) -> UInt64? {
        // Matches "X.app" and Finder-style copies such as "X 2.app", but not nested helper apps.
        let patterns = editor.appBundleNames.compactMap { name -> NSRegularExpression? in
            let base = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            return try? NSRegularExpression(
                pattern: "/" + NSRegularExpression.escapedPattern(for: base) + "( [0-9]+)?\\.app/Contents/MacOS/"
            )
        }
        return samples
            .filter { sample in
                guard let path = sample.executablePath else { return false }
                let range = NSRange(path.startIndex..., in: path)
                return patterns.contains { $0.firstMatch(in: path, range: range) != nil }
            }
            .map(\.startTimeUnixSeconds)
            .min()
    }

    static func isHeldBack(
        folder: EditorExtensionFolder,
        snapshot: EditorExtensionSnapshot,
        start: UInt64?,
        samples: [RawProcessSample],
        clock: (now: Date, window: TimeInterval)
    ) -> Bool {
        let prefixes = [folder.url.path + "/", folder.url.resolvingSymlinksInPath().path + "/"]
        if samples.contains(where: { sample in
            sample.executablePath.map { path in prefixes.contains { path.hasPrefix($0) } } == true
        }) { return true }
        // The editor moves a new folder into place before it writes extensions.json.
        guard let created = (try? folder.url.resourceValues(forKeys: [.creationDateKey]))?.creationDate else { return true }
        if created.timeIntervalSince(clock.now) > -clock.window { return true }
        guard let start else { return false }
        if created.timeIntervalSince1970 >= Double(start) { return true }
        if snapshot.registryCount > 1 {
            // Another profile's window may still have it loaded; per-ID stamps can't show that.
            guard let modified = snapshot.registryModifiedAt else { return true }
            return modified.timeIntervalSince1970 >= Double(start)
        }
        if let entry = snapshot.registeredIDs[folder.extensionID] {
            guard let stamp = entry else { return true }
            return stamp / 1000 >= Int64(start)
        }
        guard let modified = snapshot.registryModifiedAt else { return true }
        return modified.timeIntervalSince1970 >= Double(start)
    }

    func makeResult(
        folder: EditorExtensionFolder,
        snapshot: EditorExtensionSnapshot,
        start: UInt64?,
        samples: [RawProcessSample],
        clock: (now: Date, window: TimeInterval)
    ) -> ScanResult? {
        let path = folder.url.path
        guard !policy.isPinned(path: path),
              !Self.isHeldBack(folder: folder, snapshot: snapshot, start: start, samples: samples, clock: clock)
        else { return nil }
        let size = DirectorySizeScanner.directorySize(at: path).totalSize
        guard size > 0 else { return nil }

        let editor = snapshot.editor
        let registeredVersion = snapshot.registeredVersions[folder.extensionID]
        let safety: SafetyLevel
        let confidence: Int
        let explanation: String
        if snapshot.obsoleteFolderNames.contains(folder.folderName.lowercased()) {
            safety = .safe
            confidence = 92
            let suffix = registeredVersion.map { " The registered version is \($0)." } ?? ""
            explanation = "\(editor.displayName) already marked this folder for deletion "
                + "(it is listed in .obsolete) and no longer loads it." + suffix
        } else if snapshot.registeredIDs[folder.extensionID] != nil {
            safety = .review
            confidence = 85
            let which = folder.version.isEmpty ? "this folder" : "this \(folder.version) folder"
            explanation = "\(editor.displayName) now uses \(folder.displayName) \(registeredVersion ?? "a newer version"); "
                + "\(which) is no longer registered."
        } else {
            safety = .review
            confidence = 75
            explanation = "\(folder.displayName) was uninstalled from \(editor.displayName); the folder was left behind."
        }

        let values = try? folder.url.resourceValues(forKeys: [.contentAccessDateKey, .contentModificationDateKey])
        return ScanResult(
            id: Self.resultIDPrefix + "\(editor.id):" + Self.sanitizedID(folder.folderName),
            name: "\(editor.displayName) — \(folder.displayName) \(folder.version)"
                .trimmingCharacters(in: .whitespaces),
            path: path,
            size: size,
            safety: safety,
            confidence: confidence,
            explanation: explanation,
            source: SourceAttribution(name: editor.displayName),
            lastAccessed: values?.contentAccessDate ?? values?.contentModificationDate,
            category: Self.category,
            tags: ["developer", "editor-extension", StaleVersionScanAdapter.staleVersionsTag, editor.id].sorted(),
            regenerates: false
        )
    }

    static func sanitizedID(_ raw: String) -> String {
        let mapped = raw.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : "-"
        }
        return String(mapped).split(separator: "-").joined(separator: "-").lowercased()
    }
}
