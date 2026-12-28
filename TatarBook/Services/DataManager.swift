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
              Self.checksum(data) == entry.sha256 else {
            #if DEBUG
            AppDebugLog.event("decode", "file=\(type.rawValue).json missing or SHA256 mismatch")
            #endif
            throw CourseError.invalidDownload
        }
        #if DEBUG
        AppDebugLog.event("decode", "file=\(entry.path) version=\(entry.version) bytes=\(data.count) SHA256 OK; decoding")
        #endif
        do {
            let decoded = try JSONDecoder().decode(T.self, from: data)
            #if DEBUG
            AppDebugLog.event("decode", "file=\(entry.path) decoded")
            #endif
            return decoded
        } catch {
            #if DEBUG
            AppDebugLog.event("decode", "file=\(entry.path) rejected: \(AppDebugLog.error(error))")
            #endif
            throw error
        }
    }

    func validated() throws -> Course {
        #if DEBUG
        AppDebugLog.event("validate", "package=\(manifest.version) validating manifest and files")
        #endif
        try manifest.validate()
        guard Set(files.keys) == Set(manifest.files.map(\.path)) else { throw CourseError.invalidDownload }
        let library: LibraryModel? = manifest.file(.library) == nil ? nil : try decode(.library)
        let course = Course(manifest: manifest, book: try decode(.book),
                            tests: try decode(.test), dictionary: try decode(.dictionary), library: library)
        #if DEBUG
        AppDebugLog.event("validate", "package=\(manifest.version) cross-file validation roots=\(course.book.content.count) tests=\(course.tests.content.count) words=\(course.dictionary.content.count) links=\(course.book.links.count)")
        #endif
        do {
            try course.validate()
            #if DEBUG
            AppDebugLog.event("validate", "package=\(manifest.version) cross-file validation OK")
            #endif
        } catch {
            #if DEBUG
            AppDebugLog.event("validate", "package=\(manifest.version) rejected: \(AppDebugLog.error(error))")
            #endif
            throw error
        }
        return course
    }
}

struct CourseStore {
    let file: URL

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory) {
        file = directory.appendingPathComponent("course-" + source.rawValue + ".plist")
    }

    func read() throws -> CourseArchive {
        let data = try Data(contentsOf: file)
        #if DEBUG
        AppDebugLog.event("cache", "disk archive read bytes=\(data.count)")
        #endif
        let archive = try PropertyListDecoder().decode(CourseArchive.self, from: data)
        excludeFromBackup()
        return archive
    }

    func install(_ archive: CourseArchive) throws -> Course {
        let course = try archive.validated()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(archive)
            #if DEBUG
            AppDebugLog.event("cache", "package=\(archive.manifest.version) writing atomic archive bytes=\(data.count)")
            #endif
            try data.write(to: file, options: .atomic)
            #if DEBUG
            AppDebugLog.event("cache", "package=\(archive.manifest.version) atomic write complete")
            #endif
        } catch {
            #if DEBUG
            AppDebugLog.event("cache", "package=\(archive.manifest.version) storage failed: \(AppDebugLog.error(error))")
            #endif
            throw CourseError.storage
        }
        excludeFromBackup()
        return course
    }

    // Downloaded course bytes can be recovered from their publication source.
    // Keep them available offline, outside purgable Caches, without backing
    // them up alongside user-created reading positions and bookmarks.
    private func excludeFromBackup() {
        #if !os(Linux)
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #endif
    }
}

/// Downloaded immutable work bytes are separate from the small course archive.
/// Source and verified content hash are the only cache address components.
struct LibraryWorkStore {
    private let directory: URL

    init(source: ReadingDataSource, directory: URL) {
        self.directory = directory.appendingPathComponent("library-" + source.rawValue, isDirectory: true)
    }

    func read(_ descriptor: LibraryWorkDescriptor) throws -> Data {
        try descriptor.validate()
        return try Data(contentsOf: directory.appendingPathComponent(descriptor.sha256 + ".json"))
    }

    func install(_ data: Data, descriptor: LibraryWorkDescriptor) throws {
        try descriptor.validate()
        guard CourseArchive.checksum(data) == descriptor.sha256 else { throw CourseError.invalidDownload }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(descriptor.sha256 + ".json"), options: .atomic)
            #if !os(Linux)
            var folder = directory
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try? folder.setResourceValues(attributes)
            #endif
        } catch { throw CourseError.storage }
    }
}
