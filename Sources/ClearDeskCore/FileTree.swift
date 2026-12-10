import Foundation

public struct FileTree: Sendable {
    public struct Node: Identifiable, Sendable {
        public var id: URL { item.id }
        public let item: FileEvidence
        public let children: [Node]
    }

    public enum FolderContents: Sendable {
        case accessible, unreadable, package
    }

    public let roots: [Node]
    private let root: URL
    private let itemsByURL: [URL: FileEvidence]
    private let closedFolders: [URL: FolderContents]

    init(root: URL, items: [FileEvidence], closedFolders: [URL: FolderContents]) {
        self.root = root
        self.closedFolders = closedFolders
        itemsByURL = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let byParent = Dictionary(grouping: items) { $0.url.deletingLastPathComponent().path }

        func children(of path: String) -> [Node] {
            let siblings = byParent[path, default: []].sorted {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
            }
            return siblings.map { item in
                Node(item: item, children: item.isDirectory ? children(of: item.url.path) : [])
            }
        }
        roots = children(of: root.path)
    }

    public func item(at id: URL) -> FileEvidence? {
        itemsByURL[id]
    }

    public func folderContents(at id: URL) -> FolderContents {
        closedFolders[id, default: .accessible]
    }

    public func children(of folder: URL) -> [Node] {
        if folder.path == root.path { return roots }
        var siblings = roots
        while let match = siblings.first(where: { folder.path == $0.item.url.path || folder.path.hasPrefix($0.item.url.path + "/") }) {
            if folder.path == match.item.url.path { return match.children }
            siblings = match.children
        }
        return []
    }

    public func matching(_ search: String) -> [Node] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return roots }

        func match(_ node: Node) -> Node? {
            let path = node.item.url.path.dropFirst(root.path.count + 1)
            if path.localizedStandardContains(query) { return node }
            let children = node.children.compactMap(match)
            return children.isEmpty ? nil : Node(item: node.item, children: children)
        }
        return roots.compactMap(match)
    }
}
