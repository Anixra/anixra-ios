import Foundation

/// Accepts any JSON value so a rejected element can be skipped without
/// leaving the unkeyed container stuck on it.
private struct AnyJSONValue: Decodable {
    init(from decoder: Decoder) throws {}
}

extension KeyedDecodingContainer {
    func decodeDefault<T: Decodable>(_ type: T.Type, forKey key: Key, default defaultValue: T) -> T {
        (try? decodeIfPresent(type, forKey: key)) ?? defaultValue
    }

    /// Decodes an array element by element and skips elements that do not
    /// match `type`. Some endpoints mix full objects with bare ids in the same
    /// array (the profile's `collections_preview` does), and one such element
    /// must not wipe out the whole section.
    func decodeLossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        guard var container = try? nestedUnkeyedContainer(forKey: key) else { return [] }
        var result: [T] = []
        while !container.isAtEnd {
            let index = container.currentIndex
            if let value = try? container.decode(T.self) {
                result.append(value)
                continue
            }
            // Advancing past the rejected element keeps the loop finite; the
            // index check is a hard stop if even that does not move.
            _ = try? container.decode(AnyJSONValue.self)
            if container.currentIndex == index { break }
        }
        return result
    }

    func decodeLossyString(forKey key: Key, default defaultValue: String = "") -> String {
        if let value = try? decodeIfPresent(String.self, forKey: key) { return value ?? defaultValue }
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return String(value) }
        return defaultValue
    }

    func decodeLossyInt(forKey key: Key, default defaultValue: Int = 0) -> Int {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value ?? defaultValue }
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        if let value = try? decodeIfPresent(String.self, forKey: key), let number = Int(value) { return number }
        return defaultValue
    }

    func decodeLossyDouble(forKey key: Key, default defaultValue: Double = 0) -> Double {
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return value ?? defaultValue }
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return Double(value) }
        if let value = try? decodeIfPresent(String.self, forKey: key), let number = Double(value) { return number }
        return defaultValue
    }
}
