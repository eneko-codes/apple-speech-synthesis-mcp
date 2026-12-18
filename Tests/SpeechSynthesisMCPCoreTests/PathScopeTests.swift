import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Path scope")
struct PathScopeTests {

    private func scope() -> PathScope { PathScope(store: FakeSpeechStore()) }

    @Test("A path resolves with ~ and .. gone and no trailing slash")
    func resolves() throws {
        #expect(try scope().resolveForWrite("/Users/invented/Downloads/a/../a.wav").path == "/Users/invented/Downloads/a.wav")
        #expect(try scope().resolveForWrite("/Users/invented/Downloads/").path == "/Users/invented/Downloads")
    }

    @Test("A path outside ~/Downloads is not judged here: the sandbox refuses it when the file is created")
    func nothingLimitsAPath() throws {
        #expect(try scope().resolveForWrite("/etc/a.wav").path == "/etc/a.wav")
    }

    @Test("An empty path is refused")
    func empty() {
        #expect(throws: ToolError.self) { try scope().resolveForWrite("  ") }
    }
}

@Suite("Path scope on the real file system")
struct RealPathScopeTests {

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("speech-synthesis-scope-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.resolvingSymlinksInPath()
    }

    @Test("A path through a link names the folder the link points to")
    func symlinkedFolder() throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let real = base.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = base.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let scope = PathScope(store: SystemSpeechStore())
        #expect(try scope.resolveForWrite(link.appendingPathComponent("a.wav").path).path
            == real.appendingPathComponent("a.wav").path)
    }

    @Test("A relative path is refused and a destination is classified")
    func destinations() throws {
        let store = SystemSpeechStore()
        #expect(throws: ToolError.self) { try store.canonicalise("relative/a.wav") }
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let scope = PathScope(store: store)
        let free = try scope.resolveForWrite(base.appendingPathComponent("a.wav").path)
        #expect(store.destinationState(free) == .free)
        try Data("x".utf8).write(to: URL(fileURLWithPath: free.path))
        #expect(store.destinationState(free) == .exists)
        let orphan = try scope.resolveForWrite(base.appendingPathComponent("none/a.wav").path)
        #expect(store.destinationState(orphan) == .parentMissing)
    }

    @Test("A file is claimed once: the second claim finds it, and a folder without permission is told from the sandbox")
    func claims() throws {
        let base = try folder()
        defer {
            chmod(base.path, 0o700)
            try? FileManager.default.removeItem(at: base)
        }
        let url = base.appendingPathComponent("a.wav")
        try WriteJob.claim(url)
        #expect(throws: ToolError.outputExists(path: url.path)) { try WriteJob.claim(url) }
        chmod(base.path, 0o500)
        let blocked = base.appendingPathComponent("b.wav")
        #expect(throws: ToolError.filePermissionRefused(path: blocked.path)) { try WriteJob.claim(blocked) }
        #expect(WriteJob.refusal(creating: EPERM, path: "/p") == .macOSRefused(path: "/p"))
    }
}
