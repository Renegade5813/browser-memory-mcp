import Foundation

enum GeneratedFolder {
    static let names: Set<String> = ["node_modules", ".build", ".next"]

    static func evidence(_ url: URL) -> String? {
        let parent = url.deletingLastPathComponent()
        func regular(_ base: URL, _ name: String) -> Bool {
            (try? Stamp.read(base.appendingPathComponent(name)).kind) == .file
        }
        switch url.lastPathComponent {
        case ".build" where regular(parent, "Package.swift") && regular(url, "workspace-state.json"):
            return "Package.swift and SwiftPM’s workspace-state.json identify this as generated output. SwiftPM can rebuild it from the project."
        case ".next" where regular(parent, "package.json") && regular(url, "BUILD_ID"):
            return "A neighboring package.json and Next.js BUILD_ID identify this as build output. The project can rebuild it."
        case "node_modules" where regular(parent, "package.json") &&
            (regular(url, ".package-lock.json") || ["package-lock.json", "pnpm-lock.yaml", "yarn.lock"].contains(where: { regular(parent, $0) })):
            return "The project manifest and dependency lockfile identify an installed dependency tree. Reinstalling may require network or registry access."
        default:
            return nil
        }
    }
}

enum OrganizeFolder: String {
    case documents = "Documents"
    case images = "Images"
    case media = "Audio and Video"
    case archives = "Archives"

    static func match(_ url: URL) -> OrganizeFolder? {
        switch url.pathExtension.lowercased() {
        case "pdf", "doc", "docx", "rtf", "txt", "pages", "csv", "xlsx", "pptx", "numbers", "key": .documents
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp", "svg", "dng": .images
        case "mp3", "wav", "m4a", "aac", "flac", "mp4", "mov", "m4v", "mkv", "webm": .media
        case "zip", "tar", "gz", "7z", "rar", "bz2": .archives
        default: nil
        }
    }
}

public struct ScanEngine: Sendable {
    static let projectMarkers: Set<String> = [".git", "Package.swift", "package.json", "Cargo.toml", "pyproject.toml", "go.mod"]

    public init() {}

    public func scan(_ folder: URL, includeOrganizationSuggestions: Bool = true) throws -> ScanReport {
        let scope = try FolderScope(folder)
        let root = scope.root
        let rootDevice = try Stamp.read(root).device
        let packages: Set<String> = ["app", "bundle", "framework", "photoslibrary", "photolibrary", "musiclibrary", "xcodeproj", "xcworkspace", "vmwarevm", "vmbundle", "sparsebundle", "playground"]
        let installers: Set<String> = ["dmg", "pkg", "mpkg"]
        var entries: [(url: URL, stamp: Stamp)] = []
        var findings: [Finding] = []
        var inventory: [FileEvidence] = []
        var folders: [FileEvidence] = []
        var closedFolders: [URL: FileTree.FolderContents] = [:]
        var files = 0
        var bytes: Int64 = 0
        var skipped = 0
        var pending = [(url: root, insideProject: false, insideOrganized: false, insideGenerated: false)]

        while let folder = pending.popLast() {
            try Task.checkCancellation()
            let list: [URL]
            do {
                list = try FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil)
            } catch {
                if folder.url.path == root.path { throw error }
                closedFolders[folder.url] = .unreadable
                skipped += 1
                continue
            }
            let insideProject = folder.insideProject || list.contains { Self.projectMarkers.contains($0.lastPathComponent) }

            for entry in list {
                let name = entry.lastPathComponent
                let ext = entry.pathExtension.lowercased()
                if name.hasPrefix(".") && !GeneratedFolder.names.contains(name) { continue }
                guard let stamp = try? Stamp.read(entry), stamp.kind != .other, stamp.device == rootDevice else {
                    skipped += 1
                    continue
                }
                if stamp.kind == .directory {
                    let isGenerated = GeneratedFolder.names.contains(name)
                    if packages.contains(ext) {
                        folders.append(FileEvidence(url: entry, stamp: stamp, bytes: 0, insideProject: insideProject))
                        closedFolders[entry] = .package
                        skipped += 1
                        continue
                    }
                    var size: Int64 = 0
                    if isGenerated && !folder.insideGenerated && !folder.insideOrganized {
                        if let reason = GeneratedFolder.evidence(entry),
                           let tree = try? TreeSummary.read(entry, device: stamp.device) {
                            files += tree.files
                            bytes += tree.bytes
                            size = tree.bytes
                            let manualReview = name == "node_modules" || tree.containsPersonalFormats
                            let detail = manualReview
                                ? "\(tree.files) files. Inspect for local changes or personal files. This folder is excluded from suggested cleanup."
                                : "\(tree.files) files in this build folder. Inspect for local changes before moving the folder."
                            findings.append(Finding(url: entry, category: .buildOutput, bytes: tree.bytes,
                                reason: reason, detail: detail, requiresManualReview: manualReview,
                                verification: .generated(stamp: stamp, digest: tree.digest)))
                        } else {
                            skipped += 1
                        }
                    }
                    let directory = FileEvidence(url: entry, stamp: stamp, bytes: size, insideProject: insideProject)
                    if isGenerated && size > 0 {
                        inventory.append(directory)
                    } else {
                        folders.append(directory)
                    }
                    pending.append((entry, insideProject, folder.insideOrganized || name == "Organized",
                                    folder.insideGenerated || isGenerated))
                    continue
                }
                inventory.append(FileEvidence(url: entry, stamp: stamp, bytes: stamp.length, insideProject: insideProject))
                if folder.insideOrganized || folder.insideGenerated { continue }
                files += 1
                if stamp.links == 1 { bytes += stamp.allocated }
                if !insideProject && stamp.links == 1 && (OrganizeFolder.match(entry) != nil || installers.contains(ext)) {
                    entries.append((entry, stamp))
                }
            }
        }

        let groups = Dictionary(grouping: entries.filter { $0.stamp.length > 0 }, by: { $0.stamp.length })
        var duplicates: Set<URL> = []
        var keepers: Set<URL> = []
        for group in groups.values where group.count > 1 {
            try Task.checkCancellation()
            var digests: [String: [(url: URL, stamp: Stamp)]] = [:]
            for item in group {
                if let hash = try? digestFile(item.url, stamp: item.stamp) { digests[hash, default: []].append(item) }
                else { skipped += 1 }
            }
            for (hash, items) in digests where items.count > 1 {
                let sorted = items.sorted { left, right in
                    let leftName = left.url.lastPathComponent
                    let rightName = right.url.lastPathComponent
                    return leftName.count != rightName.count ? leftName.count < rightName.count : left.url.path < right.url.path
                }
                let keeper = sorted[0].url
                keepers.insert(keeper)
                for item in sorted.dropFirst() {
                    duplicates.insert(item.url)
                    findings.append(Finding(url: item.url, category: .duplicate, bytes: item.stamp.allocated,
                        reason: "The file bytes match another file in this scan.",
                        detail: "Keep \(keeper.lastPathComponent). Both copies are checked again before anything is moved.",
                        verification: .duplicate(stamp: item.stamp, keeper: keeper, digest: hash)))
                }
            }
        }
        for item in entries where !duplicates.contains(item.url) {
            let ext = item.url.pathExtension.lowercased()
            if installers.contains(ext) {
                if keepers.contains(item.url) { continue }
                findings.append(Finding(url: item.url, category: .installer, bytes: item.stamp.allocated,
                    reason: "This is an installer or disk image.",
                    detail: "Check that you can replace it if needed. Installers are excluded from the suggested cleanup.",
                    requiresManualReview: true, verification: .regular(item.stamp)))
            } else if includeOrganizationSuggestions, item.url.deletingLastPathComponent().path == root.path,
                      let category = OrganizeFolder.match(item.url) {
                findings.append(Finding(url: item.url, category: .organize, bytes: item.stamp.allocated,
                    reason: "Grouping this file with similar files is optional.",
                    detail: "The file and its contents are kept when you organize it.",
                    suggestedFolder: category.rawValue, verification: .regular(item.stamp)))
            }
        }
        findings.sort { a, b in
            if a.category != b.category { return Category.allCases.firstIndex(of: a.category)! < Category.allCases.firstIndex(of: b.category)! }
            if a.bytes != b.bytes { return a.bytes > b.bytes }
            return a.url.path < b.url.path
        }
        let fileTree = FileTree(root: root, items: folders + inventory, closedFolders: closedFolders)
        return ScanReport(root: root, scannedFiles: files, scannedBytes: bytes, skipped: skipped,
                          findings: findings, inventory: inventory, fileTree: fileTree, duplicateKeepers: keepers)
    }
}
