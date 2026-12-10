import ClearDeskCore
import SwiftUI

struct FileBrowserView: View {
    let tree: FileTree
    @Binding var selection: URL?
    @State private var search = ""
    @State private var expanded: Set<URL> = []

    private struct Row: Identifiable {
        var id: URL { node.id }
        let node: FileTree.Node
        let depth: Int
    }

    private var isSearching: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var visibleRows: [Row] {
        var rows: [Row] = []
        let showMatches = isSearching
        func visit(_ nodes: [FileTree.Node], depth: Int) {
            for node in nodes {
                rows.append(Row(node: node, depth: depth))
                if showMatches || expanded.contains(node.id) {
                    visit(node.children, depth: depth + 1)
                }
            }
        }
        visit(tree.matching(search), depth: 0)
        return rows
    }

    var body: some View {
        let rows = visibleRows
        VStack(alignment: .leading, spacing: 8) {
            Text("Files").font(.headline).accessibilityAddTraits(.isHeader)
            TextField("Find a file or folder", text: $search)
                .accessibilityLabel("Find a file or folder")
            List(selection: $selection) {
                ForEach(rows) { row in
                    fileRow(row)
                        .tag(row.id)
                }
            }
            .overlay {
                if rows.isEmpty {
                    Text(isSearching ? "No matches" : "This folder has no visible items.")
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
            }
        }
        .onChange(of: isSearching) {
            if !isSearching { revealSelection() }
        }
    }

    private func revealSelection() {
        guard let path = selection?.path else { return }
        var siblings = tree.roots
        while let parent = siblings.first(where: { path.hasPrefix($0.item.url.path + "/") }) {
            expanded.insert(parent.id)
            siblings = parent.children
        }
    }

    private func fileRow(_ row: Row) -> some View {
        let node = row.node
        let name = node.item.url.lastPathComponent
        let isExpanded = isSearching || expanded.contains(node.id)
        return HStack(spacing: 6) {
            if node.children.isEmpty {
                Color.clear.frame(width: 18, height: 14)
                    .accessibilityHidden(true)
            } else {
                Button {
                    if isExpanded { expanded.remove(node.id) } else { expanded.insert(node.id) }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isExpanded ? "Collapse \(name)" : "Expand \(name)")
                .disabled(isSearching)
            }
            Label(name, systemImage: node.item.isDirectory ? "folder" : "doc")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(row.depth) * 15)
        .help(node.item.url.path)
    }
}
