import AppKit
import SwiftUI

struct DeskView: View {
    @Bindable var desk: DeskModel
    @Binding var showHistory: Bool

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
            if let report = desk.report, let root = desk.root {
                FileAdvisorView(desk: desk, report: report, accessRoot: root)
                    .id(root)
            } else {
                landing
            }
        }
        .task { await desk.loadJournal() }
        .task { await desk.refreshAdvisorModel() }
        .sheet(isPresented: $showHistory) { HistoryView(desk: desk) }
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
            Button { showHistory = true } label: {
                Label("Action History", systemImage: "clock.arrow.circlepath")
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
                    Text(desk.error == nil ? "Work through a folder with File Advisor" : "Folder unavailable")
                        .font(.system(size: 34, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(desk.error ?? "Choose a folder, select a file, and ask what you want to know about it.")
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

}
