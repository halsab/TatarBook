import Foundation

enum CourseError: Error {
    case invalidManifest, invalidContent, invalidDownload, staleVersion, networkStatus, storage
}

struct Manifest: Serializable {
    struct File: Serializable {
        let name: FileType
        let path: String
        let version: String
        let sha256: String
    }

    let schemaVersion: Int
    let version: String
    let files: [File]

    func validate() throws {
        guard schemaVersion == 1, CourseVersion(version) != nil,
              files.count == FileType.allCases.count,
              Set(files.map(\.name)) == Set(FileType.allCases),
              files.allSatisfy({
                  $0.path == $0.name.rawValue + ".json" &&
                  CourseVersion($0.version) != nil &&
                  $0.sha256.utf8.count == 64 && $0.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
              }) else { throw CourseError.invalidManifest }
    }

    func file(_ type: FileType) -> File? { files.first { $0.name == type } }
}

// Independent three-component versions for course releases and individual files.
// Limit each component to the exact integer range shared with the publisher.
struct CourseVersion: Comparable {
    private let parts: [UInt64]

    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        var parsed: [UInt64] = []
        for field in fields {
            guard !field.isEmpty,
                  field.utf8.allSatisfy({ (48...57).contains($0) }),
                  field.count == 1 || field.first != "0",
                  let number = UInt64(field),
                  number <= 9_007_199_254_740_991 else { return nil }
            parsed.append(number)
        }
        parts = parsed
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}
