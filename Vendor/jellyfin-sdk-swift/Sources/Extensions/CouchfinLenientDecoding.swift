//
// Couchfin: vendored copy of jellyfin-sdk-swift (e69dd035). Changes from upstream:
//   - this file: an enum value the SDK does not know (an Emby-only or newer-server value)
//     decodes as nil, or is dropped from an array, instead of failing the whole response.
//   - this file: a text field that arrives as a number (Emby sends GenreItems, Studios and other
//     name/ID pairs with numeric IDs) decodes as that number's text.
//   - Sources/Entities: required primitive and array properties decode a missing key as an
//     empty value (Emby omits some fields Jellyfin always sends, such as
//     UserPolicy.PasswordResetProviderId).
//

import Foundation

extension KeyedDecodingContainer {

    /// More specific than the standard `decodeIfPresent`, so the generated models pick it up for every
    /// optional `String`-backed enum without being edited.
    func decodeIfPresent<T: Decodable & RawRepresentable>(
        _ type: T.Type,
        forKey key: Key
    ) throws -> T? where T.RawValue == String {
        guard let rawValue = try decodeIfPresent(String.self, forKey: key) else { return nil }

        return T(rawValue: rawValue)
    }

    func decodeIfPresent<T: Decodable & RawRepresentable>(
        _ type: [T].Type,
        forKey key: Key
    ) throws -> [T]? where T.RawValue == String {
        guard let rawValues = try decodeIfPresent([String].self, forKey: key) else { return nil }

        return rawValues.compactMap(T.init(rawValue:))
    }

    /// More specific than the generic `decodeIfPresent`, so every optional `String` in the models accepts a number.
    func decodeIfPresent(_ type: String.Type, forKey key: Key) throws -> String? {
        try decodeIfPresent(LenientString.self, forKey: key)?.value
    }
}

/// Text, or a number written as text.
private struct LenientString: Decodable {

    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let string = try? container.decode(String.self) {
            value = string
        } else if let integer = try? container.decode(Int64.self) {
            value = String(integer)
        } else if let double = try? container.decode(Double.self) {
            value = String(double)
        } else if let bool = try? container.decode(Bool.self) {
            value = String(bool)
        } else {
            value = try container.decode(String.self)
        }
    }
}
