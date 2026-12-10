import ClearDeskCore
import SwiftUI

extension ClearDeskCore.Category {
    var symbol: String {
        switch self {
        case .duplicate: "square.on.square"
        case .buildOutput: "hammer"
        case .installer: "shippingbox"
        case .manualTrash: "trash"
        case .organize: "folder"
        }
    }
}

struct ReviewView: View {
    @Bindable var desk: DeskModel
    let report: ScanReport
    let openAdvisor: () -> Void

    private struct FindingGroup: Identifiable {
        let category: ClearDeskCore.Category
        let findings: [Finding]
        var id: ClearDeskCore.Category { category }
    }

    private var groups: [FindingGroup] {
        let grouped = Dictionary(grouping: report.findings, by: \.category)
        return ClearDeskCore.Category.allCases.compactMap { category in
            guard desk.filter == nil || desk.filter == category,
                  let items = grouped[category] else { return nil }
            return FindingGroup(category: category, findings: items)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            overview
            Divider()
            HSplitView {
                findings
                    .frame(minWidth: 480)
                inspector
                    .frame(minWidth: 285, idealWidth: 315)
            }
        }
        .disabled(desk.work != nil)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 12) {
                metric("Eligible for storage plan", diskSize(report.reclaimableBytes), "internaldrive", detail: "Estimated")
                metric("Scanned", diskSize(report.scannedBytes), "doc.on.doc",
                       detail: "\(report.scannedFiles.formatted()) files")
                metric("Skipped", report.skipped.formatted(), "arrow.uturn.forward",
                       detail: "Entries")
            }
            HStack(spacing: 8) {
                TextField("Storage goal", text: $desk.goal)
                    .frame(width: 90)
                    .help("Enter the amount of storage to target")
                    .accessibilityLabel("Storage goal")
                    .onSubmit { desk.suggestStorage() }
                Picker("Storage unit", selection: $desk.goalUnit) {
                    ForEach(DeskModel.GoalUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .frame(width: 70)
                Button("Suggest Storage Plan", action: desk.suggestStorage)
                    .disabled(desk.goalBytes == nil || report.findings.isEmpty)
                Button("Suggest Organization", action: desk.suggestOrganization)
                    .disabled(!report.findings.contains { $0.category == .organize })
                Spacer()
            }
            .controlSize(.large)
            if let message = desk.planMessage {
                Label(message, systemImage: "checklist")
                    .font(.callout)
            }
            if report.skipped > 0 {
                Text("The scan skipped \(report.skipped.formatted()) entries. Check folder access if you expected more results.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func metric(_ label: String, _ value: String, _ icon: String,
                        detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold).monospacedDigit())
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var findings: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Findings").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Filter findings", selection: $desk.filter) {
                    Text("All categories").tag(nil as ClearDeskCore.Category?)
                    ForEach(ClearDeskCore.Category.allCases.filter { $0 != .manualTrash }, id: \.self) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                .labelsHidden()
                .fixedSize()
                .onChange(of: desk.filter) { _, filter in
                    if let filter, desk.evidence?.category != filter {
                        desk.evidenceID = nil
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            Divider()
            if groups.isEmpty {
                ContentUnavailableView {
                    Label(report.findings.isEmpty ? "No Findings" : "No Findings in This Category",
                          systemImage: "tray")
                } description: {
                    Text(report.findings.isEmpty
                         ? (report.inventory.isEmpty ? "Choose another folder or try the demo."
                            : "Browse this folder with File Advisor to review individual files.")
                         : "Choose another category to see more results.")
                } actions: {
                    if report.findings.isEmpty {
                        if report.inventory.isEmpty {
                            Button("Try Demo") { Task { await desk.tryDemo() } }
                        } else {
                            Button("Browse Files", action: openAdvisor)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                List(selection: $desk.evidenceID) {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.findings) { finding in
                                row(finding).tag(finding.id)
                            }
                        } header: {
                            Text("\(group.category.title) · \(group.findings.count.formatted())")
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func row(_ finding: Finding) -> some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(
                get: { desk.selection.contains(finding.id) },
                set: { desk.select(finding, included: $0) }
            )) {
                Text("Include \(finding.url.lastPathComponent)")
            }
            .labelsHidden()
            .toggleStyle(.checkbox)
            Image(systemName: finding.category.symbol)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(finding.url.lastPathComponent)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(relativePath(finding.url))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(finding.category == .organize ? (finding.suggestedFolder ?? "Move") : diskSize(finding.bytes))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .help(finding.url.path)
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Evidence").font(.headline).accessibilityAddTraits(.isHeader)
                if let item = desk.evidence {
                    VStack(alignment: .leading, spacing: 7) {
                        Label(item.category.title, systemImage: item.category.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.teal)
                        Text(item.url.lastPathComponent).font(.title2.weight(.semibold))
                        Text(item.url.path).font(.caption).foregroundStyle(.secondary)
                    }
                    Divider()
                    Button("Ask File Advisor", systemImage: "bubble.left.and.text.bubble.right", action: openAdvisor)
                    if let destination = item.organizationDestination {
                        detailBlock("Optional move", destination)
                        Text("\(item.reason) \(item.detail)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        detailBlock("Why it was flagged", item.reason)
                        if !item.detail.isEmpty { detailBlock("Scan details", item.detail) }
                        if let keeper = item.keeper { detailBlock("Matching copy to keep", keeper.path) }
                        detailBlock("Proposed action", "Move to Trash · \(diskSize(item.bytes)) estimated")
                    }
                } else {
                    Text("Click a finding or select its row with the arrow keys to see why it was flagged and where it would go.")
                        .foregroundStyle(.secondary)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
    }

    private func detailBlock(_ label: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.callout.weight(.semibold))
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func relativePath(_ url: URL) -> String {
        let prefix = report.root.path.hasSuffix("/") ? report.root.path : report.root.path + "/"
        guard url.path.hasPrefix(prefix) else { return url.path }
        return String(url.path.dropFirst(prefix.count))
    }
}
