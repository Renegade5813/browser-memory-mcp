import AppKit
import SwiftUI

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
