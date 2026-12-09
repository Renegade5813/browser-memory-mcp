import Foundation

public struct CleanupExecutor: Sendable {
    public init() {}

    public func apply(_ findings: [Finding], under root: URL,
                      onCompleted: ((CompletedAction) throws -> Void)? = nil) -> [ActionOutcome] {
        // Finish duplicate checks while the kept copies are still in their original locations.
        let ordered = findings.filter { $0.category != .organize } + findings.filter { $0.category == .organize }
        let protected = Set(findings.compactMap { $0.keeper?.path })
        var stopped = false
        return ordered.map { finding in
            if stopped {
                return ActionOutcome(finding: finding, action: nil, error: "Stopped because the action history could not be saved.")
            }
            do {
                if finding.category != .organize && protected.contains(finding.url.path) {
                    throw CleanupError.noKeeper
                }
                let action = try applyOne(finding, under: FolderScope(root))
                do {
                    try onCompleted?(action)
                    return ActionOutcome(finding: finding, action: action, error: nil)
                } catch {
                    stopped = true
                    return ActionOutcome(finding: finding, action: action,
                                         error: "Moved, but the action history could not be saved. " + error.localizedDescription)
                }
            } catch {
                return ActionOutcome(finding: finding, action: nil, error: error.localizedDescription)
            }
        }
    }

    private func applyOne(_ finding: Finding, under scope: FolderScope) throws -> CompletedAction {
        let source = try scope.checked(finding.url)
        let sourceParent = try DirectoryHandle(source.deletingLastPathComponent())
        let parentStamp = try sourceParent.stamp()
        let name = source.lastPathComponent
        let stamp = try sourceParent.stamp(of: name)
        let destination: URL

        switch finding.verification {
        case .duplicate(let expected, let keepURL, let expectedDigest):
            guard finding.category == .duplicate, stamp == expected else { throw CleanupError.changed }
            let keeper = try scope.checked(keepURL)
            guard keeper.path != source.path,
                  let keepStamp = try? Stamp.read(keeper),
                  (try? digestFile(keeper, stamp: keepStamp)) == expectedDigest else { throw CleanupError.noKeeper }
            guard try digestFile(source, stamp: stamp) == expectedDigest else { throw CleanupError.changed }
            destination = try trash(source, from: sourceParent, expected: stamp)
        case .generated(let expected, let expectedDigest):
            guard finding.category == .buildOutput, stamp == expected,
                  GeneratedFolder.evidence(source) != nil,
                  try TreeSummary.read(source, device: stamp.device).digest == expectedDigest else {
                throw CleanupError.invalidBuild
            }
            destination = try trash(source, from: sourceParent, expected: stamp)
        case .regular(let expected):
            guard stamp == expected, stamp.kind == .file else { throw CleanupError.changed }
            if finding.category == .organize {
                guard source.deletingLastPathComponent().path == scope.root.path,
                      let folder = finding.suggestedFolder.flatMap(OrganizeFolder.init(rawValue:)),
                      OrganizeFolder.match(source) == folder else { throw CleanupError.invalidDestination }
                try sourceParent.makeDirectory("Organized")
                let organized = scope.root.appendingPathComponent("Organized", isDirectory: true)
                let organizedHandle = try DirectoryHandle(organized)
                guard try organizedHandle.stamp().device == stamp.device else { throw CleanupError.invalidDestination }
                try organizedHandle.makeDirectory(folder.rawValue)
                let target = organized.appendingPathComponent(folder.rawValue, isDirectory: true)
                let targetHandle = try DirectoryHandle(target)
                guard try targetHandle.stamp().device == stamp.device else { throw CleanupError.invalidDestination }
                destination = target.appendingPathComponent(name)
                try checkedMove(name, from: sourceParent, to: targetHandle, as: name, expected: stamp)
            } else {
                let installer = finding.category == .installer && ["dmg", "pkg", "mpkg"].contains(source.pathExtension.lowercased())
                guard finding.category == .manualTrash || installer else {
                    throw CleanupError.invalidDestination
                }
                destination = try trash(source, from: sourceParent, expected: stamp)
            }
        }
        return CompletedAction(id: UUID(), original: source, destination: destination, category: finding.category,
                               date: Date(), root: scope.root, stamp: stamp, originalParent: parentStamp)
    }

    public func undo(_ action: CompletedAction) throws {
        let scope = try FolderScope(action.root)
        let original = try scope.checked(action.original)
        let stored = action.destination
        if action.category == .organize {
            let directory = scope.root.appendingPathComponent("Organized").path + "/"
            guard try scope.checked(stored).path.hasPrefix(directory) else { throw CleanupError.invalidDestination }
        } else {
            guard stored.pathComponents.contains(".Trash") || stored.pathComponents.contains(".Trashes"),
                  try physicalURL(stored).path == stored.path else { throw CleanupError.invalidDestination }
        }
        let sourceParent = try DirectoryHandle(stored.deletingLastPathComponent())
        let targetParent = try DirectoryHandle(original.deletingLastPathComponent())
        guard try targetParent.stamp().isSameObject(as: action.originalParent) else { throw CleanupError.invalidDestination }
        try checkedMove(stored.lastPathComponent, from: sourceParent, to: targetParent,
                        as: original.lastPathComponent, expected: action.stamp)
    }

    private func checkedMove(_ name: String, from source: DirectoryHandle, to target: DirectoryHandle,
                             as destination: String, expected: Stamp) throws {
        guard try source.stamp(of: name) == expected else { throw CleanupError.changed }
        try source.move(name, to: target, as: destination)
    }

    private func trash(_ url: URL, from source: DirectoryHandle, expected: Stamp) throws -> URL {
        let folder = try physicalURL(FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                               appropriateFor: url, create: true))
        guard folder.pathComponents.contains(".Trash") || folder.pathComponents.contains(".Trashes") else {
            throw CleanupError.invalidDestination
        }
        let target = try DirectoryHandle(folder)
        guard try target.stamp().device == expected.device else { throw CleanupError.invalidDestination }
        let originalName = url.lastPathComponent
        let ext = url.pathExtension
        let base = String(url.deletingPathExtension().lastPathComponent.prefix(45))
        for name in [originalName, base + " (Clear Desk " + UUID().uuidString.prefix(8) + ")" + (ext.isEmpty ? "" : "." + ext)] {
            do {
                try checkedMove(originalName, from: source, to: target, as: name, expected: expected)
                return folder.appendingPathComponent(name)
            } catch CleanupError.occupied {
                continue
            }
        }
        throw CleanupError.occupied
    }
}
