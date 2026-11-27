import Foundation

extension KeyedDecodingContainer {
    func decodeDefault<T: Decodable>(_ type: T.Type, forKey key: Key, default defaultValue: T) -> T {
        (try? decodeIfPresent(type, forKey: key)) ?? defaultValue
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
