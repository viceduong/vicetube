import Foundation

/// A fully dynamic JSON tree.
///
/// InnerTube responses are deeply nested and YouTube renames renderers on a
/// rolling basis, so the media layer cannot model them with static `Codable`
/// types. Everything is decoded once into `JSONValue` and then harvested by
/// *shape* — see `MediaExtractor` for the rules.
public enum JSONValue: Codable, Sendable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON node in InnerTube payload"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(items): try container.encode(items)
        case let .object(dictionary): try container.encode(dictionary)
        }
    }
}

// MARK: - Path access

public extension JSONValue {
    /// Dot-path lookup that walks objects and array indices.
    ///
    ///     json["contents"]["twoColumnWatchNextResults"]["results"]
    ///
    /// Missing or mistyped segments yield `nil` rather than throwing, because
    /// probing YouTube's tree means most paths are absent most of the time.
    subscript(key: String) -> JSONValue? {
        guard case let .object(dictionary) = self else { return nil }
        return dictionary[key]
    }

    subscript(index: Int) -> JSONValue? {
        guard case let .array(items) = self, items.indices.contains(index) else { return nil }
        return items[index]
    }

    var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    /// YouTube sends some integers as strings and some as numbers; accept both.
    var intValue: Int? {
        switch self {
        case let .number(value): return Int(value)
        case let .string(value): return Int(value)
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case let .number(value): return value
        case let .string(value): return Double(value)
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case let .bool(value) = self { return value }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case let .array(items) = self { return items }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case let .object(dictionary) = self { return dictionary }
        return nil
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}
