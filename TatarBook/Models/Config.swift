import Foundation

enum CourseError: Error {
    case invalidManifest, invalidContent, invalidDownload, staleRevision
}

struct Manifest: Serializable {
    struct File: Serializable {
        let name: FileType
        let path: String
        let revision: Int
        let sha256: String
    }

    let schemaVersion: Int
    let revision: Int
    let files: [File]

    func validate() throws {
        guard schemaVersion == 1, revision > 0,
              files.count == FileType.allCases.count,
              Set(files.map(\.name)) == Set(FileType.allCases),
              files.allSatisfy({
                  $0.path == $0.name.rawValue + ".json" &&
                  $0.revision > 0 && $0.revision <= revision &&
                  $0.sha256.utf8.count == 64 && $0.sha256.allSatisfy(\.isHexDigit)
              }) else { throw CourseError.invalidManifest }
    }

    func file(_ type: FileType) -> File? { files.first { $0.name == type } }
}
