import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Version agreement")
struct VersionTests {

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "Resources/Info.plist"))
        return try #require(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The manifest, the server constant and Info.plist carry the same version")
    func versionsAgree() throws {
        #expect(try manifest()["version"] as? String == SpeechSynthesisMCPServer.version)
        #expect(
            try infoPlist()["CFBundleShortVersionString"] as? String == SpeechSynthesisMCPServer.version)
    }

    @Test("The manifest lists exactly the tools the server offers")
    func manifestListsEveryTool() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        #expect(listed.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        for tool in listed {
            #expect((tool["description"] as? String)?.isEmpty == false)
        }
    }

    @Test("The manifest names the extensions the code enforces")
    func manifestStatesTheBounds() throws {
        let description = try #require(try manifest()["long_description"] as? String)
        for fileExtension in ToolCatalog.audioFileExtensions {
            #expect(description.contains(".\(fileExtension)"))
        }
    }

    @Test("The bundle identifier matches the one pack.sh signs with")
    func bundleIdentifierIsPinned() throws {
        let plist = try infoPlist()
        #expect(plist["CFBundleIdentifier"] as? String == "codes.eneko.\(SpeechSynthesisMCPServer.name)")
        #expect(plist["CFBundleName"] as? String == SpeechSynthesisMCPServer.name)
        let script = try String(
            contentsOf: Self.repositoryRoot.appending(path: "scripts/pack.sh"), encoding: .utf8)
        #expect(script.contains("--identifier \"$IDENTIFIER\""))
        #expect(script.contains("NAME=\"\(SpeechSynthesisMCPServer.name)\""))
        #expect(script.contains("IDENTIFIER=\"codes.eneko.$NAME\""))
    }

    @Test("The manifest has no folder setting and the package has no dependency")
    func configurationAndDependencies() throws {
        let server = try #require(try manifest()["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect(configuration["args"] == nil)
        #expect(try manifest()["user_config"] == nil)
        let package = try String(
            contentsOf: Self.repositoryRoot.appending(path: "Package.swift"), encoding: .utf8)
        #expect(!package.contains(".package("))
    }

    @Test("The sources this repository owns hold no comment")
    func noComments() throws {
        let sources = Self.repositoryRoot.appending(path: "Sources")
        let files = try #require(FileManager.default.enumerator(atPath: sources.path))
        let shared = ["MCPServer.swift", "Value.swift", "ToolStandard.swift", "UserHome.swift"]
        for case let name as String in files where name.hasSuffix(".swift") && !shared.contains((name as NSString).lastPathComponent) {
            let text = try String(contentsOf: sources.appending(path: name), encoding: .utf8)
            for line in text.split(separator: "\n")
            where line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                Issue.record("\(name) holds a comment: \(line)")
            }
        }
    }
}
