import Foundation
import CryptoKit

// One atomic file per source. Keep exact downloaded bytes for validation and reuse.
struct CourseArchive: Codable {
    let manifest: Manifest
    let files: [String: Data]

    static func checksum(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func decode<T: Decodable>(_ type: FileType) throws -> T {
        guard let entry = manifest.file(type), let data = files[entry.path],
              Self.checksum(data) == entry.sha256 else { throw CourseError.invalidDownload }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func validated() throws -> Course {
        try manifest.validate()
        let course = Course(manifest: manifest, book: try decode(.book),
                            tests: try decode(.test), dictionary: try decode(.dictionary))
        try course.validate()
        return course
    }
}

struct CourseStore {
    let file: URL

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory) {
        file = directory.appendingPathComponent("course-" + source.rawValue + ".plist")
    }

    func read() throws -> CourseArchive {
        let archive = try PropertyListDecoder().decode(CourseArchive.self, from: Data(contentsOf: file))
        excludeFromBackup()
        return archive
    }

    func install(_ archive: CourseArchive) throws -> Course {
        let course = try archive.validated()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(archive).write(to: file, options: .atomic)
        } catch {
            throw CourseError.storage
        }
        excludeFromBackup()
        return course
    }

    // Downloaded course bytes can be recovered from their publication source.
    // Keep them available offline, outside purgable Caches, without backing
    // them up alongside user-created reading positions and bookmarks.
    private func excludeFromBackup() {
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
