import Foundation
public final class Arguments {
    private let values: [String: Value]
    public private(set) var notices: [String] = []

    public init(_ values: [String: Value]?) {
        self.values = values ?? [:]
    }
    public func requireOnly(_ allowed: [String]) throws {
        let unknown = values.keys.filter { !allowed.contains($0) }.sorted()
        guard !unknown.isEmpty else { return }
        throw ToolError.unknownArguments(unknown, allowed: allowed)
    }
    static func requireOnly(_ fields: [String: Value], in context: String, allowed: [String])
        throws
    {
        let unknown = fields.keys.filter { !allowed.contains($0) }.sorted()
        guard !unknown.isEmpty else { return }
        throw ToolError.unknownArguments(unknown, allowed: allowed, in: context)
    }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    public func noteIgnored(_ notice: String) {
        notices.append(notice)
    }

    public func isGiven(_ name: String) -> Bool {
        given(name) != nil
    }

    public func optionalQuantity(_ name: String, in range: ClosedRange<Double>) throws -> Double? {
        guard try optionalDouble(name) != nil else { return nil }
        return try double(name, default: range.lowerBound, in: range)
    }

    public func optionalText(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    public func requiredString(_ name: String) throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: name, reason: "it is empty")
        }
        return trimmed
    }
    public func optionalString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
    public func bool(_ name: String, default fallback: Bool = false) throws -> Bool {
        guard let raw = given(name) else { return fallback }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }

    private func wholeNumber(_ name: String) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return number
    }
    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws
        -> Int
    {
        guard let number = try wholeNumber(name) else { return fallback }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }
    public func double(_ name: String, default fallback: Double, in range: ClosedRange<Double>)
        throws -> Double
    {
        guard let asked = try optionalDouble(name) else { return fallback }
        let used = Swift.min(Swift.max(asked, range.lowerBound), range.upperBound)
        if used != asked {
            notices.append(Notice.adjusted(argument: name, asked: asked, range: range, used: used))
        }
        return used
    }
    public func optionalIdentifier(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let number = try wholeNumber(name) else { return nil }
        try Self.check(number, named: name, in: range)
        return number
    }

    public func requiredIdentifier(_ name: String, in range: ClosedRange<Int>) throws -> Int {
        guard let number = try optionalIdentifier(name, in: range) else {
            throw ToolError.missingArgument(name)
        }
        return number
    }

    static func check(_ number: Int, named name: String, in range: ClosedRange<Int>) throws {
        guard range.contains(number) else {
            throw ToolError.badArgument(
                name: name,
                reason: "a whole number from \(range.lowerBound) to \(range.upperBound) was expected"
            )
        }
    }
    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (
        limit: Int, offset: Int
    ) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: ToolCatalog.offsetRange)
        )
    }
    public func optionalDouble(_ name: String) throws -> Double? {
        guard let raw = given(name) else { return nil }
        return try Self.number(raw, named: name)
    }

    static func number(_ raw: Value, named name: String) throws -> Double {
        guard let value = raw.doubleValue, value.isFinite else {
            throw ToolError.badArgument(name: name, reason: "a number was expected")
        }
        return value
    }
    public func optionalArray(_ name: String) throws -> [Value]? {
        guard let raw = given(name) else { return nil }
        guard case .array(let array) = raw else {
            throw ToolError.badArgument(name: name, reason: "a list was expected")
        }
        return array
    }
}
