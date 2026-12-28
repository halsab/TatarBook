import Foundation
import CryptoKit

/// The former disk envelope and a convenient fixture representation. New
/// installations store immutable verified components and one atomic pointer.
struct CourseArchive: Codable, Sendable {
    let manifest: Manifest
    let files: [String: Data]

    static func checksum(_ data: Data) -> String {
        let hex = Array("0123456789abcdef".utf8)
        var result: [UInt8] = []
        result.reserveCapacity(64)
        for byte in SHA256.hash(data: data) {
            result.append(hex[Int(byte >> 4)])
            result.append(hex[Int(byte & 0x0F)])
        }
        return String(decoding: result, as: UTF8.self)
    }

    func verified() throws -> VerifiedCourseArchive {
        try manifest.validate()
        guard Set(files.keys) == Set(manifest.files.map(\.path)) else { throw CourseError.invalidDownload }
        var verified: [String: VerifiedFile] = [:]
        for entry in manifest.files {
            guard let data = files[entry.path] else { throw CourseError.invalidDownload }
            verified[entry.path] = try VerifiedFile(data, expectedSHA256: entry.sha256)
        }
        return try VerifiedCourseArchive(manifest: manifest, files: verified)
    }

    func validated() throws -> Course { try verified().validated() }
}

/// Proof of the exact digest for immutable bytes. Never accept a caller's flag
/// or a claimed hash instead of computing it at the network/disk boundary.
struct VerifiedFile: Sendable {
    let data: Data
    let sha256: String

    init(_ data: Data, expectedSHA256: String) throws {
        let started = AppLog.startTime()
        let hash = CourseArchive.checksum(data)
        guard hash == expectedSHA256 else {
            AppLog.decode.error("SHA256 mismatch bytes=\(data.count)")
            throw CourseError.invalidDownload
        }
        self.data = data
        sha256 = hash
        AppLog.decode.debug("SHA256 OK bytes=\(data.count) elapsed=\(AppLog.elapsed(since: started))")
    }
}

struct VerifiedCourseArchive: Sendable {
    let manifest: Manifest
    let files: [String: VerifiedFile]

    init(manifest: Manifest, files: [String: VerifiedFile]) throws {
        try manifest.validate()
        guard Set(files.keys) == Set(manifest.files.map(\.path)),
              manifest.files.allSatisfy({ files[$0.path]?.sha256 == $0.sha256 })
        else { throw CourseError.invalidDownload }
        self.manifest = manifest
        self.files = files
    }

    var rawArchive: CourseArchive {
        CourseArchive(manifest: manifest, files: files.mapValues(\.data))
    }

    private func decode<T: Decodable>(_ type: FileType) throws -> T {
        guard let entry = manifest.file(type), let file = files[entry.path] else {
            AppLog.decode.error("file=\(type.rawValue).json missing")
            throw CourseError.invalidDownload
        }
        let started = AppLog.startTime()
        AppLog.decode.debug("file=\(type.rawValue).json version=\(entry.version) bytes=\(file.data.count) decoding")
        do {
            let decoded = try JSONDecoder().decode(T.self, from: file.data)
            AppLog.decode.info("file=\(type.rawValue).json decoded elapsed=\(AppLog.elapsed(since: started))")
            return decoded
        } catch {
            AppLog.decode.error("file=\(type.rawValue).json rejected", error: error)
            throw error
        }
    }

    func validated(reusing previous: Course? = nil) throws -> Course {
        let started = AppLog.startTime()
        AppLog.validate.debug("package=\(manifest.version) validating verified components")
        do {
            let course = try Course.checked(manifest: manifest, reusing: previous,
                decodeBook: { try decode(.book) }, decodeTests: { try decode(.test) },
                decodeDictionary: { try decode(.dictionary) },
                decodeLibrary: { manifest.file(.library) == nil ? nil : try decode(.library) })
            AppLog.validate.info("package=\(manifest.version) cross-file validation OK elapsed=\(AppLog.elapsed(since: started))")
            return course
        } catch {
            AppLog.validate.error("package=\(manifest.version) rejected", error: error)
            throw error
        }
    }
}

/// Only the owning CourseLoader serial actor installs packages for this source.
/// The manifest pointer is the sole commit point: old data remains intact until
/// every required component is staged and verified, including process crashes.
struct CourseStore: Sendable {
    let directory: URL
    let manifestFile: URL
    let legacyFile: URL
    private let blobs: URL

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory) {
        self.directory = directory.appendingPathComponent("course-" + source.rawValue, isDirectory: true)
        manifestFile = self.directory.appendingPathComponent("manifest.json")
        blobs = self.directory.appendingPathComponent("blobs", isDirectory: true)
        legacyFile = directory.appendingPathComponent("course-" + source.rawValue + ".plist")
    }

    private func blobFile(_ sha256: String) -> URL { blobs.appendingPathComponent(sha256 + ".json") }

    private func readCurrent() throws -> VerifiedCourseArchive? {
        let bytes: Data
        do { bytes = try Data(contentsOf: manifestFile) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
        let manifest = try JSONDecoder().decode(Manifest.self, from: bytes)
        try manifest.validate()
        var files: [String: VerifiedFile] = [:]
        for entry in manifest.files {
            let data = try Data(contentsOf: blobFile(entry.sha256))
            files[entry.path] = try VerifiedFile(data, expectedSHA256: entry.sha256)
        }
        return try VerifiedCourseArchive(manifest: manifest, files: files)
    }

    private func readLegacy() throws -> VerifiedCourseArchive {
        let data = try Data(contentsOf: legacyFile)
        AppLog.cache.debug("legacy disk archive read bytes=\(data.count)")
        return try PropertyListDecoder().decode(CourseArchive.self, from: data).verified()
    }

    /// The cold loader verifies exact persisted bytes, decodes once and keeps
    /// its checked immutable snapshot. Migration is opportunistic: a storage
    /// error cannot prevent opening an otherwise valid existing offline copy.
    func load() throws -> (archive: VerifiedCourseArchive, course: Course) {
        let started = AppLog.startTime()
        do {
            if let archive = try readCurrent() {
                let course = try archive.validated()
                // Finish interrupted post-commit cleanup only after confirming
                // the new pointer is usable. Never remove the only valid copy.
                if FileManager.default.fileExists(atPath: legacyFile.path) { try? FileManager.default.removeItem(at: legacyFile) }
                prune(keeping: archive.manifest)
                AppLog.cache.info("disk package verified elapsed=\(AppLog.elapsed(since: started))")
                return (archive, course)
            }
        } catch {
            // An interrupted migration may leave a valid source archive next
            // to an unusable pointer. Recover only that explicitly verified
            // archive; ordinary corrupt caches are still rejected.
            guard FileManager.default.fileExists(atPath: legacyFile.path) else { throw error }
            AppLog.cache.warning("migration pointer unusable; checking legacy cache", error: error)
        }
        let archived = try readLegacy()
        let course = try archived.validated()
        do {
            try publish(archived, checkCommit: {})
            try? FileManager.default.removeItem(at: legacyFile)
            AppLog.cache.notice("legacy package migrated atomically")
        } catch {
            AppLog.cache.warning("migration postponed; validated offline cache retained", error: error)
        }
        return (archived, course)
    }

    // Test/diagnostic access to exact component bytes without changing their
    // wire representation. Production uses load() to avoid a second decode.
    func read() throws -> CourseArchive { try (readCurrent() ?? readLegacy()).rawArchive }

    func install(_ archive: CourseArchive, reusing previous: Course? = nil,
                 checkCommit: () throws -> Void = {}) throws -> Course {
        try install(archive.verified(), reusing: previous, checkCommit: checkCommit)
    }

    func install(_ archive: VerifiedCourseArchive, reusing previous: Course? = nil,
                 checkCommit: () throws -> Void = {}) throws -> Course {
        try checkCommit()
        let course = try archive.validated(reusing: previous)
        try publish(archive, checkCommit: checkCommit)
        // If a valid legacy file was still present after a deferred migration,
        // remove it only once the checked new package has been committed.
        try? FileManager.default.removeItem(at: legacyFile)
        return course
    }

    private func publish(_ archive: VerifiedCourseArchive, checkCommit: () throws -> Void) throws {
        let started = AppLog.startTime()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let pointer: Data
        var written = 0
        do {
            pointer = try encoder.encode(archive.manifest)
            try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
            for entry in archive.manifest.files {
                guard let file = archive.files[entry.path] else { throw CourseError.invalidDownload }
                let destination = blobFile(entry.sha256)
                // Compare exact persisted bytes. A damaged installed component
                // must be repaired even if the in-memory digest was unchanged.
                // Reused, intact components aren't rewritten or rehashed.
                if let existing = try? Data(contentsOf: destination), existing == file.data { continue }
                try file.data.write(to: destination, options: .atomic)
                written += 1
            }
        } catch {
            AppLog.cache.error("component staging failed", error: error)
            throw CourseError.storage
        }
        // Cancellation/deadline/stale-generation errors keep their identity.
        // The atomic pointer write itself is the small, noninterruptible commit.
        let needsPointerWrite = (try? Data(contentsOf: manifestFile)) != pointer
        try checkCommit()
        do {
            if needsPointerWrite { try pointer.write(to: manifestFile, options: .atomic) }
            AppLog.cache.notice("package=\(archive.manifest.version) atomic write complete componentsWritten=\(written) elapsed=\(AppLog.elapsed(since: started))")
        } catch {
            AppLog.cache.error("manifest pointer commit failed", error: error)
            throw CourseError.storage
        }
        excludeFromBackup()
        prune(keeping: archive.manifest)
    }

    /// Pruning is opportunistic, source-local and happens strictly after a
    /// successful pointer commit or a verified read. Interrupted staging can
    /// leave unreferenced blobs, never a partial active package.
    private func prune(keeping manifest: Manifest) {
        let current = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestFile))
        guard current == manifest else { return }
        let referenced = Set(manifest.files.map { $0.sha256 + ".json" })
        guard let entries = try? FileManager.default.contentsOfDirectory(at: blobs, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        for entry in entries where !referenced.contains(entry.lastPathComponent) {
            let hash = entry.deletingPathExtension().lastPathComponent
            guard entry.pathExtension == "json", hash.utf8.count == 64,
                  hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  (try? entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            try? FileManager.default.removeItem(at: entry)
        }
    }

    // Downloaded course bytes can be recovered from their publication source.
    // Keep them available offline, outside purgable Caches, but exclude them
    // from backup alongside user-created reading positions and bookmarks.
    private func excludeFromBackup() {
        #if !os(Linux)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #endif
    }
}

/// Immutable work bytes stay separate from the small course catalogue and its
/// snapshot. A verified file can be shared by all waiters without rehashing.
struct LibraryWorkStore: Sendable {
    private let directory: URL

    init(source: ReadingDataSource, directory: URL) {
        self.directory = directory.appendingPathComponent("library-" + source.rawValue, isDirectory: true)
    }

    func read(_ descriptor: LibraryWorkDescriptor) throws -> Data {
        try descriptor.validate()
        return try Data(contentsOf: directory.appendingPathComponent(descriptor.sha256 + ".json"))
    }

    func readVerified(_ descriptor: LibraryWorkDescriptor) throws -> VerifiedFile {
        try VerifiedFile(read(descriptor), expectedSHA256: descriptor.sha256)
    }

    func install(_ data: Data, descriptor: LibraryWorkDescriptor) throws {
        try install(VerifiedFile(data, expectedSHA256: descriptor.sha256), descriptor: descriptor)
    }

    func install(_ file: VerifiedFile, descriptor: LibraryWorkDescriptor) throws {
        try descriptor.validate()
        guard file.sha256 == descriptor.sha256 else { throw CourseError.invalidDownload }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent(descriptor.sha256 + ".json")
            if (try? Data(contentsOf: destination)) != file.data {
                try file.data.write(to: destination, options: .atomic)
            }
            #if !os(Linux)
            var folder = directory
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try? folder.setResourceValues(attributes)
            #endif
        } catch { throw CourseError.storage }
    }
}
