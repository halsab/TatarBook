import Foundation

// Exercise the production loader and cache through its actual update entry
// point, injecting only the HTTP transport. Live mode uses URLSession itself.
@main
struct LoaderRegression {
    private enum Failure: Sendable { case http(Int), timeout, corrupt }

    private actor Transport {
        let archive: CourseArchive
        var failures: [String: [Failure]]
        var calls: [String] = []

        init(_ archive: CourseArchive, failures: [String: [Failure]] = [:]) {
            self.archive = archive
            self.failures = failures
        }

        func fetch(_ path: String) throws -> Data {
            calls.append(path)
            if var queue = failures[path], !queue.isEmpty {
                let error = queue.removeFirst()
                failures[path] = queue
                switch error {
                case let .http(status): throw CourseHTTPError(status: status)
                case .timeout: throw URLError(.timedOut)
                case .corrupt: return Data("invalid".utf8)
                }
            }
            return path == "manifest.json" ? try JSONEncoder().encode(archive.manifest) : archive.files[path]!
        }
    }

    private static func check(_ condition: Bool, _ message: String) {
        precondition(condition, message)
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let metadata = try Data(contentsOf: root.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
        let archive = CourseArchive(manifest: manifest, files: try Dictionary(uniqueKeysWithValues: manifest.files.map {
            ($0.path, try Data(contentsOf: root.appendingPathComponent($0.path)))
        }))
        _ = try archive.validated()
        func loader(_ name: String, _ transport: Transport) -> CourseLoader {
            CourseLoader(source: .prod, directory: tmp.appendingPathComponent(name), fetch: { try await transport.fetch($0) })
        }

        let transient = Transport(archive, failures: ["manifest.json": [.http(503), .timeout], "book.json": [.http(502)]])
        let recovered = loader("transient", transient)
        let loaded = try await recovered.update()
        check(loaded.manifest == manifest, "transient retry did not publish")
        let transientCalls = await transient.calls
        check(transientCalls.filter { $0 == "manifest.json" }.count == 3 && transientCalls.filter { $0 == "book.json" }.count == 2 && transientCalls.filter { $0 == "test.json" }.count == 1 && transientCalls.filter { $0 == "dictionary.json" }.count == 1, "unexpected attempt counts")
        check(try recovered.store.read().validated().manifest == manifest, "retry did not persist exact package")

        let permanent = Transport(archive, failures: ["manifest.json": [.http(404)]])
        let missing = loader("missing", permanent)
        do { _ = try await missing.update(); preconditionFailure("accepted 404") }
        catch let e as CourseHTTPError { check(e.status == 404, "wrong HTTP error") }
        check(await permanent.calls == ["manifest.json"], "permanent error retried")
        check(await missing.cachedCourse() == nil, "missing package published")

        let exhausted = Transport(archive, failures: ["test.json": [.http(503), .http(503), .timeout]])
        let first = loader("first-install", exhausted)
        do { _ = try await first.update(); preconditionFailure("exhausted retry accepted") }
        catch let e as URLError { check(e.code == .timedOut, "wrong exhausted error") }
        check(await first.cachedCourse() == nil, "partial package installed")
        check(await exhausted.calls.filter { $0 == "test.json" }.count == 3, "retry not bounded")
        let explicit = try await first.update()
        check(explicit.manifest == manifest, "explicit retry failed")

        let retained = Transport(archive, failures: ["manifest.json": [.http(503), .http(503), .http(503)]])
        let offline = loader("retained", retained)
        _ = try offline.store.install(archive)
        do { _ = try await offline.update(); preconditionFailure("exhausted cached update accepted") }
        catch let e as CourseHTTPError { check(e.status == 503, "wrong cached failure") }
        check(await offline.cachedCourse()?.manifest == manifest, "exhaustion lost cache")
        check(try offline.store.read().validated().manifest == manifest, "exhaustion damaged disk")

        let staleCDN = Transport(archive, failures: ["test.json": [.corrupt]])
        let coherent = loader("coherence", staleCDN)
        let repaired = try await coherent.update()
        check(repaired.manifest == manifest, "cache coherence recovery failed")
        let coherenceCalls = await staleCDN.calls
        check(coherenceCalls.filter { $0 == "manifest.json" }.count == 2 && coherenceCalls.filter { $0 == "book.json" }.count == 1 && coherenceCalls.filter { $0 == "test.json" }.count == 2 && coherenceCalls.filter { $0 == "dictionary.json" }.count == 1, "verified bytes not reused")

        let corruption = Transport(archive, failures: ["test.json": [.corrupt, .corrupt]])
        let corruptLoader = loader("corruption", corruption)
        do { _ = try await corruptLoader.update(); preconditionFailure("accepted corrupt data") }
        catch CourseError.invalidDownload {}
        check(await corruptLoader.cachedCourse() == nil, "corrupt package published")
        check(await corruption.calls.filter { $0 == "test.json" }.count == 2, "checksum repair not bounded")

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

        if let library = loaded.library, let entry = manifest.file(.library) {
            // Old production/cache has no library descriptor. Installing a new
            // course downloads only its new library file, reusing verified core bytes.
            let core = manifest.files.filter { $0.name != .library }
            let parts = manifest.version.split(separator: ".").compactMap { Int($0) }
            precondition(parts.count == 3 && parts[2] > 0)
            let previous = Manifest(schemaVersion: 1, version: "\(parts[0]).\(parts[1]).\(parts[2] - 1)", files: core)
            let oldArchive = CourseArchive(manifest: previous, files: archive.files.filter { $0.key != entry.path })
            check(try oldArchive.validated().library == nil, "old optional library absent incorrectly rejected")
            let partialTransport = Transport(archive)
            let partial = loader("library-addition", partialTransport)
            _ = try partial.store.install(oldArchive)
            let added = try await partial.update()
            check(added.library == library, "library addition was not published")
            check(await partialTransport.calls == ["manifest.json", entry.path], "core payload redownloaded on library addition")
            check(try partial.store.read().validated().library == library, "library not persisted atomically")

            let brokenLibrary = Transport(archive, failures: [entry.path: [.corrupt, .corrupt]])
            let broken = loader("library-corrupt", brokenLibrary)
            _ = try broken.store.install(oldArchive)
            do { _ = try await broken.update(); preconditionFailure("accepted corrupt library") }
            catch CourseError.invalidDownload {}
            check(await broken.cachedCourse()?.manifest == previous, "corrupt library replaced usable core cache")
            check(try broken.store.read().validated().library == nil, "corrupt library partially installed")

            let missingLibrary = Transport(archive, failures: [entry.path: [.http(404)]])
            let missing = loader("library-missing", missingLibrary)
            _ = try missing.store.install(oldArchive)
            do { _ = try await missing.update(); preconditionFailure("accepted missing library") }
            catch let e as CourseHTTPError { check(e.status == 404, "wrong library HTTP error") }
            check(await missing.cachedCourse()?.manifest == previous, "missing library damaged installed core cache")

            // A library-only update retains all three independently hashed core files.
            let libraryParts = library.version.split(separator: ".").compactMap { Int($0) }
            let nextLibrary = LibraryModel(version: "\(libraryParts[0]).\(libraryParts[1]).\(libraryParts[2] + 1)", works: library.works, links: library.links)
            let nextBytes = try JSONEncoder().encode(nextLibrary)
            let nextVersion = "\(parts[0]).\(parts[1]).\(parts[2] + 1)"
            let updatedEntry = Manifest.File(name: .library, path: entry.path, version: nextLibrary.version, sha256: CourseArchive.checksum(nextBytes))
            let nextManifest = Manifest(schemaVersion: 1, version: nextVersion, files: manifest.files.map { $0.name == .library ? updatedEntry : $0 })
            var nextFiles = archive.files
            nextFiles[entry.path] = nextBytes
            let changedTransport = Transport(CourseArchive(manifest: nextManifest, files: nextFiles))
            let changed = loader("library-only", changedTransport)
            _ = try changed.store.install(archive)
            check(try await changed.update().library == nextLibrary, "independent library update failed")
            check(await changedTransport.calls == ["manifest.json", entry.path], "unchanged core payload downloaded")
            let removedManifest = Manifest(schemaVersion: 1, version: nextVersion, files: core)
            let removed = Transport(CourseArchive(manifest: removedManifest, files: oldArchive.files))
            let noDrop = loader("library-drop", removed)
            _ = try noDrop.store.install(archive)
            do { _ = try await noDrop.update(); preconditionFailure("accepted dropped library descriptor") }
            catch CourseError.staleVersion {}
            check(await noDrop.cachedCourse()?.library == library, "descriptor removal lost library")
            print("PASS: optional library addition, independent update, hash reuse and atomic rejection")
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
