import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("What the repository's files grant and say")
struct FolderTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func property(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The entitlements hold the sandbox, Downloads read and write and the log folder, and nothing that reads")
    func entitlements() throws {
        let entitlements = try property("Resources/entitlements.plist")
        #expect(
            Set(entitlements.keys) == [
                "com.apple.security.app-sandbox",
                "com.apple.security.files.downloads.read-write",
                "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            ])
        #expect(entitlements["com.apple.security.files.downloads.read-write"] as? Bool == true)
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
    }

    @Test("Info.plist asks for Downloads alone, and for no Personal Voice key because Apple documents none")
    func usageDescriptions() throws {
        let info = try property("Resources/Info.plist")
        #expect(info.keys.filter { $0.hasSuffix("UsageDescription") } == ["NSDownloadsFolderUsageDescription"])
    }

    @Test("The manifest has no folder setting and the texts name no root")
    func noRoots() throws {
        let enumerator = FileManager.default.enumerator(at: Self.root.appending(path: "Sources"), includingPropertiesForKeys: nil)
        let code = (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        let texts = ["README.md", "CLAUDE.md", "extension/manifest.json", "scripts/pack.sh"].map { Self.root.appending(path: $0) }
        for file in code + texts {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["write_roots", "writeRoots", "--write-roots", "Folders Claude may"] {
                #expect(!text.contains(word), "\(file.lastPathComponent): \(word)")
            }
        }
    }

    @Test("Downloads is told from other folders, the folder itself included")
    func downloads() {
        #expect(Folders.isInDownloads("/Users/user/Downloads/a.wav", home: "/Users/user"))
        #expect(Folders.isInDownloads("/Users/user/Downloads", home: "/Users/user"))
        #expect(!Folders.isInDownloads("/Users/user/Downloads-old/a.wav", home: "/Users/user"))
        #expect(!Folders.isInDownloads("/Users/user/Documents/a.wav", home: "/Users/user"))
    }

    @Test("No tool takes a folder or a root")
    func noFolderArguments() {
        for tool in ToolCatalog.all() {
            let names = Set((tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys)
            #expect(names.isDisjoint(with: ["write_roots", "folder", "output_folder"]), "\(tool.name)")
        }
    }
}
