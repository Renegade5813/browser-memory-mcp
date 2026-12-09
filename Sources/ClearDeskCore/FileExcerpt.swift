import Darwin
import Foundation

public struct FileExcerpt: Sendable {
    public let text: String
    public let isPartial: Bool
}

extension FileEvidence {
    public var supportsContentReview: Bool {
        !isDirectory && ["txt", "text", "md", "markdown", "csv", "tsv", "log", "rst"].contains(url.pathExtension.lowercased())
    }

    public func readExcerpt(under folder: URL) throws -> FileExcerpt? {
        guard supportsContentReview else { return nil }
        let source = try FolderScope(folder).checked(url)
        let parent = try DirectoryHandle(source.deletingLastPathComponent())
        let descriptor = openat(parent.descriptor, source.lastPathComponent,
                                O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw CleanupError.changed }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, Stamp(info) == stamp else { throw CleanupError.changed }
        let limit = 3_000
        let bytes = try handle.read(upToCount: limit) ?? Data()
        guard fstat(descriptor, &info) == 0, Stamp(info) == stamp else { throw CleanupError.changed }
        guard !bytes.contains(0) else { return nil }
        let isPartial = stamp.length > Int64(bytes.count)
        // A bounded prefix can end in the middle of a UTF-8 character.
        let text = (0...(isPartial ? min(3, bytes.count) : 0)).lazy
            .compactMap { String(data: bytes.dropLast($0), encoding: .utf8) }.first
        guard let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        guard !clean.isEmpty else { return nil }
        return FileExcerpt(text: clean, isPartial: isPartial)
    }
}
