import Foundation

/// Judging a dependency folder (`node_modules`, `.venv`) by its project. The
/// folder itself only changes on an install, so on its own it looks abandoned
/// while the project is worked on every day.
extension NativeScanAdapter {
    /// Folders whose files are installed or generated, not worked on.
    private static let generatedFolders: Set<String> = [
        "node_modules", "vendor", "Pods", "__pycache__", "venv", "target", "build", "dist", "DerivedData",
        ".git", ".venv", ".tox", ".next", ".vite", ".turbo", ".angular", ".svelte-kit", ".parcel-cache", ".cache",
        ".build", ".gradle", ".terraform", ".zig-cache", ".pytest_cache", ".mypy_cache", ".ruff_cache",
    ]
    /// About a second and a half of reading.
    static let maxProjectEntries = 50_000

    /// The folder a dependency folder belongs to. Nil for other rules, and for one
    /// directly in the home folder, which would make the whole home its project.
    static func project(of path: String, rule: ScanRule) -> String? {
        guard rule.tags.contains("dependencies") else { return nil }
        let parent = (path as NSString).deletingLastPathComponent
        return parent == "/" || (NSHomeDirectory() + "/").hasPrefix(parent + "/") ? nil : parent
    }

    /// The latest of the item's `own` last use and, for a dependency folder, its
    /// project's newest file and last commit, checkout or pull. Folder dates don't
    /// count, because a cleanup changes them.
    ///
    /// Nil when part of the project couldn't be checked. No age condition matches
    /// then, so the folder keeps its rule's own rating.
    static func lastActivity(
        of path: String, rule: ScanRule, own: Date?, now: Date, maxEntries: Int = maxProjectEntries
    ) -> Date? {
        guard let project = project(of: path, rule: rule) else { return own }
        var newest = [own, lastGitActivity(for: project)].compactMap { $0 }.max()
        let dayAgo = now.addingTimeInterval(-86_400)
        let skipped = generatedFolders.union([(path as NSString).lastPathComponent])
        var unreadable = false
        guard let files = FileManager.default.enumerator(
            at: URL(fileURLWithPath: project),
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            errorHandler: { _, _ in
                unreadable = true
                return true
            }
        ) else { return nil }

        var checked = 0
        var isRecent: Bool { newest.map { $0 >= dayAgo } ?? false }
        while !isRecent, let file = files.nextObject() as? URL {
            checked += 1
            if checked > maxEntries { return nil }
            let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            if values?.isDirectory == true {
                if skipped.contains(file.lastPathComponent) { files.skipDescendants() }
            } else if file.lastPathComponent != ".DS_Store" {
                newest = [newest, values?.contentModificationDate].compactMap { $0 }.max()
            }
        }
        // Once something recent turned up, the rest doesn't matter.
        return unreadable && !isRecent ? nil : newest
    }

    /// Git appends to `logs/HEAD` on every commit, checkout and pull, and not on
    /// a fetch or a status check.
    private static func lastGitActivity(for project: String) -> Date? {
        let home = NSHomeDirectory()
        var folder = project
        while folder.count > 1, folder != home {
            let git = folder + "/.git"
            if let attributes = try? FileManager.default.attributesOfItem(atPath: git) {
                // In a worktree, `.git` is a one-line file naming the real folder, so a large one isn't read.
                let isSmall = (attributes[.size] as? Int ?? 0) < 8192
                let link = isSmall ? try? String(contentsOfFile: git, encoding: .utf8) : nil
                let target = link.flatMap { $0.hasPrefix("gitdir: ") ? String($0.dropFirst(8)) : nil }?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? git
                let log = (target.hasPrefix("/") ? target : "\(folder)/\(target)") + "/logs/HEAD"
                return (try? FileManager.default.attributesOfItem(atPath: log))?[.modificationDate] as? Date
            }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// Says what is using the item, and never leaves a used one rated safe.
    static func reviewingIfInUse(_ result: ScanResult, rule: ScanRule, pathUse: PathUseIndex) -> ScanResult {
        guard result.safety != .protected_,
              let note = pathUse.note(forFolder: project(of: result.path, rule: rule) ?? result.path)
        else { return result }
        var reviewed = result
        reviewed.safety = .review
        // The rule's own values: an override's "inactive" suffix and higher
        // confidence aren't true of an item in use.
        reviewed.confidence = rule.confidence
        reviewed.explanation = "\(rule.explanation) \(note)"
        return reviewed
    }
}
