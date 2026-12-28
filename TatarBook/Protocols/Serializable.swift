protocol Serializable: Codable, Hashable, Sendable {}

// An optional wire field may be omitted, but an explicitly supplied value must
// have its declared type. In particular, JSON null is not an omitted field.
extension KeyedDecodingContainer {
    func decodePresent<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T? {
        contains(key) ? try decode(type, forKey: key) : nil
    }
}
