import Foundation

public struct RetentionEvidence: Sendable {
    public let file: FileEvidence
    public let reason: String
}

extension ScanReport {
    public func retentionEvidence(in folder: URL, excluding candidates: [CleanupCandidate],
                                  question: String, limit: Int = 12) -> [RetentionEvidence] {
        let exclusions = Set(candidates.map { $0.finding.url.path })
        let prefix = folder.path + "/"
        let terms = Set(question.lowercased().split { !$0.isLetter && !$0.isNumber }
            .filter { $0.count >= 3 })
            .subtracting(["the", "what", "which", "should", "keep", "about", "file", "files", "folder", "please"])
        let items = inventory.compactMap { file -> (RetentionEvidence, Int)? in
            guard !file.isDirectory, file.url.path.hasPrefix(prefix), !exclusions.contains(file.url.path),
                  !file.url.pathComponents.contains(where: GeneratedFolder.names.contains) else { return nil }
            let path = String(file.url.path.dropFirst(prefix.count)).lowercased()
            let name = file.url.lastPathComponent.lowercased()
            let matches = terms.reduce(0) { $0 + (path.contains($1) ? 1 : 0) }
            let reason: String
            let score: Int
            if duplicateKeepers.contains(file.url) {
                reason = "This is the verified copy to retain if you remove its duplicate."
                score = 5
            } else if file.insideProject && (name.hasPrefix("readme") || ScanEngine.projectMarkers.contains(file.url.lastPathComponent)) {
                reason = "Project documentation or a project manifest. Its location matters."
                score = 4
            } else if file.nameSuggestsRecord {
                reason = "The name suggests it could be a record you need."
                score = 4
            } else if file.insideProject {
                reason = "Part of a detected project. The scan found no replaceable copy."
                score = 2
            } else {
                reason = "The scan found no verified replacement for this file."
                score = 1
            }
            return (RetentionEvidence(file: file, reason: reason), score + 10 * matches)
        }
        return items.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.file.modified != $1.0.file.modified { return $0.0.file.modified > $1.0.file.modified }
            return $0.0.file.url.path < $1.0.file.url.path
        }.prefix(max(0, limit)).map(\.0)
    }
}

public struct CleanupPlanDecision: Decodable, Sendable {
    public enum Disposition: String, Decodable, Sendable { case keep, review, trash }
    public let id: Int
    public let disposition: Disposition
    public let reason: String

    public init(id: Int, disposition: Disposition, reason: String) {
        self.id = id
        self.disposition = disposition
        self.reason = reason
    }

    public static func validate(_ decisions: [Self], candidateIDs: Set<Int>, inventoryIDs: Set<Int>,
                                keepOnly: Bool) -> [Self] {
        let knownIDs = candidateIDs.union(inventoryIDs)
        let protected = Set(decisions.filter { $0.disposition == .keep }.map(\.id))
        var shown: Set<Int> = []
        return decisions.filter { decision in
            guard knownIDs.contains(decision.id) else { return false }
            if decision.disposition != .keep {
                guard !keepOnly, !protected.contains(decision.id), candidateIDs.contains(decision.id) else { return false }
            }
            return shown.insert(decision.id).inserted
        }
    }

    public static func requestsKeepGuidance(_ input: String) -> Bool {
        let words = input.lowercased().split { !$0.isLetter && !$0.isNumber }
        return !Set(words).isDisjoint(with: ["keep", "preserve", "retain", "protect"])
    }

    public static func asksWhatToKeep(_ input: String) -> Bool {
        let normalized = input.lowercased().replacingOccurrences(of: "’", with: "'")
        let words = Set(normalized.split { !$0.isLetter && !$0.isNumber })
        let stopsRemoval = ["no removals", "not ready to remove", "not ready to delete",
                            "don't remove anything", "do not remove anything", "don't delete anything",
                            "do not delete anything", "keep everything"]
        if stopsRemoval.contains(where: normalized.contains) { return true }
        return !words.isDisjoint(with: ["what", "which"]) && requestsKeepGuidance(input)
            && words.isDisjoint(with: ["remove", "delete", "trash", "discard"])
    }
}
