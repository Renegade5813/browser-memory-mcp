import CryptoKit
import Darwin
import Foundation

struct Stamp: Codable, Equatable, Sendable {
    enum Kind: Int, Codable, Sendable { case file, directory, other }
    let kind: Kind
    let device: Int64
    let inode: UInt64
    let length: Int64
    let allocated: Int64
    let modified: Int
    let nanos: Int
    let links: UInt64

    init(_ info: stat) {
        switch info.st_mode & mode_t(S_IFMT) {
        case mode_t(S_IFREG): kind = .file
        case mode_t(S_IFDIR): kind = .directory
        default: kind = .other
        }
        device = Int64(info.st_dev)
        inode = UInt64(info.st_ino)
        length = max(0, Int64(info.st_size))
        allocated = max(0, Int64(info.st_blocks) * 512)
        modified = info.st_mtimespec.tv_sec
        nanos = info.st_mtimespec.tv_nsec
        links = UInt64(info.st_nlink)
    }

    static func read(_ url: URL) throws -> Stamp {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { pointer in
            pointer.map { lstat($0, &info) } ?? -1
        }
        guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return Stamp(info)
    }

    var signature: String {
        "\(kind.rawValue),\(device),\(inode),\(length),\(allocated),\(modified),\(nanos),\(links)"
    }

    func isSameObject(as other: Stamp) -> Bool {
        kind == other.kind && device == other.device && inode == other.inode
    }
}

struct FolderScope {
    let root: URL

    init(_ url: URL) throws {
        guard url.isFileURL else { throw CleanupError.invalidRoot }
        let root = try physicalURL(url)
        let path = root.path
        let home = try physicalURL(FileManager.default.homeDirectoryForCurrentUser).path
        let protected = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/dev", "/private/etc", "/private/var/db", "/private/var/root"]
        let ignoredComponents = Set([".Trash", ".Trashes", ".git", "Organized"])
        guard path != "/", path != home, path != "/Users", path != "/Volumes",
              !protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }),
              !root.pathComponents.contains(where: { ignoredComponents.contains($0) }),
              try Stamp.read(root).kind == .directory else { throw CleanupError.invalidRoot }
        self.root = root
    }

    func checked(_ url: URL) throws -> URL {
        let candidate = url
        guard candidate.path.hasPrefix(root.path + "/") else { throw CleanupError.outsideFolder }
        guard !candidate.pathComponents.contains(".."), !candidate.pathComponents.contains(".") else {
            throw CleanupError.outsideFolder
        }
        var existing = candidate
        while (try? Stamp.read(existing)) == nil && existing.path != root.path {
            existing = existing.deletingLastPathComponent()
        }
        guard try physicalURL(existing).path == existing.path else { throw CleanupError.outsideFolder }
        return candidate
    }
}

func physicalURL(_ url: URL) throws -> URL {
    try url.withUnsafeFileSystemRepresentation { path in
        guard let path, let resolved = Darwin.realpath(path, nil) else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { free(resolved) }
        return URL(fileURLWithFileSystemRepresentation: resolved, isDirectory: false, relativeTo: nil)
    }
}

// Directory-relative operations pin both parents and refuse to traverse symlinks.
final class DirectoryHandle {
    let descriptor: Int32

    init(_ url: URL) throws {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var current = Darwin.open("/", flags)
        guard current >= 0 else { throw currentPOSIXError() }
        do {
            for component in url.pathComponents.dropFirst() {
                let next = Darwin.openat(current, component, flags)
                guard next >= 0 else { throw currentPOSIXError() }
                Darwin.close(current)
                current = next
            }
            descriptor = current
        } catch {
            Darwin.close(current)
            throw error
        }
    }

    deinit { Darwin.close(descriptor) }

    func stamp() throws -> Stamp {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw currentPOSIXError() }
        return Stamp(info)
    }

    func stamp(of name: String) throws -> Stamp {
        var info = stat()
        guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw currentPOSIXError() }
        return Stamp(info)
    }

    func makeDirectory(_ name: String) throws {
        if mkdirat(descriptor, name, 0o755) != 0, errno != EEXIST { throw currentPOSIXError() }
        guard try stamp(of: name).kind == .directory else { throw CleanupError.invalidDestination }
    }

    func move(_ name: String, to target: DirectoryHandle, as destination: String) throws {
        if renameatx_np(descriptor, name, target.descriptor, destination, UInt32(RENAME_EXCL)) != 0 {
            if errno == EEXIST || errno == ENOTEMPTY { throw CleanupError.occupied }
            throw currentPOSIXError()
        }
    }
}

private func currentPOSIXError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}

func hexDigest(_ digest: SHA256.Digest) -> String {
    digest.map { String(format: "%02x", $0) }.joined()
}

func digestFile(_ url: URL, stamp: Stamp) throws -> String {
    guard stamp.kind == .file else { throw CleanupError.changed }
    let descriptor = url.withUnsafeFileSystemRepresentation { pointer in
        pointer.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) } ?? -1
    }
    guard descriptor >= 0 else { throw CleanupError.changed }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(descriptor, &info) == 0, Stamp(info) == stamp else { throw CleanupError.changed }
    var digest = SHA256()
    while let data = try handle.read(upToCount: 128 * 1024), !data.isEmpty { digest.update(data: data) }
    guard fstat(descriptor, &info) == 0, Stamp(info) == stamp else { throw CleanupError.changed }
    return hexDigest(digest.finalize())
}

struct TreeSummary {
    let bytes: Int64
    let files: Int
    let digest: String
    let containsPersonalFormats: Bool

    static func read(_ root: URL, device: Int64) throws -> TreeSummary {
        var files = 0
        var bytes: Int64 = 0
        var hash = SHA256()
        var containsPersonalFormats = false
        let personal: Set<String> = [
            "pdf", "doc", "docx", "pages", "key", "numbers", "pptx", "dmg", "pkg", "psd",
            "txt", "md", "markdown", "csv", "rtf", "tsv"
        ]
        var pending = [root]
        while let folder = pending.popLast() {
            let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for entry in entries {
                let stamp = try Stamp.read(entry)
                guard stamp.device == device else { throw CleanupError.invalidBuild }
                let relative = String(entry.path.dropFirst(root.path.count + 1))
                hash.update(data: Data("\(relative.utf8.count):\(relative)\(stamp.signature)\n".utf8))
                if stamp.kind == .directory { pending.append(entry) }
                if stamp.kind == .file {
                    files += 1
                    if personal.contains(entry.pathExtension.lowercased()) { containsPersonalFormats = true }
                    if stamp.links == 1 { bytes += stamp.allocated }
                }
            }
        }
        return TreeSummary(bytes: bytes, files: files, digest: hexDigest(hash.finalize()), containsPersonalFormats: containsPersonalFormats)
    }
}
