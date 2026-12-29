import Foundation

/// Exact cache/validation regressions, exercised on Linux using the app models.
@main struct CacheStoreRegression {
    private static func check(_ condition: Bool, _ message: String) {
        precondition(condition, message)
    }

    private static func next(_ version: String) -> String {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        precondition(parts.count == 3)
        return "\(parts[0]).\(parts[1]).\(parts[2] + 1)"
    }

    private static func fixture(_ root: URL) throws -> CourseArchive {
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: root.appendingPathComponent("manifest.json")))
        let files = try Dictionary(uniqueKeysWithValues: manifest.files.map {
            ($0.path, try Data(contentsOf: root.appendingPathComponent($0.path)))
        })
        return CourseArchive(manifest: manifest, files: files)
    }

    private static func wirePaths(_ archive: CourseArchive, immutable: Bool, version: String? = nil) -> CourseArchive {
        let entries = archive.manifest.files.map { entry in
            Manifest.File(name: entry.name, path: immutable ? "content/\(entry.name.rawValue)/\(entry.sha256).json" : entry.name.rawValue + ".json",
                          version: entry.version, sha256: entry.sha256)
        }
        let files = Dictionary(uniqueKeysWithValues: zip(archive.manifest.files, entries).map { old, new in
            (new.path, archive.files[old.path]!)
        })
        return CourseArchive(manifest: Manifest(schemaVersion: 1, version: version ?? archive.manifest.version, files: entries), files: files)
    }

    private static func replacing<T: Encodable>(_ archive: CourseArchive, type: FileType, model: T, version: String) throws -> CourseArchive {
        let bytes = try JSONEncoder().encode(model)
        let hash = CourseArchive.checksum(bytes), path = "content/\(type.rawValue)/\(hash).json"
        let entry = Manifest.File(name: type, path: path, version: version, sha256: hash)
        var files = archive.files
        if let prior = archive.manifest.file(type) { files.removeValue(forKey: prior.path) }
        files[path] = bytes
        var entries = archive.manifest.files.filter { $0.name != type }; entries.append(entry)
        return CourseArchive(manifest: Manifest(schemaVersion: 1, version: next(archive.manifest.version), files: entries), files: files)
    }

    private static func blob(_ store: CourseStore, _ entry: Manifest.File) -> URL {
        store.directory.appendingPathComponent("blobs", isDirectory: true).appendingPathComponent(entry.sha256 + ".json")
    }

    private static func createLegacy(_ archive: CourseArchive, in store: CourseStore) throws {
        try FileManager.default.createDirectory(at: store.legacyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
        try encoder.encode(archive).write(to: store.legacyFile, options: .atomic)
    }

    private static func checkVisibility() {
        func old(_ value: String) -> Bool {
            let visible = String(String.UnicodeScalarView(value.precomposedStringWithCanonicalMapping.unicodeScalars.filter {
                !$0.properties.isDefaultIgnorableCodePoint &&
                    ($0.properties.generalCategory != .control || $0.properties.isWhitespace)
            }))
            return !visible.precomposedStringWithCanonicalMapping.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").isEmpty
        }
        let samples = ["", " ", "\u{200F}\u{202D}\u{2069}", "\u{0000}", "\u{00AD}", "\u{115F}", "\u{1160}",
                       "\u{0301}", " \u{0301}", "\u{FE0F}", "\u{0600}", "\u{0623}", "ا\u{0654}", "Казан", "\u{212B}",
                       "\u{2028}", "\u{00A0}", "...", "٣", "\u{2066}a\u{2069}"]
        for value in samples { check(Course.visible(value) == old(value), "visibility semantics changed") }
        // Sample all scalar categories, including compatibility forms, marks,
        // controls and default ignorables with mixed combinations.
        for code in stride(from: UInt32(0), through: 0x10FFFF, by: 31) {
            guard let scalar = Unicode.Scalar(code) else { continue }
            for value in [String(scalar), "\u{2068}\(scalar)\u{2069}", " \(scalar)\u{0301}"] {
                check(Course.visible(value) == old(value), "visibility semantics changed for scalar \(code)")
            }
        }
    }

    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let base = try fixture(root)
        let old = wirePaths(base, immutable: false)
        let immutable = wirePaths(base, immutable: true, version: next(base.manifest.version))
        let store = CourseStore(source: .prod, directory: dir.appendingPathComponent("migration"))

        try createLegacy(old, in: store)
        let loaded = try store.load()
        check(loaded.archive.rawArchive.files == old.files, "migration changed exact downloaded bytes")
        check(loaded.course.manifest == old.manifest, "migration changed manifest")
        check(FileManager.default.fileExists(atPath: store.manifestFile.path), "missing atomic pointer")
        check(!FileManager.default.fileExists(atPath: store.legacyFile.path), "legacy wasn't retired after success")
        let reloaded = try store.load()
        check(reloaded.archive.rawArchive.files == old.files, "migrated offline restart failed")

        let sentinel = Date(timeIntervalSince1970: 1_700_000_000)
        for entry in old.manifest.files {
            try FileManager.default.setAttributes([.modificationDate: sentinel], ofItemAtPath: blob(store, entry).path)
        }
        let migrated = try store.install(immutable.verified(), reusing: loaded.course)
        check(migrated.book == loaded.course.book && migrated.tests == loaded.course.tests && migrated.dictionary == loaded.course.dictionary,
              "path-only migration altered typed components")
        for entry in old.manifest.files {
            let modified = try FileManager.default.attributesOfItem(atPath: blob(store, entry).path)[.modificationDate] as? Date
            check(modified == sentinel, "path-only update rewrote unchanged bytes")
        }
        // The checked factory's decode closures prove unchanged components are
        // actually reused (not merely equal after decoding a second time).
        _ = try Course.checked(manifest: immutable.manifest, reusing: migrated,
            decodeBook: { preconditionFailure("book redecode") }, decodeTests: { preconditionFailure("tests redecode") },
            decodeDictionary: { preconditionFailure("dictionary redecode") }, decodeLibrary: { preconditionFailure("catalogue redecode") })
        let raw = Course(manifest: migrated.manifest, book: migrated.book, tests: migrated.tests,
                         dictionary: migrated.dictionary, library: migrated.library)
        var requested = 0
        _ = try Course.checked(manifest: immutable.manifest, reusing: raw,
            decodeBook: { requested += 1; return raw.book }, decodeTests: { requested += 1; return raw.tests },
            decodeDictionary: { requested += 1; return raw.dictionary }, decodeLibrary: { requested += 1; return raw.library })
        check(requested == 4, "unvalidated raw snapshot authorized reuse")

        if let library = migrated.library {
            let revision = LibraryModel(version: next(library.version), works: library.works, collections: library.collections)
            let catalogueOnly = try replacing(immutable, type: .library, model: revision, version: revision.version)
            requested = 0
            _ = try Course.checked(manifest: catalogueOnly.manifest, reusing: migrated,
                decodeBook: { preconditionFailure("catalogue-only book redecode") },
                decodeTests: { preconditionFailure("catalogue-only test redecode") },
                decodeDictionary: { preconditionFailure("catalogue-only dictionary redecode") },
                decodeLibrary: { requested += 1; return revision })
            check(requested == 1, "catalogue wasn't decoded once")
            let oldPointer = try Data(contentsOf: store.manifestFile)
            var commitChecks = 0
            do {
                _ = try store.install(catalogueOnly.verified(), reusing: migrated, checkCommit: {
                    commitChecks += 1
                    if commitChecks == 2 { throw CancellationError() }
                })
                preconditionFailure("cancelled pointer was installed")
            } catch is CancellationError {}
            check(try Data(contentsOf: store.manifestFile) == oldPointer, "cancelled update replaced pointer")
            check(try store.load().course.manifest == immutable.manifest, "cancelled update lost valid cache")
            let updated = try store.install(catalogueOnly.verified(), reusing: migrated)
            check(updated.library == revision, "catalogue-only commit did not install changed component")
            for entry in old.manifest.files where entry.name != .library {
                let modified = try FileManager.default.attributesOfItem(atPath: blob(store, entry).path)[.modificationDate] as? Date
                check(modified == sentinel, "catalogue-only update rewrote unchanged core")
            }
            check(!FileManager.default.fileExists(atPath: blob(store, immutable.manifest.file(.library)!).path), "obsolete catalogue blob wasn't pruned")

            // New descriptors may not collide with unchanged core IDs, even
            // when the core's local validation summaries are reused.
            let item = revision.works[0], duplicate = updated.dictionary.content[0].id
            let colliding = LibraryWorkDescriptor(id: duplicate, title: item.title, author: item.author,
                kind: item.kind, level: item.level, version: item.version,
                path: "library/works/\(duplicate)/\(item.sha256).json", sha256: item.sha256)
            let badCatalogue = LibraryModel(version: next(revision.version), works: revision.works + [colliding], collections: revision.collections)
            let invalid = try replacing(catalogueOnly, type: .library, model: badCatalogue, version: badCatalogue.version)
            do { _ = try store.install(invalid.verified(), reusing: updated); preconditionFailure("catalogue collision accepted") }
            catch CourseError.invalidContent {}
            check(try store.load().course.manifest == catalogueOnly.manifest, "invalid catalogue replaced pointer")

            // Removing a word referenced by the unchanged book must still fail
            // graph validation, not be admitted by cached book validation.
            if let linkedID = updated.book.links.first(where: { $0.kind == .word })?.to {
                let dict = DictionaryModel(version: next(updated.dictionary.version), content: updated.dictionary.content.filter { $0.id != linkedID })
                let missing = try replacing(catalogueOnly, type: .dictionary, model: dict, version: dict.version)
                do { _ = try store.install(missing.verified(), reusing: updated); preconditionFailure("dangling unchanged book link accepted") }
                catch CourseError.invalidContent {}
            }

            // Disk corruption after a verified in-memory load must be repaired
            // when installing a coherent later manifest, and not silently read.
            let bookEntry = catalogueOnly.manifest.file(.book)!
            try Data("corrupt".utf8).write(to: blob(store, bookEntry), options: .atomic)
            do { _ = try store.load(); preconditionFailure("corrupt blob accepted") }
            catch CourseError.invalidDownload {}
            _ = try store.install(catalogueOnly.verified(), reusing: updated)
            check(try store.load().course.manifest == catalogueOnly.manifest, "corrupt blob wasn't repaired")
        }

        // A failed migration keeps the original valid offline archive.
        let deferred = CourseStore(source: .prod, directory: dir.appendingPathComponent("deferred"))
        try createLegacy(old, in: deferred)
        try FileManager.default.createDirectory(at: deferred.directory, withIntermediateDirectories: true)
        try Data("blocked".utf8).write(to: deferred.directory.appendingPathComponent("blobs"))
        check(try deferred.load().course.manifest == old.manifest, "storage failure lost old offline package")
        check(FileManager.default.fileExists(atPath: deferred.legacyFile.path), "failed migration removed legacy")
        check(!FileManager.default.fileExists(atPath: deferred.manifestFile.path), "failed migration published pointer")
        do { _ = try VerifiedFile(Data("bad".utf8), expectedSHA256: base.manifest.files[0].sha256); preconditionFailure("unverified file admitted") }
        catch CourseError.invalidDownload {}

        checkVisibility()
        print("PASS: component cache migration, immutable path reuse, atomic pointer cancellation, no core blob rewrites, cross-file validation on partial changes, corruption repair and Unicode visibility")
        if CommandLine.arguments.contains("--benchmark") { try benchmark(base) }
    }

    private static func benchmark(_ archive: CourseArchive) throws {
        let validated = try archive.verified()
        let course = try validated.validated()
        let clock = ContinuousClock()
        func measure(_ name: String, _ operation: () throws -> Int) rethrows {
            var samples: [Double] = [], sum = 0
            for i in 0..<18 {
                let start = clock.now
                sum += try operation()
                let elapsed = start.duration(to: clock.now).components
                if i >= 3 { samples.append((Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) * 1000) }
            }
            samples.sort()
            print("BENCH \(name) p50=\(samples[samples.count/2])ms max=\(samples.last!)ms sink=\(sum)")
        }
        try measure("decode book") { try JSONDecoder().decode(BookModel.self, from: archive.files[archive.manifest.file(.book)!.path]!).content.count }
        try measure("decode tests") { try JSONDecoder().decode(TestModel.self, from: archive.files[archive.manifest.file(.test)!.path]!).content.count }
        try measure("decode dictionary") { try JSONDecoder().decode(DictionaryModel.self, from: archive.files[archive.manifest.file(.dictionary)!.path]!).content.count }
        try measure("decode and validate all verified bytes") { try validated.validated().wordsByID.count }
        try measure("unchanged verified snapshot reuse") { try validated.validated(reusing: course).wordsByID.count }
        measure("dictionary search index") { DictionarySearchIndex.prepare(course.dictionary.content)!.words.count }
    }
}
