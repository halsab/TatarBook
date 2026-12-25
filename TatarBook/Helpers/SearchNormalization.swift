import Foundation

// Shared search key for visible course and dictionary strings. Preserve hamza
// and letter identity; ignore optional marks and invisible directional controls.
enum SearchNormalization {
    static func unmarked(_ text: String) -> String {
        let canonical = text.lowercased().precomposedStringWithCanonicalMapping
        return String(String.UnicodeScalarView(canonical.unicodeScalars.filter {
            switch $0.value {
            case 0x061C, 0x0640, 0x064B...0x0652, 0x0670,
                 0x200C...0x200F, 0x202A...0x202E, 0x2066...0x2069:
                return false
            default:
                return true
            }
        }))
    }

    static func key(_ text: String) -> String {
        unmarked(text).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
