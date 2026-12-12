import Foundation

/// Minimal lossless JSON value. Deliberately boring: the wire is JSON, the UI is Swift,
/// and everything in between goes through this type.
public enum JSON: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])
}

// MARK: - Literals

extension JSON: ExpressibleByNilLiteral {
    public init(nilLiteral: ()) { self = .null }
}

extension JSON: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension JSON: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
}

extension JSON: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self = .number(value) }
}

extension JSON: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
}

extension JSON: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: JSON...) { self = .array(elements) }
}

extension JSON: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSON)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

// MARK: - Access

public extension JSON {
    subscript(key: String) -> JSON {
        if case let .object(object) = self { return object[key] ?? .null }
        return .null
    }

    subscript(path: String...) -> JSON {
        path.reduce(self) { $0[$1] }
    }

    var isNull: Bool { if case .null = self { true } else { false } }

    var bool: Bool? { if case let .bool(value) = self { value } else { nil } }
    var int: Int? {
        switch self {
        case let .number(value): return Int(value)
        case let .string(text): return Int(text)
        default: return nil
        }
    }
    var double: Double? {
        switch self {
        case let .number(value): return value
        case let .string(text): return Double(text)
        default: return nil
        }
    }
    var string: String? { if case let .string(value) = self { value } else { nil } }
    var array: [JSON] { if case let .array(value) = self { value } else { [] } }
    var object: [String: JSON]? { if case let .object(value) = self { value } else { nil } }

    /// Decode a JSON string that itself holds JSON (tool-call arguments arrive this way).
    var embeddedJSON: JSON? {
        guard let text = string, let data = text.data(using: .utf8) else { return nil }
        return try? JSON.parse(data)
    }
}

// MARK: - Codec

public extension JSON {
    static func parse(_ data: Data) throws -> JSON {
        let any = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return JSON(any)
    }

    init(_ any: Any) {
        switch any {
        case is NSNull:
            self = .null
        case let value as Bool:
            self = .bool(value)
        case let value as NSNumber:
            // JSONSerialization hands booleans back as NSNumber too; the Bool case above wins.
            self = .number(value.doubleValue)
        case let value as String:
            self = .string(value)
        case let value as [Any]:
            self = .array(value.map(JSON.init))
        case let value as [String: Any]:
            self = .object(value.mapValues(JSON.init))
        default:
            self = .null
        }
    }

    var foundationValue: Any {
        switch self {
        case .null: return NSNull()
        case let .bool(value): return value
        case let .number(value): return value
        case let .string(value): return value
        case let .array(value): return value.map(\.foundationValue)
        case let .object(value): return value.mapValues(\.foundationValue)
        }
    }

    func encode() throws -> Data {
        try JSONSerialization.data(withJSONObject: foundationValue, options: [.fragmentsAllowed])
    }

    func encodedString() -> String {
        (try? encode()).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

// MARK: - Convenience

public extension JSON {
    /// Merge one string-valued field into an object (used to assemble requests).
    func setting(_ key: String, _ value: JSON) -> JSON {
        var fields = object ?? [:]
        fields[key] = value
        return .object(fields)
    }

    /// Pretty print a tool-call argument blob for display; falls back to the raw string.
    var prettyPrinted: String {
        guard let text = string else { return encodedString() }
        guard let data = text.data(using: .utf8), let parsed = try? JSON.parse(data) else { return text }
        return prettyPrint(parsed, indent: 0)
    }

    private func prettyPrint(_ value: JSON, indent: Int) -> String {
        let pad = String(repeating: "  ", count: indent)
        let inner = String(repeating: "  ", count: indent + 1)
        switch value {
        case .null, .bool, .number, .string:
            return scalarText(value)
        case let .array(items):
            guard !items.isEmpty else { return "[]" }
            let body = items.map { inner + prettyPrint($0, indent: indent + 1) }.joined(separator: ",\n")
            return "[\n" + body + "\n" + pad + "]"
        case let .object(fields):
            guard !fields.isEmpty else { return "{}" }
            let body = fields.keys.sorted().map { key in
                inner + "\"" + key + "\": " + prettyPrint(fields[key]!, indent: indent + 1)
            }.joined(separator: ",\n")
            return "{\n" + body + "\n" + pad + "}"
        }
    }

    private func scalarText(_ value: JSON) -> String {
        switch value {
        case .null: return "null"
        case let .bool(v): return v ? "true" : "false"
        case let .number(v): return v == v.rounded() ? String(Int(v)) : String(v)
        case let .string(v): return v
        default: return ""
        }
    }
}
