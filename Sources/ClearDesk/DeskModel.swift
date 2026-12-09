import AppKit
import ClearDeskCore
import Foundation
import Observation

struct ReviewBatch: Identifiable {
    let id = UUID()
    let root: URL
    let findings: [Finding]

    var moves: [Finding] { findings.filter { $0.category == .organize } }
    var removals: [Finding] { findings.filter { $0.category != .organize } }
    var trashBytes: Int64 { estimatedBytes(removals) }
}

struct JournalEntry: Identifiable, Codable, Sendable {
    let action: CompletedAction
    let root: URL
    var id: UUID { action.id }
}

private enum ActionJournal {
    static func supportDirectory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("ClearDesk", isDirectory: true)
    }

    static func load() throws -> [JournalEntry] {
        let url = try supportDirectory().appendingPathComponent("ActionJournal.json")
        do {
            return try JSONDecoder().decode([JournalEntry].self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    static func save(_ entries: [JournalEntry]) throws {
        let directory = try supportDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(entries)
        try data.write(to: directory.appendingPathComponent("ActionJournal.json"), options: .atomic)
    }
}

func withFolderAccess<T>(_ url: URL, _ work: () throws -> T) rethrows -> T {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try work()
}

func estimatedBytes(_ findings: [Finding]) -> Int64 {
    findings.reduce(0) { total, item in
        let (sum, overflow) = total.addingReportingOverflow(max(0, item.bytes))
        return overflow ? Int64.max : sum
    }
}

func diskSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

@MainActor @Observable
final class DeskModel {
    private(set) var root: URL?
    private(set) var report: ScanReport?
    private(set) var isDemo = false
    private(set) var work: String?
    private(set) var entries: [JournalEntry] = []
    private(set) var journalError: String?
    private var journalLoaded = false
    private var journalDirty = false

    var selection: Set<UUID> = []
    var filter: ClearDeskCore.Category?
    var evidenceID: UUID?
    var goal = "100"
    var goalUnit: GoalUnit = .megabytes
    var planMessage: String?
    var error: String?
    var journalMessage: String?
    var journalReveal: URL?
    private(set) var manualOutcome: ActionOutcome?
    var outcomes: [ActionOutcome] = []
    var showOutcomes = false

    enum GoalUnit: String, CaseIterable, Identifiable {
        case megabytes = "MB"
        case gigabytes = "GB"

        var id: Self { self }
        var multiplier: Decimal { self == .megabytes ? 1_000_000 : 1_000_000_000 }
    }

    var goalBytes: Int64? {
        let input = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = try? Decimal(input, format: .number.locale(.current), lenient: false),
              value > 0 else { return nil }
        let bytes = value * goalUnit.multiplier
        guard bytes >= 1, bytes <= Decimal(Int64.max) else { return nil }
        return NSDecimalNumber(decimal: bytes).int64Value
    }

    var selected: [Finding] { report?.findings.filter { selection.contains($0.id) } ?? [] }
    var evidence: Finding? { report?.findings.first { $0.id == evidenceID } }
    var canModify: Bool { work == nil && journalLoaded && journalError == nil }

    func loadJournal() async {
        guard !journalLoaded, work == nil else { return }
        work = "Opening action history…"
        defer { work = nil }
        do {
            entries = try await Task.detached(priority: .utility) { try ActionJournal.load() }.value
            journalLoaded = true
            journalError = nil
        } catch {
            journalError = "Action history could not be opened. \(error.localizedDescription)"
        }
    }

    func retryJournal() async {
        guard work == nil else { return }
        if !journalLoaded {
            await loadJournal()
        } else if journalDirty {
            work = "Saving action history…"
            defer { work = nil }
            await saveJournal()
        }
    }

    func chooseFolder() {
        guard work == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Give Clear Desk Folder Access"
        panel.message = "Choose a folder to scan. File Advisor can read a selected text file when you ask it to include the contents."
        panel.prompt = "Allow Folder Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await open(url, demo: false) }
    }

    func tryDemo() async {
        guard work == nil else { return }
        work = "Creating sample files…"
        error = nil
        do {
            let url = try await Task.detached(priority: .userInitiated) {
                let parent = try ActionJournal.supportDirectory().appendingPathComponent("Demos", isDirectory: true)
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                return try DemoFolder.create(in: parent)
            }.value
            work = nil
            await open(url, demo: true)
        } catch {
            work = nil
            self.error = "The demo folder could not be created. \(error.localizedDescription)"
        }
    }

    func rescan() async {
        guard let root else { return }
        await open(root, demo: isDemo, refreshing: true)
    }

    private func open(_ url: URL, demo: Bool, refreshing: Bool = false) async {
        guard work == nil else { return }
        root = url
        isDemo = demo
        if !refreshing {
            report = nil
            manualOutcome = nil
        }
        selection = []
        evidenceID = nil
        filter = nil
        planMessage = nil
        error = nil
        work = "Scanning \(url.lastPathComponent)…"
        defer { work = nil }
        do {
            report = try await Task.detached(priority: .userInitiated) {
                try withFolderAccess(url) { try ScanEngine().scan(url) }
            }.value
        } catch {
            report = nil
            self.error = """
                Could not scan \(url.path). \(error.localizedDescription)
                Check that the folder is available and that Clear Desk has access in System Settings → Privacy & Security → Files and Folders.
                """
        }
    }

    func select(_ finding: Finding, included: Bool) {
        if included {
            selection.insert(finding.id)
        } else {
            selection.remove(finding.id)
        }
        planMessage = nil
    }

    func clearSelection() {
        selection = []
        planMessage = nil
    }

    func suggestStorage() {
        guard let report, let goalBytes else { return }
        let picks = report.pickStorage(goalBytes: goalBytes)
        let estimate = estimatedBytes(picks)
        selection = Set(picks.map(\.id))
        filter = nil
        evidenceID = picks.first?.id
        if picks.isEmpty {
            planMessage = "No eligible storage findings were available for this goal."
        } else if estimate < goalBytes {
            planMessage = "Selected an estimated \(diskSize(estimate)) for Trash, short of your \(diskSize(goalBytes)) goal. Review the selected items below."
        } else {
            planMessage = "Selected an estimated \(diskSize(estimate)) for Trash. Review the selected items below."
        }
    }

    func suggestOrganization() {
        guard let report else { return }
        let picks = report.pickOrganization()
        selection = Set(picks.map(\.id))
        filter = .organize
        evidenceID = picks.first?.id
        planMessage = picks.isEmpty
            ? "No organization moves were suggested."
            : "Review the selected moves and their proposed folders below."
    }

    func apply(_ batch: ReviewBatch) async {
        guard canModify, root == batch.root, !batch.findings.isEmpty,
              selected.map(\.id) == batch.findings.map(\.id) else { return }
        await applyReviewedBatch(batch, showResults: true)
    }

    func trashManually(_ file: FileEvidence) async {
        guard canModify, let report, let root,
              let finding = report.manualTrashFinding(for: file) else { return }
        manualOutcome = nil
        await applyReviewedBatch(ReviewBatch(root: root, findings: [finding]), showResults: false)
    }

    private func applyReviewedBatch(_ batch: ReviewBatch, showResults: Bool) async {
        work = "Checking action history…"
        await saveJournal()
        guard journalError == nil else {
            work = nil
            return
        }
        work = "Applying reviewed changes…"
        let existingEntries = entries
        let batchResult = await Task.detached(priority: .userInitiated) {
            var updatedEntries = existingEntries
            return withFolderAccess(batch.root) {
                let results = CleanupExecutor().apply(batch.findings, under: batch.root) { action in
                    updatedEntries.append(JournalEntry(action: action, root: batch.root))
                    try ActionJournal.save(updatedEntries)
                }
                return (results, updatedEntries)
            }
        }.value
        entries = batchResult.1
        if showResults {
            outcomes = batchResult.0
        } else {
            manualOutcome = batchResult.0.first
        }
        if batchResult.0.contains(where: { $0.action != nil && $0.error != nil }) {
            await saveJournal()
        }
        work = nil
        await rescan()
        if showResults { showOutcomes = true }
    }

    func undo(_ entry: JournalEntry) async {
        guard canModify, entries.contains(where: { $0.id == entry.id }) else { return }
        work = "Restoring \(entry.action.original.lastPathComponent)…"
        journalMessage = nil
        journalReveal = nil
        do {
            try await Task.detached(priority: .userInitiated) {
                try withFolderAccess(entry.root) { try CleanupExecutor().undo(entry.action) }
            }.value
            entries.removeAll { $0.id == entry.id }
            if manualOutcome?.action?.id == entry.id { manualOutcome = nil }
            journalMessage = "Restored \(entry.action.original.path)."
            await saveJournal()
            work = nil
            if root != nil { await rescan() }
        } catch {
            let denied = (error as? POSIXError).map { $0.code == .EPERM || $0.code == .EACCES } ?? false
            if denied, entry.action.category != .organize {
                journalReveal = entry.action.destination
                journalMessage = "macOS blocked direct restore. Reveal the item in Finder, choose Put Back, then return here and check the restore."
            } else {
                journalMessage = "Could not restore \(entry.action.original.lastPathComponent). \(error.localizedDescription)"
            }
            work = nil
        }
    }

    private func saveJournal() async {
        journalDirty = true
        let snapshot = entries
        do {
            try await Task.detached(priority: .utility) { try ActionJournal.save(snapshot) }.value
            journalDirty = false
            journalError = nil
        } catch {
            journalError = "Action history could not be saved. Retry before quitting to keep the current undo history. \(error.localizedDescription)"
        }
    }
}
