import Foundation

public struct FileEvidence: Identifiable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let bytes: Int64
    public let modified: Date
    public let isDirectory: Bool
    public let insideProject: Bool
    let stamp: Stamp

    init(url: URL, stamp: Stamp, bytes: Int64, insideProject: Bool) {
        self.url = url
        self.stamp = stamp
        self.bytes = bytes
        self.modified = Date(timeIntervalSince1970: Double(stamp.modified))
        self.isDirectory = stamp.kind == .directory
        self.insideProject = insideProject
    }

    var nameSuggestsRecord: Bool {
        guard !isDirectory else { return false }
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        let words = Set(stem.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        return !words.isDisjoint(with: ["tax", "passport", "contract", "lease", "deed", "will", "transcript", "invoice", "receipt"])
    }

}

public struct FileAssessment: Sendable {
    public let verdict: String
    public let reasons: [String]
}

public struct DuplicateAdvice: Sendable {
    public let recommendation: String
    public let reason: String
    public let check: String
}

extension ScanReport {
    public func duplicateAdvice(for file: FileEvidence, lastUsed: Date?, now: Date = .now) -> DuplicateAdvice? {
        if duplicateKeepers.contains(file.url) {
            return DuplicateAdvice(
                recommendation: "Keep this copy",
                reason: "Clear Desk selected this file as the copy to retain.",
                check: "Review the other copy if you want to free space."
            )
        }
        guard let keeper = findings.first(where: { $0.url.path == file.url.path })?.keeper else { return nil }
        let recentlyUsed = usedRecently(lastUsed, now: now)
        let match = "At scan time, the file contents matched “\(keeper.lastPathComponent)” exactly."
        return DuplicateAdvice(
            recommendation: recentlyUsed ? "Review before removing" : "Cleanup candidate",
            reason: recentlyUsed ? "\(match) Spotlight reports that you used this item in the last 30 days." : match,
            check: "Keep “\(keeper.lastPathComponent)” and check whether a shortcut, workflow, or app relies on this path."
        )
    }

    public func manualTrashFinding(for file: FileEvidence) -> Finding? {
        guard !file.isDirectory, file.url.path.hasPrefix(root.path + "/") else { return nil }
        return Finding(url: file.url, category: .manualTrash, bytes: file.stamp.allocated,
                       reason: "You selected this file for Trash.",
                       detail: "You can restore it from Action History while it remains in Trash.",
                       requiresManualReview: true, verification: .regular(file.stamp))
    }

    public func assess(_ file: FileEvidence, lastUsed: Date?, now: Date = .now) -> FileAssessment {
        let finding = findings.first { $0.url.path == file.url.path }
        var reasons: [String] = []
        let recentlyUsed = usedRecently(lastUsed, now: now)
        if recentlyUsed { reasons.append("Spotlight reports use within the last 30 days.") }
        if lastUsed == nil && !file.isDirectory { reasons.append("Spotlight has no last-used date for this item.") }
        let possibleRecord = file.nameSuggestsRecord
        if possibleRecord { reasons.append("The name suggests this could be a record worth retaining.") }
        let verdict: String
        if duplicateKeepers.contains(file.url) {
            verdict = "Keep"
            reasons.append("Clear Desk designated this file as the copy to keep.")
        } else if recentlyUsed {
            verdict = "Likely keep"
            reasons.append("Recent use suggests this path may still matter.")
        } else if finding?.category == .duplicate || (finding?.category == .buildOutput && finding?.requiresManualReview == false) {
            verdict = "Cleanup candidate"
            if finding?.category == .duplicate {
                reasons.append("Check whether anything relies on this file’s location.")
            }
        } else if finding?.category == .installer || finding?.category == .buildOutput {
            verdict = "Review first"
        } else if file.isStaleTemporaryFile(now: now) {
            verdict = "Cleanup candidate"
            reasons.append("This looks like an old temporary file outside a detected project. Check whether its download or app still needs it.")
        } else if possibleRecord || file.insideProject || file.modified >= now.addingTimeInterval(-30 * 86_400) {
            verdict = "Likely keep"
            if file.insideProject { reasons.append("This file is inside a project detected by a manifest or version-control marker.") }
            if file.modified >= now.addingTimeInterval(-30 * 86_400) { reasons.append("This file was modified within the last 30 days.") }
        } else {
            verdict = "Keep until reviewed"
            reasons.append("The scan found no verified replacement. Age alone cannot establish importance.")
        }
        if let finding { reasons.append(contentsOf: [finding.reason, finding.detail]) }
        return FileAssessment(verdict: verdict, reasons: reasons)
    }
}

func usedRecently(_ date: Date?, now: Date) -> Bool {
    guard let date else { return false }
    return date <= now && now.timeIntervalSince(date) <= 30 * 86_400
}

public struct FolderAdvice: Sendable {
    public let summary: String
    public let answer: String
}

extension ScanReport {
    public func folderAdvice(for folder: FileEvidence) -> FolderAdvice? {
        guard folder.isDirectory else { return nil }
        switch fileTree.folderContents(at: folder.id) {
        case .package:
            return FolderAdvice(summary: "Package contents were not inspected.",
                                answer: "Keep this package until you know which app or project it belongs to. You can inspect it in Finder.")
        case .unreadable:
            return FolderAdvice(summary: "The folder could not be read.",
                                answer: "Review this folder in Finder before removing it. Clear Desk couldn’t inspect its contents.")
        case .accessible:
            break
        }

        let children = fileTree.children(of: folder.url)
        let files = children.filter { !$0.item.isDirectory }
        let folders = children.count - files.count
        let summary = "\(files.count) visible files and \(folders) visible subfolders."
        if let generated = findings.first(where: { $0.url.path == folder.url.path && $0.category == .buildOutput }) {
            if generated.requiresManualReview {
                return FolderAdvice(summary: summary, answer: "\(summary) \(generated.reason) Review its contents and confirm how you would recreate them before clearing it.")
            }
            return FolderAdvice(summary: summary, answer: "\(summary) \(generated.reason) It’s a cleanup candidate if you can rebuild it and there are no local changes you need.")
        }
        if folder.insideProject || children.contains(where: { ScanEngine.projectMarkers.contains($0.item.url.lastPathComponent) }) {
            let examples = files.prefix(3).map { $0.item.url.lastPathComponent }.joined(separator: ", ")
            let evidence = examples.isEmpty ? summary : "\(summary) Visible files include \(examples)."
            return FolderAdvice(summary: summary,
                                answer: "Keep the project folder in place. \(evidence) Review individual files if you want to clear space.")
        }
        if children.isEmpty {
            return FolderAdvice(summary: summary, answer: "The scan found no visible contents. Check Finder for hidden items and whether an app expects this folder before removing it.")
        }
        return FolderAdvice(summary: summary,
                            answer: "\(summary) Review the files individually. The scan doesn’t establish that they can all be replaced.")
    }
}
