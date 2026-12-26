import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Finder aliases through a tool call")
struct AliasDispatchTests {

    private let folder: URL
    private let originals: URL
    private let folderAlias: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "synthesis-alias-\(UUID().uuidString)")
        originals = folder.appending(path: "originals")
        folderAlias = folder.appending(path: "shortcut")
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        try URL.writeBookmarkData(
            try originals.bookmarkData(options: .suitableForBookmarkFile), to: folderAlias)
    }

    private func write(_ store: FakeSpeechStore) async -> ToolOutput {
        await SpeechSynthesisTools(store: store).handle(
            ToolCall(
                name: ToolCatalog.writeName,
                arguments: ["text": "invented", "output_path": .string(folderAlias.appending(path: "a.wav").path)]))
    }

    @Test("A file is written into the original of a folder alias, and the result says so")
    func followed() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FakeSpeechStore()
        let output = await write(store)
        #expect(!output.isError)
        #expect(output.text.contains("is a Finder alias of"))
        let written = store.recorded.withLock { $0.written.first?.path }
        #expect(
            written.map { URL(fileURLWithPath: $0).deletingLastPathComponent().resolvingSymlinksInPath().path }
                == originals.resolvingSymlinksInPath().path)
    }

    @Test("A folder alias whose original is gone fails with the reason, and nothing is written")
    func originalGone() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.removeItem(at: originals)
        let store = FakeSpeechStore()
        let output = await write(store)
        #expect(output.isError)
        #expect(output.text.contains("is a Finder alias whose original cannot be found"))
        #expect(store.recorded.withLock { $0.written.isEmpty })
    }

    @Test("An alias at the name of the output is not followed, so nothing is written through it")
    func outputOnAnAlias() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = originals.appending(path: "kept.wav")
        let alias = folder.appending(path: "alias.wav")
        try Data("x".utf8).write(to: target)
        try URL.writeBookmarkData(try target.bookmarkData(options: .suitableForBookmarkFile), to: alias)
        let store = SystemSpeechStore()
        let resolved = try PathScope(store: store).resolveForWrite(alias.path)
        #expect(URL(fileURLWithPath: resolved.path).lastPathComponent == "alias.wav")
        #expect(store.destinationState(resolved) == .exists)
    }
}
