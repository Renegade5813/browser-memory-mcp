import AppKit
import ClearDeskCore
import SwiftUI

struct ConfirmationView: View {
    let batch: ReviewBatch
    let apply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Confirm Changes").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(batch.root.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if !batch.removals.isEmpty {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(batch.removals.count.formatted()) to Trash · \(diskSize(batch.trashBytes)) estimated")
                            .fontWeight(.semibold)
                        Text("Moving items to Trash does not immediately free disk space. Space may become available after Trash is emptied.")
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "trash")
                }
            }
            if !batch.moves.isEmpty {
                Label("\(batch.moves.count.formatted()) to organize in subfolders", systemImage: "folder")
            }
            List {
                ForEach(batch.findings) { finding in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(finding.url.lastPathComponent).fontWeight(.medium)
                        Text(finding.url.path).font(.caption).foregroundStyle(.secondary)
                        if let folder = finding.suggestedFolder {
                            let target = batch.root.appendingPathComponent("Organized", isDirectory: true)
                                .appendingPathComponent(folder, isDirectory: true)
                                .appendingPathComponent(finding.url.lastPathComponent)
                            Text("Move to \(target.path)").font(.caption)
                        } else {
                            Text("Move to Trash").font(.caption)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.bordered)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply \(batch.findings.count.formatted()) Changes", action: apply)
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 630, height: 470)
    }
}

struct OutcomesView: View {
    let desk: DeskModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let completed = desk.outcomes.filter { $0.action != nil }.count
        VStack(alignment: .leading, spacing: 14) {
            Text("Cleanup Results").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("\(completed.formatted()) completed · \((desk.outcomes.count - completed).formatted()) unsuccessful")
                .foregroundStyle(.secondary)
            if let journalError = desk.journalError {
                Label(journalError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if desk.outcomes.contains(where: { $0.action != nil && $0.finding.category != .organize }) {
                Text("Items in Trash still use disk space. Available storage may increase after Trash is emptied.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            List(desk.outcomes) { outcome in
                VStack(alignment: .leading, spacing: 5) {
                    Label(outcome.finding.url.lastPathComponent,
                          systemImage: outcome.action == nil ? "exclamationmark.circle" : "checkmark.circle")
                        .fontWeight(.medium)
                    Text(outcome.finding.url.path).font(.caption).foregroundStyle(.secondary)
                    if let action = outcome.action {
                        Text(action.category == .organize ? "Moved to \(action.destination.path)" : "Moved to Trash")
                    }
                    if let error = outcome.error {
                        Text(error).foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
                .padding(.vertical, 4)
            }
            .listStyle(.bordered)
            HStack {
                if completed > 0 {
                    Text("Open Action History to restore individual items.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 630, height: 440)
    }
}

struct HistoryView: View {
    let desk: DeskModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Action History").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("Undo restores an item to its original location.")
                .foregroundStyle(.secondary)
            if let error = desk.journalError {
                HStack(alignment: .firstTextBaseline) {
                    Label(error, systemImage: "exclamationmark.triangle")
                    Button("Retry") { Task { await desk.retryJournal() } }.disabled(desk.work != nil)
                }
            }
            if let message = desk.journalMessage {
                HStack {
                    Text(message).font(.callout).textSelection(.enabled)
                    if let url = desk.journalReveal {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                }
            }
            if let work = desk.work {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(work)
                }
            }
            if desk.entries.isEmpty {
                ContentUnavailableView("No Actions to Undo", systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(desk.entries.reversed()) { entry in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.action.original.lastPathComponent).fontWeight(.medium)
                                    Text(entry.action.original.path)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                    Text(entry.action.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                let isChecking = desk.journalReveal == entry.action.destination
                                Button(isChecking ? "Check Restore" : "Undo") { Task { await desk.undo(entry) } }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel(isChecking
                                        ? "Check restore of \(entry.action.original.lastPathComponent)"
                                        : "Undo change to \(entry.action.original.lastPathComponent)")
                                    .disabled(!desk.canModify)
                            }
                            .padding(10)
                            Divider()
                        }
                    }
                }
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 630, height: 460)
    }
}
