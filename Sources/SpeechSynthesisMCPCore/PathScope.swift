import Foundation

public struct WriteScopedPath: Sendable, Equatable, Hashable {
    public let path: String

    fileprivate init(path: String) {
        self.path = path
    }
}

public struct PathScope: Sendable {
    private let store: any SpeechStore

    public init(store: any SpeechStore) {
        self.store = store
    }

    private static func normalise(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        return String(path.dropLast())
    }

    public func resolveForWrite(_ raw: String) throws -> WriteScopedPath {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: "output_path", reason: "it is empty")
        }
        return WriteScopedPath(path: Self.normalise(try store.canonicalise(trimmed).path))
    }
}
