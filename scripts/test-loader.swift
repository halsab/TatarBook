import Foundation

// Exercise the production loader and cache through its actual update entry
// point, injecting only the HTTP transport. Live mode uses URLSession itself.
@main
struct LoaderRegression {
    private enum Failure: Sendable { case http(Int), timeout, corrupt }

    private actor Transport {
        let archive: CourseArchive
        let workFiles: [String: Data]
        let delayed: Set<String>
        var failures: [String: [Failure]]
        var calls: [String] = []
        var completed: [String] = []
        var requests: [(path: String, fresh: Bool)] = []
        var active = 0
        var maxActive = 0

        init(_ archive: CourseArchive, workFiles: [String: Data] = [:], failures: [String: [Failure]] = [:], delayed: Set<String> = []) {
            self.archive = archive
            self.workFiles = workFiles
            self.failures = failures
            self.delayed = delayed
        }

        func fetch(_ path: String, fresh: Bool = false) async throws -> Data {
            calls.append(path)
            requests.append((path, fresh))
            if path != "manifest.json" {
                active += 1
                maxActive = max(maxActive, active)
            }
            defer { if path != "manifest.json" { active -= 1 } }
            if delayed.contains(path) { try await Task.sleep(for: .seconds(1)) }
            if var queue = failures[path], !queue.isEmpty {
                let error = queue.removeFirst()
                failures[path] = queue
                switch error {
                case let .http(status): throw CourseHTTPError(status: status)
                case .timeout: throw URLError(.timedOut)
                case .corrupt: return Data("invalid".utf8)
                }
            }
            if path == "manifest.json" { return try JSONEncoder().encode(archive.manifest) }
            guard let data = archive.files[path] ?? workFiles[path] else { throw CourseHTTPError(status: 404) }
            completed.append(path)
            return data
        }
    }

    private actor RequestTrace {
        var requests: [(String, Bool)] = []
        func record(_ path: String, _ fresh: Bool) { requests.append((path, fresh)) }
    }

    private static func next(_ version: String) -> String {
        let p = version.split(separator: ".").compactMap { Int($0) }
        return "\(p[0]).\(p[1]).\(p[2] + 1)"
    }

    private static func check(_ condition: Bool, _ message: String) {
        precondition(condition, message)
    }

    private static func checkLogging() {
        var messages = 0
        var errors = 0
        var levels = 0
        var conditions = 0
        func message() -> String { messages += 1; return "logging evaluation probe" }
        func error() -> Error { errors += 1; return CourseHTTPError(status: 503) }
        func level() -> AppLog.Level { levels += 1; return .warning }
        func condition() -> Bool { conditions += 1; return true }
        AppLog.app.debug(message())
        AppLog.app.error(message(), error: error())
        AppLog.app.log(level(), message(), error: error(), when: condition())
        AppLog.app.notice(message(), when: false)
        #if DEBUG
        check(messages == 3 && errors == 2 && levels == 1 && conditions == 1, "Debug logging did not evaluate each enabled argument exactly once")
        check(AppLog.startTime() != nil, "Debug diagnostics lost elapsed timing")
        struct Key: CodingKey {
            let stringValue: String
            let intValue: Int?
            init(stringValue: String) { self.stringValue = stringValue; intValue = nil }
            init(intValue: Int) { self.intValue = intValue; stringValue = String(intValue) }
        }
        let unsafe = DecodingError.keyNotFound(Key(stringValue: "PRIVATE_DYNAMIC_KEY"),
            DecodingError.Context(codingPath: [Key(stringValue: "sections"), Key(intValue: 3)],
                                  debugDescription: "PRIVATE_SOURCE_TEXT"))
        check(AppLog.sanitizedError(unsafe) == "DecodingError.keyNotFound at sections.3.<key>", "decoder leaked dynamic key or content")
        let privateError = NSError(domain: "PRIVATE_ERROR_DOMAIN", code: 23, userInfo: [NSLocalizedDescriptionKey: "PRIVATE_ERROR_TEXT"])
        check(AppLog.sanitizedError(privateError) == "NSError code=23", "NSError leaked domain or content")
        check(AppLog.sanitizedError(CourseHTTPError(status: 503)) == "HTTP 503", "lost HTTP status")
        check(AppLog.fileName("manifest.json") == "manifest.json" && AppLog.fileName("library/works/private-title/secret.json") == "library work" && AppLog.fileName("/private/file") == "<file>", "logging leaked a private path")
        check(AppLog.fileName("content/book/" + String(repeating: "a", count: 64) + ".json") == "book.json" &&
              AppLog.fileName("content/book/private.json") == "<file>", "immutable path not safely identified")
        #else
        check(messages == 0 && errors == 0 && levels == 0 && conditions == 0, "Release evaluated diagnostics")
        check(AppLog.startTime() == nil, "Release still reads a diagnostic clock")
        #endif
        print("PASS: logging levels, lazy arguments and sanitized diagnostics")
    }

    static func main() async throws {
        checkLogging()
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let metadata = try Data(contentsOf: root.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
        let archive = CourseArchive(manifest: manifest, files: try Dictionary(uniqueKeysWithValues: manifest.files.map {
            ($0.path, try Data(contentsOf: root.appendingPathComponent($0.path)))
        }))
        _ = try archive.validated()
        func loader(_ name: String, _ transport: Transport, duration: Duration = .seconds(45)) -> CourseLoader {
            CourseLoader(source: .prod, directory: tmp.appendingPathComponent(name),
                         fetchRequest: { path, fresh, _ in try await transport.fetch(path, fresh: fresh) },
                         maxUpdateDuration: duration)
        }
        let bookPath = manifest.file(.book)!.path
        let testPath = manifest.file(.test)!.path
        let dictionaryPath = manifest.file(.dictionary)!.path
        let corePaths = Set(manifest.files.map(\.path))

        // Cold installation requires one manifest and each changed body once.
        // Hold all bodies briefly to make bounded overlap observable.
        let parallel = Transport(archive, delayed: corePaths)
        let firstParallel = loader("parallel", parallel)
        let checkParallel = try await firstParallel.update()
        check(checkParallel.manifest == manifest, "parallel package not installed")
        let requests = await parallel.calls
        check(requests.first == "manifest.json" && requests.count == corePaths.count + 1 &&
              Set(requests.dropFirst()) == corePaths, "cold load fetched unexpected paths or duplicates")
        check(await parallel.maxActive == min(3, corePaths.count), "independent payloads did not overlap within bound")
        _ = try await firstParallel.update()
        let repeatCalls = await parallel.calls
        check(repeatCalls.count == requests.count + 1 && repeatCalls.last == "manifest.json",
              "unchanged update downloaded payloads")

        let held = Transport(archive, delayed: ["manifest.json"])
        let deadline = loader("deadline", held, duration: .milliseconds(150))
        let deadlineStart = ContinuousClock.now
        do { _ = try await deadline.update(); preconditionFailure("held transfer exceeded deadline and installed") }
        catch let e as URLError { check(e.code == .timedOut, "wrong hard timeout") }
        check(ContinuousClock.now - deadlineStart < .milliseconds(750), "absolute deadline did not cancel held transfer")
        check(await held.calls == ["manifest.json"], "timeout retried")
        check(await deadline.cachedCourse() == nil, "timeout installed data")

        // A failed hydration is not repeated inside the same UI transaction.
        // Installing an external fixture after the failed hydration demonstrates
        // that the explicit hydrated update does not secretly reopen disk.
        let hydration = Transport(archive)
        let hydrated = loader("hydration", hydration)
        check(await hydrated.cachedCourse() == nil, "empty cache was not empty")
        _ = try hydrated.store.install(archive)
        _ = try await hydrated.update(usingHydratedCache: true)
        check(await hydration.calls.count == corePaths.count + 1, "hydrated miss repeated disk read")

        // A lower cached manifest cannot downgrade the installed package;
        // it does get one fresh request to escape a stale CDN response.
        let newer = Manifest(schemaVersion: manifest.schemaVersion, version: next(manifest.version), files: manifest.files)
        let newerArchive = CourseArchive(manifest: newer, files: archive.files)

        // The retired Debug app stored one binary plist per local source. The
        // current main loader imports only an independently verified fallback
        // when there is no usable production cache, leaving the old copy intact.
        func writeFormer(_ source: CourseArchive, folder: String) throws -> URL {
            let directory = tmp.appendingPathComponent(folder)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let path = directory.appendingPathComponent("course-Dev.plist")
            let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
            try encoder.encode(source).write(to: path)
            return path
        }
        let formerFile = try writeFormer(archive, folder: "former-course")
        let priorTransport = Transport(newerArchive)
        let formerLoader = loader("former-course", priorTransport)
        check(await formerLoader.cachedCourse()?.manifest == manifest, "valid former Debug offline course not restored")
        check(try formerLoader.store.read().manifest == manifest && FileManager.default.fileExists(atPath: formerFile.path),
              "valid former cache not atomically adopted or original removed")
        check(await priorTransport.calls.isEmpty, "cache adoption tried network")
        check(try await formerLoader.update(usingHydratedCache: true).manifest == newer, "adopted course did not refresh main")
        check(await priorTransport.calls == ["manifest.json"], "main refresh did not reuse exact adopted bytes")

        _ = try writeFormer(newerArchive, folder: "prefer-prod")
        let preferProd = loader("prefer-prod", Transport(archive))
        _ = try preferProd.store.install(archive)
        check(await preferProd.cachedCourse()?.manifest == manifest, "former cache displaced valid production data")

        _ = try writeFormer(archive, folder: "repair-prod")
        let repairTransport = Transport(archive)
        let repairProd = loader("repair-prod", repairTransport)
        _ = try repairProd.store.install(newerArchive)
        try Data("corrupt manifest pointer".utf8).write(to: repairProd.store.manifestFile)
        check(await repairProd.cachedCourse()?.manifest == manifest, "valid former package did not recover corrupt production cache")
        let repairCalls = await repairTransport.calls
        check(try repairProd.store.read().manifest == manifest && repairCalls.isEmpty,
              "corrupt main pointer not repaired locally from verified fallback")

        var damagedBytes = archive.files
        damagedBytes[bookPath] = Data("not the verified body".utf8)
        let damagedFormer = CourseArchive(manifest: manifest, files: damagedBytes)
        let damagedFormerFile = try writeFormer(damagedFormer, folder: "reject-former")
        let damagedFormerTransport = Transport(archive)
        let rejectFormer = loader("reject-former", damagedFormerTransport)
        check(await rejectFormer.cachedCourse() == nil, "corrupt former Debug cache was accepted")
        _ = try writeFormer(archive, folder: "reject-former") // fix after first miss
        check(await rejectFormer.cachedCourse() == nil, "former Debug import was repeatedly probed")
        check(try await rejectFormer.update(usingHydratedCache: true).manifest == manifest, "rejected fallback blocked normal main load")
        check(await damagedFormerTransport.calls.count == corePaths.count + 1, "normal load after invalid fallback lost payloads")
        check(FileManager.default.fileExists(atPath: damagedFormerFile.path), "former local file was removed")

        let trace = RequestTrace()
        let stale = CourseLoader(source: .prod, directory: tmp.appendingPathComponent("stale-manifest"),
                                 fetchRequest: { path, fresh, _ in
            await trace.record(path, fresh)
            precondition(path == "manifest.json")
            return try JSONEncoder().encode(fresh ? newer : manifest)
        })
        _ = try stale.store.install(newerArchive)
        check(try await stale.update().manifest == newer, "stale manifest did not recover")
        let staleRequests = await trace.requests
        check(staleRequests.map { $0.0 } == ["manifest.json", "manifest.json"] &&
              staleRequests.map { $0.1 } == [false, true], "stale manifest recovery not bounded")

        // The legacy→immutable path migration preserves identical verified
        // bytes and independent component versions (only package version rises).
        let legacyEntries = manifest.files.map {
            Manifest.File(name: $0.name, path: $0.name.rawValue + ".json", version: $0.version, sha256: $0.sha256)
        }
        let legacy = Manifest(schemaVersion: 1, version: manifest.version, files: legacyEntries)
        let legacyFiles = Dictionary(uniqueKeysWithValues: zip(legacyEntries, manifest.files).map {
            ($0.0.path, archive.files[$0.1.path]!)
        })
        let immutableEntries = manifest.files.map {
            Manifest.File(name: $0.name, path: "content/\($0.name.rawValue)/\($0.sha256).json",
                          version: $0.version, sha256: $0.sha256)
        }
        let immutable = Manifest(schemaVersion: 1, version: next(legacy.version), files: immutableEntries)
        let immutableFiles = Dictionary(uniqueKeysWithValues: zip(immutableEntries, manifest.files).map {
            ($0.0.path, archive.files[$0.1.path]!)
        })
        let movingPaths = Transport(CourseArchive(manifest: immutable, files: immutableFiles))
        let migrated = loader("path-migration", movingPaths)
        _ = try migrated.store.install(CourseArchive(manifest: legacy, files: legacyFiles))
        check(try await migrated.update().manifest == immutable, "immutable path migration rejected")
        check(await movingPaths.calls == ["manifest.json"], "path migration re-downloaded verified bytes")
        let rollback = Manifest(schemaVersion: 1, version: next(immutable.version), files: legacyEntries)
        do {
            _ = try await migrated.update { path in
                precondition(path == "manifest.json")
                return try JSONEncoder().encode(rollback)
            }
            preconditionFailure("accepted legacy path rollback")
        } catch CourseError.staleVersion {}

        let transient = Transport(archive, failures: ["manifest.json": [.http(503), .timeout], bookPath: [.http(502)]])
        let recovered = loader("transient", transient)
        let loaded = try await recovered.update()
        check(loaded.manifest == manifest, "transient retry did not publish")
        let transientCalls = await transient.calls
        check(transientCalls.filter { $0 == "manifest.json" }.count == 3 && transientCalls.filter { $0 == bookPath }.count == 2 && transientCalls.filter { $0 == testPath }.count == 1 && transientCalls.filter { $0 == dictionaryPath }.count == 1, "unexpected attempt counts")
        check(try recovered.store.read().validated().manifest == manifest, "retry did not persist exact package")

        let permanent = Transport(archive, failures: ["manifest.json": [.http(404)]])
        let missing = loader("missing", permanent)
        do { _ = try await missing.update(); preconditionFailure("accepted 404") }
        catch let e as CourseHTTPError { check(e.status == 404, "wrong HTTP error") }
        check(await permanent.calls == ["manifest.json"], "permanent error retried")
        check(await missing.cachedCourse() == nil, "missing package published")

        let exhausted = Transport(archive, failures: [testPath: [.http(503), .http(503), .timeout]])
        let first = loader("first-install", exhausted)
        do { _ = try await first.update(); preconditionFailure("exhausted retry accepted") }
        catch let e as URLError { check(e.code == .timedOut, "wrong exhausted error") }
        check(await first.cachedCourse() == nil, "partial package installed")
        check(await exhausted.calls.filter { $0 == testPath }.count == 3, "retry not bounded")
        let explicit = try await first.update()
        check(explicit.manifest == manifest, "explicit retry failed")

        let retained = Transport(archive, failures: ["manifest.json": [.http(503), .http(503), .http(503)]])
        let offline = loader("retained", retained)
        _ = try offline.store.install(archive)
        do { _ = try await offline.update(); preconditionFailure("exhausted cached update accepted") }
        catch let e as CourseHTTPError { check(e.status == 503, "wrong cached failure") }
        check(await offline.cachedCourse()?.manifest == manifest, "exhaustion lost cache")
        check(try offline.store.read().validated().manifest == manifest, "exhaustion damaged disk")

        let staleCDN = Transport(archive, failures: [testPath: [.corrupt]])
        let coherent = loader("coherence", staleCDN)
        let repaired = try await coherent.update()
        check(repaired.manifest == manifest, "cache coherence recovery failed")
        let coherenceCalls = await staleCDN.calls
        check(coherenceCalls.filter { $0 == "manifest.json" }.count == 2 && coherenceCalls.filter { $0 == bookPath }.count == 1 && coherenceCalls.filter { $0 == testPath }.count == 2 && coherenceCalls.filter { $0 == dictionaryPath }.count == 1, "verified bytes not reused")

        // A referenced body missing at a moving edge gets exactly one cache
        // bypass, while a missing manifest remains permanent.
        let bodyMissing = Transport(archive, failures: [testPath: [.http(404)]])
        let recoveredBody = loader("body-missing", bodyMissing)
        _ = try await recoveredBody.update()
        let bodyRequests = await bodyMissing.requests
        check(bodyRequests.filter { $0.path == "manifest.json" }.map { $0.fresh } == [false, true] &&
              bodyRequests.filter { $0.path == testPath }.map { $0.fresh } == [false, true] &&
              bodyRequests.filter { $0.path == bookPath }.count == 1, "body recovery failed or repeated verified transfer")

        let corruption = Transport(archive, failures: [testPath: [.corrupt, .corrupt]])
        let corruptLoader = loader("corruption", corruption)
        do { _ = try await corruptLoader.update(); preconditionFailure("accepted corrupt data") }
        catch CourseError.invalidDownload {}
        check(await corruptLoader.cachedCourse() == nil, "corrupt package published")
        check(await corruption.calls.filter { $0 == testPath }.count == 2, "checksum repair not bounded")

        let cancellation = Transport(archive, failures: ["manifest.json": [.http(503)]])
        let cancelLoader = loader("cancellation", cancellation)
        let task = Task { try await cancelLoader.update() }
        for _ in 0..<100 {
            if !(await cancellation.calls).isEmpty { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        task.cancel()
        do { _ = try await task.value; preconditionFailure("cancelled update installed") }
        catch is CancellationError {}
        check(await cancellation.calls == ["manifest.json"], "cancellation retried")
        check(await cancelLoader.cachedCourse() == nil, "cancelled data installed")

        if let library = loaded.library, let entry = manifest.file(.library), let descriptor = library.works.first {
            let workFiles = try Dictionary(uniqueKeysWithValues: library.works.map { ($0.path, try Data(contentsOf: root.appendingPathComponent($0.path))) })
            // Old production/cache has no library descriptor. Installing a new
            // course downloads only its small catalogue, never any work body.
            let core = manifest.files.filter { $0.name != .library }
            let parts = manifest.version.split(separator: ".").compactMap { Int($0) }
            precondition(parts.count == 3 && parts[2] > 0)
            let previous = Manifest(schemaVersion: 1, version: "\(parts[0]).\(parts[1]).\(parts[2] - 1)", files: core)
            let oldArchive = CourseArchive(manifest: previous, files: archive.files.filter { $0.key != entry.path })
            check(try oldArchive.validated().library == nil, "old optional library absent incorrectly rejected")
            let partialTransport = Transport(archive, workFiles: workFiles)
            let partial = loader("library-addition", partialTransport)
            _ = try partial.store.install(oldArchive)
            let added = try await partial.update()
            check(added.library == library, "library catalogue addition was not published")
            check(await partialTransport.calls == ["manifest.json", entry.path], "core payload redownloaded or work body eagerly downloaded")
            check(try partial.store.read().validated().library == library, "catalogue not persisted atomically")

            let opened = try await partial.loadLibraryWork(descriptor, course: added)
            check(opened.id == descriptor.id && !opened.sections.isEmpty, "tapped exact work not resolved")
            check(await partialTransport.calls == ["manifest.json", entry.path, descriptor.path], "wrong work payload downloaded")
            check(try await partial.loadLibraryWork(descriptor, course: added) == opened, "same hash cache did not reopen")
            check(await partialTransport.calls.count == 3, "cached work redownloaded")
            let offlineTransport = Transport(archive)
            let offline = loader("library-addition", offlineTransport)
            check(try await offline.loadLibraryWork(descriptor, course: added) == opened, "exact work not reusable offline after restart")
            check(await offlineTransport.calls.isEmpty, "offline cache tried network")
            let formerWorkFolder = tmp.appendingPathComponent("former-work").appendingPathComponent("library-Dev")
            try FileManager.default.createDirectory(at: formerWorkFolder, withIntermediateDirectories: true)
            let formerWorkFile = formerWorkFolder.appendingPathComponent(descriptor.sha256 + ".json")
            try workFiles[descriptor.path]!.write(to: formerWorkFile)
            let formerWorkTransport = Transport(archive)
            let formerWork = loader("former-work", formerWorkTransport)
            check(try await formerWork.loadLibraryWork(descriptor, course: added) == opened, "former exact work not restored offline")
            check(await formerWorkTransport.calls.isEmpty, "former work adoption tried network")
            check(FileManager.default.fileExists(atPath: formerWorkFile.path), "old work copy removed")
            let prodWork = LibraryWorkStore(source: .prod, directory: formerWorkFolder.deletingLastPathComponent())
            check(try prodWork.read(descriptor) == workFiles[descriptor.path]!, "former exact work not adopted into main cache")

            let badWorkFolder = tmp.appendingPathComponent("reject-former-work").appendingPathComponent("library-Dev")
            try FileManager.default.createDirectory(at: badWorkFolder, withIntermediateDirectories: true)
            try Data("corrupt former work".utf8).write(to: badWorkFolder.appendingPathComponent(descriptor.sha256 + ".json"))
            let badFormerWorkTransport = Transport(archive, workFiles: workFiles)
            let badFormerWork = loader("reject-former-work", badFormerWorkTransport)
            check(try await badFormerWork.loadLibraryWork(descriptor, course: added) == opened, "invalid former work blocked exact main body")
            check(await badFormerWorkTransport.calls == [descriptor.path], "corrupt former work accepted or network duplicated")

            let isolatedTransport = Transport(archive)
            let isolated = loader("isolated-work-cache", isolatedTransport)
            do { _ = try await isolated.loadLibraryWork(descriptor, course: added); preconditionFailure("cross-cache work reuse") }
            catch let e as CourseHTTPError { check(e.status == 404, "wrong isolated cache rejection") }
            check(await isolatedTransport.calls == [descriptor.path, descriptor.path], "missing referenced work retry not bounded")

            let brokenLibrary = Transport(archive, failures: [entry.path: [.corrupt, .corrupt]])
            let broken = loader("library-corrupt", brokenLibrary)
            _ = try broken.store.install(oldArchive)
            do { _ = try await broken.update(); preconditionFailure("accepted corrupt library catalogue") }
            catch CourseError.invalidDownload {}
            check(await broken.cachedCourse()?.manifest == previous, "corrupt catalogue replaced usable core cache")
            check(try broken.store.read().validated().library == nil, "corrupt catalogue partially installed")

            // Independent catalogue/work versions. Old hash stays readable,
            // but must not be used when the newly selected descriptor changed.
            func next(_ version: String) -> String {
                let p = version.split(separator: ".").compactMap { Int($0) }
                return "\(p[0]).\(p[1]).\(p[2] + 1)"
            }
            let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: workFiles[descriptor.path]!)
            let revised = LibraryWorkPayload(id: payload.id, version: next(payload.version), sections: payload.sections, links: payload.links)
            let revisedBytes = try JSONEncoder().encode(revised)
            let revisedHash = CourseArchive.checksum(revisedBytes)
            let newDescriptor = LibraryWorkDescriptor(id: descriptor.id, title: descriptor.title, author: descriptor.author,
                kind: descriptor.kind, level: descriptor.level, version: revised.version,
                path: "library/works/\(descriptor.id)/\(revisedHash).json", sha256: revisedHash)
            let nextLibrary = LibraryModel(version: next(library.version), works: library.works.map { $0.id == descriptor.id ? newDescriptor : $0 }, collections: library.collections)
            let nextBytes = try JSONEncoder().encode(nextLibrary)
            let nextVersion = next(manifest.version)
            let nextHash = CourseArchive.checksum(nextBytes)
            let nextPath = entry.path == "library.json" ? entry.path : "content/library/\(nextHash).json"
            let updatedEntry = Manifest.File(name: .library, path: nextPath, version: nextLibrary.version, sha256: nextHash)
            let nextManifest = Manifest(schemaVersion: 1, version: nextVersion, files: manifest.files.map { $0.name == .library ? updatedEntry : $0 })
            var nextFiles = archive.files
            nextFiles.removeValue(forKey: entry.path)
            nextFiles[nextPath] = nextBytes
            let nextArchive = CourseArchive(manifest: nextManifest, files: nextFiles)
            let missingNewBody = Transport(nextArchive, workFiles: workFiles)
            let updatedLoader = loader("library-addition", missingNewBody)
            let updated = try await updatedLoader.update()
            check(updated.library == nextLibrary, "independent catalogue update failed")
            check(await missingNewBody.calls == ["manifest.json", nextPath], "unchanged core or work body downloaded during update")
            do { _ = try await updatedLoader.loadLibraryWork(newDescriptor, course: updated); preconditionFailure("silently used old body for updated descriptor") }
            catch let e as CourseHTTPError { check(e.status == 404, "wrong unavailable work error") }
            check(await missingNewBody.calls.last == newDescriptor.path, "updated work did not request exact immutable path")
            check(try await updatedLoader.loadLibraryWork(descriptor, course: added) == opened, "older visible catalogue lost exact cached work")
            var revisedFiles = workFiles; revisedFiles[newDescriptor.path] = revisedBytes
            let revisedTransport = Transport(nextArchive, workFiles: revisedFiles)
            let revisedLoader = loader("library-addition", revisedTransport)
            check(try await revisedLoader.loadLibraryWork(newDescriptor, course: updated).id == descriptor.id, "new body unavailable")
            check(await revisedTransport.calls == [newDescriptor.path], "new body required unrelated fetch")

            let corrupted = Transport(archive, workFiles: workFiles, failures: [descriptor.path: [.corrupt, .corrupt]])
            let corrupt = loader("work-corrupt", corrupted)
            do { _ = try await corrupt.loadLibraryWork(descriptor, course: added); preconditionFailure("accepted corrupt work") }
            catch CourseError.invalidDownload {}
            check(await corrupted.calls == [descriptor.path, descriptor.path], "work hash recovery not bounded")
            let clean = Transport(archive, workFiles: workFiles)
            let cleanRetry = loader("work-corrupt", clean)
            check(try await cleanRetry.loadLibraryWork(descriptor, course: added) == opened, "explicit work retry failed")
            check(await clean.calls == [descriptor.path], "corrupt work was cached")

            // Two concurrent consumers of the same hash share one transfer.
            // Cancelling one consumer must return before transfer completion and
            // must not cancel the other consumer's work.
            let shared = Transport(archive, workFiles: workFiles, delayed: [descriptor.path])
            let dedup = loader("work-dedup", shared)
            let first = Task { try await dedup.loadLibraryWork(descriptor, course: added) }
            let second = Task { try await dedup.loadLibraryWork(descriptor, course: added) }
            for _ in 0..<100 {
                if !(await shared.calls).isEmpty { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            try await Task.sleep(for: .milliseconds(100))
            first.cancel()
            do { _ = try await first.value; preconditionFailure("cancelled reader opened work") }
            catch is CancellationError {}
            check(await shared.completed.isEmpty, "cancelled waiter did not return promptly")
            check(try await second.value == opened, "cancelling one reader cancelled the shared transfer")
            check(await shared.calls == [descriptor.path], "simultaneous work requests did not deduplicate")

            let sharedSuccess = Transport(archive, workFiles: workFiles, delayed: [descriptor.path])
            let resolved = loader("work-shared-success", sharedSuccess)
            async let left = resolved.loadLibraryWork(descriptor, course: added)
            async let right = resolved.loadLibraryWork(descriptor, course: added)
            let (leftResult, rightResult) = try await (left, right)
            check(leftResult == opened && rightResult == opened, "shared work resolved inconsistently")
            check(await sharedSuccess.calls == [descriptor.path], "concurrent valid readers duplicated transfer")
            // Repeated same snapshot opens should hit resolved memory, even
            // if disk becomes unavailable after the original verified install.
            try FileManager.default.removeItem(at: tmp.appendingPathComponent("work-shared-success").appendingPathComponent("library-Prod"))
            check(try await resolved.loadLibraryWork(descriptor, course: added) == opened, "resolved memory work lost")
            check(await sharedSuccess.calls == [descriptor.path], "resolved memory open fetched again")

            let lonely = Transport(archive, workFiles: workFiles, delayed: [descriptor.path])
            let canceled = loader("work-cancel", lonely)
            let pending = Task { try await canceled.loadLibraryWork(descriptor, course: added) }
            for _ in 0..<100 {
                if !(await lonely.calls).isEmpty { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            pending.cancel()
            do { _ = try await pending.value; preconditionFailure("last cancelled reader opened work") }
            catch is CancellationError {}
            check(try await canceled.loadLibraryWork(descriptor, course: added) == opened, "work retry after cancellation failed")
            check(await lonely.calls == [descriptor.path, descriptor.path], "cancelled transfer published a body or prevented retry")

            let removedManifest = Manifest(schemaVersion: 1, version: nextVersion, files: core)
            let removed = Transport(CourseArchive(manifest: removedManifest, files: oldArchive.files))
            let noDrop = loader("library-drop", removed)
            _ = try noDrop.store.install(archive)
            do { _ = try await noDrop.update(); preconditionFailure("accepted dropped library descriptor") }
            catch CourseError.staleVersion {}
            check(await noDrop.cachedCourse()?.library == library, "descriptor removal lost library")
            print("PASS: lightweight catalogue only, immutable on-demand work, exact offline/source cache, separate versions, bounded retry, dedup and cancellation")
        }

        if CommandLine.arguments.contains("--live") {
            // Actual production URLSession cold installation; no injected fetch.
            let live = CourseLoader(source: .prod, directory: tmp.appendingPathComponent("live"))
            let course = try await live.update()
            check(course.manifest == manifest, "live publication differs from checked fixture")
            let restarted = CourseLoader(source: .prod, directory: tmp.appendingPathComponent("live"))
            check(await restarted.cachedCourse()?.manifest == manifest, "live archive not reusable")
            print("PASS: actual production URLSession cold load and offline cache")
        }
        print("PASS: bounded HTTP503/timeout recovery, permanent404, exhausted first install/cache, explicit retry, CDN hash recovery and reuse, corruption and cancellation")
    }
}
