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
        if lastUsed == nil { reasons.append("Spotlight has no last-used date for this item.") }
        let name = file.url.deletingPathExtension().lastPathComponent.lowercased()
        let words = Set(name.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let recordWords: Set<String> = ["tax", "passport", "contract", "lease", "deed", "will", "transcript", "invoice", "receipt"]
        let possibleRecord = !file.isDirectory && !words.isDisjoint(with: recordWords)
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

private func usedRecently(_ date: Date?, now: Date) -> Bool {
    guard let date else { return false }
    return date <= now && now.timeIntervalSince(date) <= 30 * 86_400
}
