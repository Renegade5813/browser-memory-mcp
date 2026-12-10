import Foundation

public enum Category: String, Codable, CaseIterable, Sendable {
    case duplicate, buildOutput, installer, organize, manualTrash

    public var title: String {
        switch self {
        case .duplicate: "Exact duplicates"
        case .buildOutput: "Generated files"
        case .installer: "Installers to review"
        case .organize: "Files to organize"
        case .manualTrash: "Manually selected files"
        }
    }
}

enum Verification: Codable, Sendable {
    case regular(Stamp)
    case duplicate(stamp: Stamp, keeper: URL, digest: String)
    case generated(stamp: Stamp, digest: String)
}

public struct Finding: Identifiable, Codable, Sendable {
    public let id: UUID
    public let url: URL
    public let category: Category
    public let bytes: Int64
    public let reason: String
    public let detail: String
    public let suggestedFolder: String?
    public let requiresManualReview: Bool
    let verification: Verification

    public var organizationDestination: String? {
        guard category == .organize, let suggestedFolder else { return nil }
        return "Organized/\(suggestedFolder)"
    }

    public var organizationAdvice: String? {
        organizationDestination.map { destination in
            "Moving it to \(destination) is optional. It keeps the file and its contents. If a shortcut or app expects the old location, leave it there or update the reference after moving it."
        }
    }

    public func answersBasicOrganizationQuestion(_ question: String) -> Bool {
        guard let destination = organizationDestination else { return false }
        let query = question.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?.!"))
        let folders = [destination.lowercased(), suggestedFolder?.lowercased()].compactMap { $0 }
        let suffix = folders.first { query.hasSuffix(" to " + $0) }
        let subject = suffix.map { String(query.dropLast($0.count + 4)) } ?? query
        return subject.wholeMatch(of: /(?:should|can|do) (?:i|we) (?:(?:need|have) to )?(?:move|organize) (?:it|this|this file|the file)/) != nil
    }

    public var keeper: URL? {
        if case .duplicate(_, let keeper, _) = verification { return keeper }
        return nil
    }

    init(url: URL, category: Category, bytes: Int64, reason: String, detail: String,
         suggestedFolder: String? = nil, requiresManualReview: Bool = false, verification: Verification) {
        self.id = UUID()
        self.url = url
        self.category = category
        self.bytes = bytes
        self.reason = reason
        self.detail = detail
        self.suggestedFolder = suggestedFolder
        self.requiresManualReview = requiresManualReview
        self.verification = verification
    }
}

public struct ScanReport: Sendable {
    public let root: URL
    public let scannedFiles: Int
    public let scannedBytes: Int64
    public let skipped: Int
    public let findings: [Finding]
    public let inventory: [FileEvidence]
    let duplicateKeepers: Set<URL>

    private var storageFindings: [Finding] {
        findings.filter { ($0.category == .duplicate || $0.category == .buildOutput) && $0.bytes > 0 && !$0.requiresManualReview }
    }

    public var reclaimableBytes: Int64 {
        storageFindings.reduce(0) { $0 + $1.bytes }
    }

    public func pickStorage(goalBytes: Int64) -> [Finding] {
        guard goalBytes > 0 else { return [] }
        var remaining = goalBytes
        var selection: [Finding] = []
        for finding in storageFindings.sorted(by: { $0.bytes > $1.bytes }) {
            selection.append(finding)
            remaining -= finding.bytes
            if remaining <= 0 { break }
        }
        return selection
    }

    public func organizationSuggestion(for file: FileEvidence) -> Finding? {
        findings.first { $0.category == .organize && $0.url.path == file.url.path }
    }

    public func pickOrganization() -> [Finding] {
        findings.filter { $0.category == .organize }
    }
}

public struct CompletedAction: Identifiable, Codable, Sendable {
    public let id: UUID
    public let original: URL
    public let destination: URL
    public let category: Category
    public let date: Date
    let root: URL
    let stamp: Stamp
    let originalParent: Stamp
}

public struct ActionOutcome: Identifiable, Sendable {
    public var id: UUID { finding.id }
    public let finding: Finding
    public let action: CompletedAction?
    public let error: String?
}

public enum CleanupError: LocalizedError {
    case invalidRoot, outsideFolder, changed, occupied, noKeeper, invalidBuild, invalidDestination, missingTrashLocation

    public var errorDescription: String? {
        switch self {
        case .invalidRoot: "Choose a specific folder such as Downloads, Desktop, or a project."
        case .outsideFolder: "This item is outside the selected folder or uses a symbolic link."
        case .changed: "This item changed after the scan. Scan again before moving it."
        case .occupied: "A file already exists at the destination. It was kept."
        case .noKeeper: "The matching copy changed or disappeared. This file was kept."
        case .invalidBuild: "The generated folder could no longer be verified. It was kept."
        case .invalidDestination: "The destination is outside the expected folder or uses a symbolic link."
        case .missingTrashLocation: "macOS moved this item to Trash without returning a location. Restore it in Finder."
        }
    }
}
