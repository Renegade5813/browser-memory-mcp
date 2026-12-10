import Foundation

public enum DemoFolder {
    public static func create(in directory: URL) throws -> URL {
        let root = directory.appendingPathComponent("Clear Desk Demo " + String(UUID().uuidString.prefix(8)), isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("Sample Project")
        let cache = source.appendingPathComponent(".build")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("// Demo manifest".utf8).write(to: source.appendingPathComponent("Package.swift"), options: .withoutOverwriting)
        try Data("# Sample Project\nRun the class demo from this project folder. Its setup instructions and links are relative to this README.\n".utf8)
            .write(to: source.appendingPathComponent("README.md"), options: .withoutOverwriting)
        try Data("{}".utf8).write(to: cache.appendingPathComponent("workspace-state.json"), options: .withoutOverwriting)
        try Data(repeating: 42, count: 8 * 1024 * 1024).write(to: cache.appendingPathComponent("compiled-demo.bin"), options: .withoutOverwriting)
        let docs = source.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("Drafts"), withIntermediateDirectories: true)
        try Data("Show how the advisor uses the file’s location when answering.\n".utf8)
            .write(to: docs.appendingPathComponent("Demo checklist.txt"), options: .withoutOverwriting)
        let receipt = Data("%PDF-1.1\nSynthetic demo receipt\n%%EOF\n".utf8)
        try receipt.write(to: root.appendingPathComponent("Travel receipt.pdf"), options: .withoutOverwriting)
        try receipt.write(to: root.appendingPathComponent("Travel receipt copy.pdf"), options: .withoutOverwriting)
        try Data("Class demo notes. Bring the signed project rubric on Friday. The professor approved an alternate demo format, and this is the only note of that decision. Follow up before submitting the project.".utf8)
            .write(to: root.appendingPathComponent("Meeting notes.txt"), options: .withoutOverwriting)
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"100\"><circle cx=\"50\" cy=\"50\" r=\"30\" fill=\"green\"/></svg>"
        try Data(svg.utf8).write(to: root.appendingPathComponent("Sketch.svg"), options: .withoutOverwriting)
        try Data("Synthetic installer fixture. Not a disk image.".utf8)
            .write(to: root.appendingPathComponent("Old Installer (demo).dmg"), options: .withoutOverwriting)
        let scratch = root.appendingPathComponent("Abandoned download.crdownload")
        try Data("Synthetic abandoned download from an older session.".utf8).write(to: scratch, options: .withoutOverwriting)
        let oldDate = Date.now.addingTimeInterval(-90 * 86_400)
        for name in ["Abandoned download.crdownload", "Old Installer (demo).dmg"] {
            try FileManager.default.setAttributes([.modificationDate: oldDate],
                                                  ofItemAtPath: root.appendingPathComponent(name).path)
        }
        return root
    }
}
