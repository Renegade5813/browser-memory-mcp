import Foundation
import Testing
@testable import ClearDeskCore

private func fixture(_ work: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    try work(root)
}

private func write(_ root: URL, _ path: String, _ text: String) throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

@Test func scansExactlyAndPlansSeparateActions() throws {
    try fixture { root in
        try write(root, "flight.pdf", "same bytes")
        try write(root, "flight copy.pdf", "same bytes")
        try write(root, "lease.pdf", "unique")
        try write(root, "Installer.dmg", "manual review")
        try write(root, "App/package.json", "{}")
        try write(root, "App/node_modules/.package-lock.json", "{}")
        try write(root, "App/node_modules/pkg/dist/data.js", String(repeating: "x", count: 20_000))
        try write(root, "Mystery/node_modules/keep.txt", "not verified")
        let report = try ScanEngine().scan(root)
        #expect(report.findings.filter { $0.category == .duplicate }.count == 1)
        #expect(report.findings.filter { $0.category == .buildOutput }.map(\.url.lastPathComponent) == ["node_modules"])
        #expect(report.findings.filter { $0.category == .installer }.count == 1)
        #expect(report.pickStorage(goalBytes: Int64.max).allSatisfy { $0.category != .installer })
        let organized = report.pickOrganization()
        let lease = try #require(report.inventory.first { $0.url.lastPathComponent == "lease.pdf" })
        #expect(report.assess(lease, lastUsed: .now).verdict == "Likely keep")
        let suggestion = try #require(report.organizationSuggestion(for: lease))
        #expect(suggestion.organizationDestination == "Organized/Documents")
        #expect(!report.pickStorage(goalBytes: .max).contains { $0.url == lease.url })
        #expect(organized.contains { $0.url.lastPathComponent == "lease.pdf" && $0.suggestedFolder == "Documents" })
        #expect(!organized.contains { $0.url.path.contains("node_modules") })
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("flight.pdf").path))
    }
}

@Test func refusesLinkedAndChangedFilesAndNeverOverwrites() throws {
    try fixture { root in
        try write(root, "note.pdf", "a note")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias.pdf"),
                                                   withDestinationURL: root.appendingPathComponent("note.pdf"))
        let report = try ScanEngine().scan(root)
        #expect(!report.findings.contains { $0.url.lastPathComponent == "alias.pdf" })
        let candidate = try #require(report.pickOrganization().first)
        try write(root, "note.pdf", "different, longer content")
        let stale = CleanupExecutor().apply([candidate], under: root)
        #expect(stale.first?.error != nil)
        let rescanned = try ScanEngine().scan(root)
        try write(root, "Organized/Documents/note.pdf", "existing copy with its own data")
        let collision = CleanupExecutor().apply(rescanned.pickOrganization(), under: root)
        #expect(collision.first?.action == nil)
        let existing = try String(contentsOf: root.appendingPathComponent("Organized/Documents/note.pdf"), encoding: .utf8)
        #expect(existing == "existing copy with its own data")
    }
}

@Test func verifiesDuplicateKeeperBeforeMoving() throws {
    try fixture { root in
        try write(root, "source.pdf", "same payload")
        try write(root, "source copy.pdf", "same payload")
        let report = try ScanEngine().scan(root)
        let duplicate = try #require(report.findings.first { $0.category == .duplicate })
        let keeper = try #require(duplicate.keeper)
        try Data("edited".utf8).write(to: keeper)
        let outcome = CleanupExecutor().apply([duplicate], under: root)
        #expect(outcome.first?.error != nil)
        #expect(FileManager.default.fileExists(atPath: duplicate.url.path))
    }
}

@Test func movesAndRestoresFilesAndNeverReplacesOriginalOnUndo() throws {
    try fixture { root in
        try write(root, "schedule.pdf", "important file")
        let report = try ScanEngine().scan(root)
        let worker = CleanupExecutor()
        let moved = try #require(worker.apply(report.pickOrganization(), under: root).first?.action)
        #expect(FileManager.default.fileExists(atPath: moved.destination.path))
        #expect(!FileManager.default.fileExists(atPath: moved.original.path))
        try write(root, "schedule.pdf", "replacement that must be kept")
        #expect(throws: (any Error).self) { try worker.undo(moved) }
        try FileManager.default.removeItem(at: moved.original)
        try worker.undo(moved)
        let restored = try String(contentsOf: moved.original, encoding: .utf8)
        #expect(restored == "important file")
    }
}

@Test func cannotApplyAReviewFromAnotherFolder() throws {
    try fixture { root in
        try write(root, "receipt.pdf", "content")
        let report = try ScanEngine().scan(root)
        let other = root.appendingPathComponent("Another", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        #expect(CleanupExecutor().apply(report.pickOrganization(), under: other).first?.error != nil)
    }
}

@Test func checksGeneratedContentsAgainBeforeMoving() throws {
    try fixture { root in
        try write(root, "Example/Package.swift", "// Demo manifest")
        try write(root, "Example/.build/workspace-state.json", "{}")
        try write(root, "Example/.build/nested/output", "original generated file")
        let report = try ScanEngine().scan(root)
        let candidate = try #require(report.findings.first { $0.category == .buildOutput })
        try write(root, "Example/.build/nested/output", "edited after scanning")
        let outcomes = CleanupExecutor().apply([candidate], under: root)
        #expect(outcomes.first?.error != nil)
        #expect(FileManager.default.fileExists(atPath: candidate.url.path))
    }
}

@Test func restoresAnExactDuplicateFromMacOSTrash() throws {
    try fixture { root in
        try write(root, "Demo Original.txt", "synthetic payload for Trash test")
        try write(root, "Demo Original Copy.txt", "synthetic payload for Trash test")
        let report = try ScanEngine().scan(root)
        let duplicate = try #require(report.findings.first { $0.category == .duplicate })
        let executor = CleanupExecutor()
        let outcome = try #require(executor.apply([duplicate], under: root).first)
        #expect(outcome.error == nil)
        let action = try #require(outcome.action)
        #expect(action.destination.pathComponents.contains(".Trash") || action.destination.pathComponents.contains(".Trashes"))
        #expect(!FileManager.default.fileExists(atPath: action.original.path))
        try executor.undo(action)
        #expect(try String(contentsOf: action.original, encoding: .utf8) == "synthetic payload for Trash test")
    }
}

@Test func neverOffersBothCopiesOfAnInstallerForRemoval() throws {
    try fixture { root in
        try write(root, "Driver.dmg", "synthetic installer")
        try write(root, "Driver Copy.dmg", "synthetic installer")
        let findings = try ScanEngine().scan(root).findings
        #expect(findings.map(\.category) == [.duplicate])
    }
}

@Test func leavesDependencyFoldersWithManualReviewOutOfAutomaticPlan() throws {
    try fixture { root in
        try write(root, "App/package.json", "{}")
        try write(root, "App/package-lock.json", "{}")
        try write(root, "App/node_modules/private.patch", "hand-edited dependency")
        let report = try ScanEngine().scan(root)
        #expect(report.findings.first?.requiresManualReview == true)
        #expect(report.pickStorage(goalBytes: 1).isEmpty)
    }
}

@Test func neverMovesIntoASymbolicLinkDestination() throws {
    try fixture { root in
        try write(root, "Notes.txt", "stay here")
        let report = try ScanEngine().scan(root)
        let redirected = root.appendingPathComponent("Redirected", isDirectory: true)
        try FileManager.default.createDirectory(at: redirected, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Organized"), withDestinationURL: redirected)
        let result = CleanupExecutor().apply(report.pickOrganization(), under: root)
        #expect(result.first?.action == nil)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Notes.txt").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: redirected.path).isEmpty)
    }
}

@Test func stopsTheBatchIfWritingActionHistoryFails() throws {
    try fixture { root in
        try write(root, "Report.pdf", "a report")
        try write(root, "Picture.png", "a different item")
        let plan = try ScanEngine().scan(root).pickOrganization()
        let executor = CleanupExecutor()
        let result = executor.apply(plan, under: root) { _ in throw CocoaError(.fileWriteNoPermission) }
        #expect(result.count == 2)
        let first = try #require(result[0].action)
        #expect(result[0].error != nil)
        #expect(result[1].action == nil)
        #expect(FileManager.default.fileExists(atPath: result[1].finding.url.path))
        try executor.undo(first)
    }
}

@Test func advisorDistinguishesUsageImportanceAndCleanupEvidence() throws {
    try fixture { root in
        try write(root, "report.pdf", "verified duplicate")
        try write(root, "report copy.pdf", "verified duplicate")
        try write(root, "Organized/Documents/old lease.pdf", "unique")
        try write(root, "nested/data.unknown", "unique")
        let now = Date.now
        let old = now.addingTimeInterval(-365 * 86_400)
        for path in ["Organized/Documents/old lease.pdf", "nested/data.unknown"] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: root.appendingPathComponent(path).path)
        }
        let report = try ScanEngine().scan(root)
        func item(_ name: String) throws -> FileEvidence {
            try #require(report.inventory.first { $0.url.lastPathComponent == name })
        }
        let copy = try item("report copy.pdf")
        let keeper = try item("report.pdf")
        let lease = try item("old lease.pdf")
        let unknown = try item("data.unknown")
        #expect(report.assess(copy, lastUsed: old, now: now).verdict == "Cleanup candidate")
        #expect(report.assess(copy, lastUsed: now, now: now).verdict == "Likely keep")
        #expect(report.assess(keeper, lastUsed: nil, now: now).verdict == "Keep")
        #expect(report.assess(lease, lastUsed: nil, now: now).verdict == "Likely keep")
        #expect(report.assess(unknown, lastUsed: nil, now: now).verdict == "Keep until reviewed")
        #expect(!report.findings.contains { $0.url.path == lease.url.path })
    }
}

@Test func advisorReadsBoundedTextAndRejectsReplacedFile() throws {
    try fixture { root in
        let path = "notes.txt"
        try write(root, path, String(repeating: "a", count: 2999) + "📝rest")
        let report = try ScanEngine().scan(root)
        let item = try #require(report.inventory.first)
        let text = try item.readExcerpt(under: report.root)
        let excerpt = try #require(text)
        #expect(excerpt.isPartial)
        #expect(excerpt.text.utf8.count == 2999)
        try write(root, path, "Replacement file")
        #expect(throws: CleanupError.changed) { try item.readExcerpt(under: report.root) }
    }
}

@Test func allowsManuallyTrashingAndRestoringUnflaggedFile() throws {
    try fixture { root in
        try write(root, "nested/unique.unknown", "personal data")
        let report = try ScanEngine().scan(root)
        #expect(report.findings.isEmpty)
        let item = try #require(report.inventory.first)
        let finding = try #require(report.manualTrashFinding(for: item))
        let worker = CleanupExecutor()
        let action = try #require(worker.apply([finding], under: report.root).first?.action)
        let afterTrash = try ScanEngine().scan(root)
        #expect(!afterTrash.inventory.contains { $0.url.path == item.url.path })
        #expect(!FileManager.default.fileExists(atPath: action.original.path))
        try worker.undo(action)
        // Finder may have already put the same item back before the next Undo request.
        try worker.undo(action)
        let afterUndo = try ScanEngine().scan(root)
        #expect(afterUndo.inventory.contains { $0.url.path == item.url.path })
        #expect(try String(contentsOf: item.url, encoding: .utf8) == "personal data")
    }
}

@Test func duplicateAdviceDistinguishesTheCopyFromItsKeeperAndRespectsRecentUse() throws {
    try fixture { root in
        try write(root, "Brief.pdf", "same document")
        try write(root, "Brief copy.pdf", "same document")
        try write(root, "Unrelated.txt", "only one copy")
        let report = try ScanEngine().scan(root)
        let copy = try #require(report.inventory.first { $0.url.lastPathComponent == "Brief copy.pdf" })
        let keeper = try #require(report.inventory.first { $0.url.lastPathComponent == "Brief.pdf" })
        let unrelated = try #require(report.inventory.first { $0.url.lastPathComponent == "Unrelated.txt" })
        let now = Date.now

        let advice = try #require(report.duplicateAdvice(for: copy, lastUsed: nil, now: now))
        #expect(advice.recommendation == "Cleanup candidate")
        #expect(advice.reason.contains("Brief.pdf"))
        #expect(advice.check.contains("this path"))
        let recent = try #require(report.duplicateAdvice(for: copy, lastUsed: now, now: now))
        #expect(recent.recommendation == "Review before removing")
        #expect(recent.reason.contains("last 30 days"))
        let original = try #require(report.duplicateAdvice(for: keeper, lastUsed: nil, now: now))
        #expect(original.recommendation == "Keep this copy")
        #expect(report.duplicateAdvice(for: unrelated, lastUsed: nil, now: now) == nil)
    }
}

@Test func advisorScanKeepsProjectPathsAndOmitsOrganizationSuggestions() throws {
    try fixture { root in
        try write(root, "Meeting notes.txt", "notes at the top level")
        try write(root, "Example/Package.swift", "// SwiftPM project marker")
        try write(root, "Example/README.md", "# Example")
        let report = try ScanEngine().scan(root, includeOrganizationSuggestions: false)
        #expect(report.pickOrganization().isEmpty)
        let readme = try #require(report.inventory.first { $0.url.lastPathComponent == "README.md" })
        #expect(readme.insideProject)
        #expect(readme.url.deletingLastPathComponent().lastPathComponent == "Example")
        #expect(FileManager.default.fileExists(atPath: readme.url.path))
    }
}

@Test func browserTreeRetainsNestedAndEmptyFoldersAndSearchPaths() throws {
    try fixture { root in
        try write(root, "Project/Docs/meeting notes.txt", "notes")
        try write(root, "Other/meeting notes.txt", "different notes")
        try write(root, "Project/Package.swift", "// manifest")
        try write(root, "Project/.build/workspace-state.json", "{}")
        try write(root, "Project/.build/Products/output.bin", "output")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Project/Empty"), withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sample.app"), withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Alias"),
                                                   withDestinationURL: root.appendingPathComponent("Project"))
        let tree = try ScanEngine().scan(root, includeOrganizationSuggestions: false).fileTree
        let project = try #require(tree.roots.first { $0.item.url.lastPathComponent == "Project" })
        let empty = try #require(project.children.first { $0.item.url.lastPathComponent == "Empty" })
        #expect(empty.item.isDirectory && empty.children.isEmpty)
        let generated = try #require(project.children.first { $0.item.url.lastPathComponent == ".build" })
        #expect(generated.children.first { $0.item.url.lastPathComponent == "Products" }?.children.first?.item.url.lastPathComponent == "output.bin")
        let package = try #require(tree.roots.first { $0.item.url.lastPathComponent == "Sample.app" })
        #expect(package.children.isEmpty)
        #expect(!tree.roots.contains { $0.item.url.lastPathComponent == "Alias" })
        let results = tree.matching("MEETING NOTES")
        #expect(results.map(\.item.url.lastPathComponent) == ["Other", "Project"])
        #expect(results.last?.children.first?.item.url.lastPathComponent == "Docs")
        #expect(results.last?.children.first?.children.first?.item.url.lastPathComponent == "meeting notes.txt")
        #expect(tree.matching("Project/Empty").first?.children.first?.item.url.lastPathComponent == "Empty")
    }
}

@Test func cleanupPlanTiersUseEvidenceAndPreserveScope() throws {
    try fixture { root in
        try write(root, "Downloads/Brief.txt", "matching content")
        try write(root, "Downloads/Brief copy.txt", "matching content")
        try write(root, "Downloads/Old setup.dmg", "installer")
        try write(root, "Downloads/abandoned.tmp", "temporary contents")
        try write(root, "Downloads/Meeting notes.txt", "one-of-a-kind notes")
        try write(root, "Downloads/project/Package.swift", "// manifest")
        try write(root, "Downloads/project/src.tmp", "project contents")
        try write(root, "Downloads/project/.build/workspace-state.json", "{}")
        try write(root, "Downloads/project/.build/only notes.txt", "unique handwritten evidence")
        try write(root, "Downloads/Example/Package.swift", "// manifest")
        try write(root, "Downloads/Example/.build/workspace-state.json", "{}")
        try write(root, "Downloads/Example/.build/artifact.bin", "rebuildable")
        try write(root, "Downloads/tax.tmp", "possible important record")
        try write(root, "Downloads Backup/outside.tmp", "outside")
        let old = Date.now.addingTimeInterval(-90 * 86_400)
        for path in ["Downloads/Old setup.dmg", "Downloads/abandoned.tmp", "Downloads/project/src.tmp", "Downloads/tax.tmp", "Downloads Backup/outside.tmp"] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: root.appendingPathComponent(path).path)
        }
        let report = try ScanEngine().scan(root, includeOrganizationSuggestions: false)
        let folder = report.root.appendingPathComponent("Downloads", isDirectory: true)
        let candidates = report.cleanupCandidates(in: folder)
        #expect(Set(candidates.map(\.finding.url.lastPathComponent)) == ["Brief copy.txt", "Old setup.dmg", "abandoned.tmp", ".build"])
        #expect(candidates.first { $0.finding.url.lastPathComponent == "Old setup.dmg" }?.reviewOnly == true)
        let scratch = try #require(candidates.first { $0.finding.url.lastPathComponent == "abandoned.tmp" })
        let build = try #require(candidates.first { $0.finding.category == .buildOutput })
        #expect(build.finding.url.deletingLastPathComponent().lastPathComponent == "Example")
        #expect(!build.requiresReview(lastUsed: .now))
        #expect(scratch.requiresReview(lastUsed: .now))
        #expect(!scratch.requiresReview(lastUsed: nil))
        #expect(report.fileTree.children(of: folder).contains { $0.item.url.lastPathComponent == "Meeting notes.txt" })
        let project = try #require(report.fileTree.children(of: folder).first { $0.item.url.lastPathComponent == "project" }?.item)
        let advice = try #require(report.folderAdvice(for: project))
        #expect(advice.answer.contains("Keep the project folder in place"))
        #expect(advice.answer.contains("Package.swift"))
        #expect(advice.summary.contains("2 visible files"))
        let note = try #require(report.inventory.first { $0.url.lastPathComponent == "Meeting notes.txt" })
        #expect(report.folderAdvice(for: note) == nil)
    }
}

@Test func cleanupPlanIncludesScopedKeepEvidence() throws {
    try fixture { root in
        try write(root, "Inbox/Receipt.txt", "same content")
        try write(root, "Inbox/Receipt copy.txt", "same content")
        try write(root, "Inbox/Project/Package.swift", "// manifest")
        try write(root, "Inbox/Project/README.md", "# original")
        try write(root, "Inbox/Meeting notes.txt", "specific notes")
        try write(root, "Other/Meeting notes.txt", "outside")
        let report = try ScanEngine().scan(root)
        let folder = report.root.appendingPathComponent("Inbox", isDirectory: true)
        let candidates = report.cleanupCandidates(in: folder)
        let keep = report.retentionEvidence(in: folder, excluding: candidates, question: "What should I keep from the meeting?")
        #expect(keep.first?.file.url.lastPathComponent == "Meeting notes.txt")
        #expect(Set(keep.map(\.file.url.lastPathComponent)) == ["Receipt.txt", "Package.swift", "README.md", "Meeting notes.txt"])
        #expect(keep.allSatisfy { $0.file.url.path.hasPrefix(folder.path + "/") })
        #expect(keep.first { $0.file.url.lastPathComponent == "Receipt.txt" }?.reason.contains("verified copy") == true)
    }
}

@Test func cleanupPlanNeverOffersAKeepDecisionOrUnknownFileForRemoval() {
    let output: [CleanupPlanDecision] = [
        .init(id: 1, disposition: .trash, reason: ""),
        .init(id: 2, disposition: .trash, reason: ""),
        .init(id: 3, disposition: .trash, reason: ""),
        .init(id: 1, disposition: .keep, reason: ""),
        .init(id: 4, disposition: .review, reason: "")
    ]
    let validated = CleanupPlanDecision.validate(output, candidateIDs: [1, 4], inventoryIDs: [2], keepOnly: false)
    #expect(validated.map(\.id) == [1, 4])
    #expect(validated.first?.disposition == .keep)
    #expect(CleanupPlanDecision.asksWhatToKeep("Which files should I keep?"))
    #expect(!CleanupPlanDecision.asksWhatToKeep("What should I keep and what should I delete?"))
    #expect(CleanupPlanDecision.requestsKeepGuidance("I want to preserve my project files."))
    #expect(CleanupPlanDecision.asksWhatToKeep("Preserve my notes. I’m not ready to remove anything."))
    #expect(CleanupPlanDecision.validate(output, candidateIDs: [1, 4], inventoryIDs: [2], keepOnly: true).map(\.id) == [1])
}
