import Foundation

public struct CleanupCandidate: Sendable {
    public let finding: Finding
    public let modified: Date
    public let reviewOnly: Bool

    public func requiresReview(lastUsed: Date?, now: Date = .now) -> Bool {
        reviewOnly || (finding.category != .buildOutput && usedRecently(lastUsed, now: now))
    }
}

extension ScanReport {
    public func cleanupCandidates(in folder: URL, now: Date = .now) -> [CleanupCandidate] {
        guard folder.path == root.path || fileTree.item(at: folder)?.isDirectory == true
            || fileTree.item(at: URL(fileURLWithPath: folder.path, isDirectory: true))?.isDirectory == true else { return [] }

        let prefix = folder.path + "/"
        let scopedItems = inventory.filter {
            $0.url.path.hasPrefix(prefix) || ($0.isDirectory && $0.url.path == folder.path)
        }
        let byPath = Dictionary(uniqueKeysWithValues: scopedItems.map { ($0.url.path, $0) })
        let staleDate = now.addingTimeInterval(-30 * 86_400)
        let scored = findings.compactMap { finding -> CleanupCandidate? in
            guard let item = byPath[finding.url.path] else { return nil }
            switch finding.category {
            case .duplicate:
                return CleanupCandidate(finding: finding, modified: item.modified, reviewOnly: false)
            case .buildOutput:
                guard !finding.requiresManualReview else { return nil }
                return CleanupCandidate(finding: finding, modified: item.modified, reviewOnly: false)
            case .installer:
                guard item.modified <= staleDate else { return nil }
                return CleanupCandidate(finding: finding, modified: item.modified, reviewOnly: true)
            default: return nil
            }
        }
        let knownPaths = Set(scored.map { $0.finding.url.path })
        let temporary = scopedItems.compactMap { item -> CleanupCandidate? in
            guard !knownPaths.contains(item.url.path), !duplicateKeepers.contains(item.url),
                  item.isStaleTemporaryFile(now: now),
                  let finding = manualTrashFinding(for: item) else { return nil }
            return CleanupCandidate(finding: finding, modified: item.modified, reviewOnly: false)
        }
        return (scored + temporary).sorted {
            if $0.reviewOnly != $1.reviewOnly { return !$0.reviewOnly }
            if $0.finding.bytes != $1.finding.bytes { return $0.finding.bytes > $1.finding.bytes }
            return $0.finding.url.path < $1.finding.url.path
        }
    }
}

extension FileEvidence {
    func isStaleTemporaryFile(now: Date) -> Bool {
        !isDirectory && !insideProject && !nameSuggestsRecord && stamp.links == 1
            && ["tmp", "temp", "crdownload", "part"].contains(url.pathExtension.lowercased())
            && modified <= now.addingTimeInterval(-30 * 86_400)
    }
}
