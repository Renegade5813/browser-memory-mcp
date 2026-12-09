import AppKit
import ClearDeskCore
import SwiftUI

struct DeskView: View {
    @Bindable var desk: DeskModel
    @Binding var showHistory: Bool
    @State private var confirmation: ReviewBatch?
    @State private var showAdvisor = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let issue = desk.journalError {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                    Spacer()
                    Button("Retry") { Task { await desk.retryJournal() } }
                        .disabled(desk.work != nil)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(.orange.opacity(0.12))
            }
            if let report = desk.report {
                if let error = desk.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(.orange.opacity(0.12))
                }
                ReviewView(desk: desk, report: report) { showAdvisor = true }
                    .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            } else {
                landing
            }
        }
        .task { await desk.loadJournal() }
        .sheet(item: $confirmation) { batch in
            ConfirmationView(batch: batch) {
                confirmation = nil
                Task { await desk.apply(batch) }
            }
        }
        .sheet(isPresented: $showAdvisor) {
            if let report = desk.report, let root = desk.root {
                FileAdvisorView(desk: desk, report: report, initialFile: desk.evidence?.url, accessRoot: root)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text(desk.error ?? "This folder is unavailable.")
                    Button("Done") { showAdvisor = false }
                }
                .padding(24)
            }
        }
        .sheet(isPresented: $showHistory) { HistoryView(desk: desk) }
        .sheet(isPresented: $desk.showOutcomes) { OutcomesView(desk: desk) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.teal)
                .frame(width: 38, height: 38)
                .background(.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Clear Desk").font(.headline)
                if let root = desk.root {
                    Text(desk.isDemo ? "Demo folder · \(root.lastPathComponent)" : root.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(root.path)
                }
            }
            Spacer()
            if let work = desk.work, desk.report != nil {
                ProgressView().controlSize(.small).accessibilityLabel(work)
                Text(work).font(.callout).foregroundStyle(.secondary)
            }
            Button { showHistory = true } label: {
                Label("Action History", systemImage: "clock.arrow.circlepath")
            }
            if let report = desk.report {
                Button { showAdvisor = true } label: {
                    Label("File Advisor", systemImage: "bubble.left.and.text.bubble.right")
                }
                .disabled(report.inventory.isEmpty || desk.work != nil)
                .help("Browse files, ask about them, or move a file to Trash yourself.")
            }
            if desk.root != nil {
                Button { Task { await desk.rescan() } } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .disabled(desk.work != nil)
                Button("Choose Folder…", action: desk.chooseFolder)
                    .disabled(desk.work != nil)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private var landing: some View {
        ZStack {
            LinearGradient(colors: [.teal.opacity(0.13), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                .accessibilityHidden(true)
            if let work = desk.work {
                VStack(spacing: 15) {
                    ProgressView()
                    Text(work).font(.title3.weight(.medium))
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(spacing: 18) {
                    Image(systemName: desk.error == nil ? "folder" : "exclamationmark.triangle")
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 45, weight: .medium))
                        .foregroundStyle(desk.error == nil ? Color.teal : Color.orange)
                        .frame(width: 98, height: 98)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
                        .accessibilityHidden(true)
                    Text(desk.error == nil ? "Make room in a folder" : "Folder unavailable")
                        .font(.system(size: 40, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(desk.error ?? "Give Clear Desk access to a folder to scan it, ask about your files, and choose what to organize or move to Trash.")
                        .foregroundStyle(.secondary)
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                        .frame(maxWidth: 510)
                    HStack(spacing: 12) {
                        Button(action: desk.chooseFolder) {
                            Label("Allow Folder Access…", systemImage: "folder")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                        .keyboardShortcut(.defaultAction)
                        Button("Try Demo") { Task { await desk.tryDemo() } }
                        if desk.error != nil, desk.root != nil {
                            Button("Retry Scan") { Task { await desk.rescan() } }
                        }
                    }
                    .controlSize(.large)
                    Button("Full Disk Access Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                    Text("Full Disk Access is optional. Choose which folder to scan even if you grant broader access. The demo uses sample files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 470)
                }
                .padding(32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        let selected = desk.selected
        let removals = selected.filter { $0.category != .organize }
        let moveCount = selected.count - removals.count

        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(selected.count.formatted()) selected")
                        .font(.headline.monospacedDigit())
                    Text("\(diskSize(estimatedBytes(removals))) estimated for Trash · \(moveCount.formatted()) to organize")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                Button("Clear Selection", action: desk.clearSelection)
                    .disabled(selected.isEmpty || desk.work != nil)
                Button("Review Changes…") {
                    if let root = desk.root {
                        confirmation = ReviewBatch(root: root, findings: selected)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(selected.isEmpty || !desk.canModify)
                .keyboardShortcut(.return, modifiers: [.command])
            }
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.vertical, 13)
        }
        .background(.bar)
    }
}
