import Foundation

/// Judging a dependency folder (`node_modules`, `.venv`) by its project. The
/// folder itself only changes on an install, so on its own it looks abandoned
/// while the project is worked on every day.
extension NativeScanAdapter {
    /// Folders whose files are installed or generated, not worked on.
    private static let generatedFolders: Set<String> = [
        "node_modules", "vendor", "Pods", "__pycache__", "venv", "target", "build", "dist", "DerivedData",
    ]
    private static let maxProjectFiles = 2000

    /// The folder a dependency folder belongs to. Nil for other rules, and for one
    /// directly in the home folder, which would make the whole home its project.
    static func project(of path: String, rule: ScanRule) -> String? {
        guard rule.tags.contains("dependencies") else { return nil }
        let parent = (path as NSString).deletingLastPathComponent
        return parent == "/" || (NSHomeDirectory() + "/").hasPrefix(parent + "/") ? nil : parent
    }

    /// When the project last changed: its newest file, or its last commit,
    /// checkout or pull. Folder dates don't count, because a cleanup changes them.
    static func projectActivity(of path: String, rule: ScanRule, now: Date) -> Date? {
        guard let project = project(of: path, rule: rule) else { return nil }
        var newest = lastGitActivity(for: project)
        let dayAgo = now.addingTimeInterval(-86_400)
        guard let files = FileManager.default.enumerator(
            at: URL(fileURLWithPath: project),
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return newest }

        var checked = 0
        while checked < maxProjectFiles, newest.map({ $0 < dayAgo }) ?? true, let file = files.nextObject() as? URL {
            let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            if values?.isDirectory == true {
                if generatedFolders.contains(file.lastPathComponent) { files.skipDescendants() }
                continue
            }
            checked += 1
            newest = [newest, values?.contentModificationDate].compactMap { $0 }.max()
        }
        return newest
    }

    /// Git appends to `logs/HEAD` on every commit, checkout and pull, and not on
    /// a fetch or a status check.
    private static func lastGitActivity(for project: String) -> Date? {
        let home = NSHomeDirectory()
        var folder = project
        while folder.count > 1, folder != home {
            let git = folder + "/.git"
            if FileManager.default.fileExists(atPath: git) {
                // In a worktree, `.git` is a file naming the real folder.
                let link = (try? String(contentsOfFile: git, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
                let target = link.flatMap { $0.hasPrefix("gitdir: ") ? String($0.dropFirst(8)) : nil } ?? git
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
        // Without the override's "inactive" suffix, which isn't true of an item in use.
        reviewed.explanation = "\(rule.explanation) \(note)"
        return reviewed
    }
}
