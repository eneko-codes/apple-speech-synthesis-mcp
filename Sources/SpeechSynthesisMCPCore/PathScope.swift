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

    private static func followingAliases(_ path: String, includingLast: Bool) throws -> String {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else { return path }
        let standardised = URL(fileURLWithPath: expanded).standardizedFileURL.path
        do {
            let followed = try FinderAlias.following(standardised, includingLast: includingLast)
            return followed == standardised ? path : followed
        } catch let problem as FinderAlias.Problem {
            throw ToolError.aliasNotFollowed(problem)
        }
    }

    public func resolveForWrite(_ raw: String) throws -> WriteScopedPath {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: "output_path", reason: "it is empty")
        }
        return WriteScopedPath(path: Self.normalise(try store.canonicalise(try Self.followingAliases(trimmed, includingLast: false)).path))
    }
}
