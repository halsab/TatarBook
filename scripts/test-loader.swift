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
