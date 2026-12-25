import Foundation

// Run against the same immutable manifest/book/test/dictionary package used
// by test-course.swift, linking AppManager and its model/service dependencies.
@main
struct AppLifecycleRegression {
    actor Transport {
        var calls = 0
        var hold = false
        var failure: CourseHTTPError?
        var continuation: CheckedContinuation<Void, Never>?
        var archive: CourseArchive

        init(_ archive: CourseArchive) { self.archive = archive }

        func prepare(archive: CourseArchive, hold: Bool = false, failure: CourseHTTPError? = nil) {
            self.archive = archive
            self.hold = hold
            self.failure = failure
        }

        func resume() {
            continuation?.resume()
            continuation = nil
        }

        func fetch(_ path: String) async throws -> Data {
            calls += 1
            // Capture this particular response even if a newer request begins.
            let archive = self.archive
            let failure = self.failure
            if hold {
                hold = false
                await withCheckedContinuation { continuation = $0 }
            }
            if let failure { throw failure }
            if path == "manifest.json" { return try JSONEncoder().encode(archive.manifest) }
            return archive.files[path]!
        }
    }

    @MainActor
    static func wait(_ condition: () async -> Bool) async throws {
        for _ in 0..<500 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        preconditionFailure("Timed out waiting for lifecycle transition")
    }

    @MainActor
    static func main() async throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        let manifest = try JSONDecoder().decode(Manifest.self,
            from: Data(contentsOf: path.appendingPathComponent("manifest.json")))
        let files = try Dictionary(uniqueKeysWithValues: manifest.files.map {
            ($0.path, try Data(contentsOf: path.appendingPathComponent($0.path)))
        })
        let base = CourseArchive(manifest: manifest, files: files)
        let parts = manifest.version.split(separator: ".").map { UInt64($0)! }
        let next = CourseArchive(manifest: Manifest(schemaVersion: manifest.schemaVersion,
            version: "\(parts[0]).\(parts[1]).\(parts[2] + 1)", files: manifest.files), files: files)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "app.lifecycle." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set("Prod", forKey: "course.source")
        // A recent successful check must no longer prevent a new eligible check.
        defaults.set(Date(), forKey: "course.Prod.lastSuccess")
        let transport = Transport(base)
        let loader = CourseLoader(source: .prod, directory: directory, fetch: { try await transport.fetch($0) })
        _ = try loader.store.install(base)
        let app = AppManager(defaults: defaults, makeLoader: { _ in loader })
        let settings = UUID()

        await transport.prepare(archive: next, hold: true)
        app.startOnce()
        try await wait { app.course != nil && app.isOpening }
        try await wait { await transport.continuation != nil }
        app.openSavedCourse()
        precondition(!app.isOpening && !app.isLoading && app.course?.manifest == base.manifest)
        await transport.resume()
        app.startOnce()
        app.updateConfig() // Reading screen cannot request a refresh.
        precondition(!app.isLoading && app.course?.manifest == base.manifest)

        await transport.prepare(archive: next, hold: true)
        app.setSettingsVisible(settings, true)
        try await wait { await transport.continuation != nil }
        app.setSettingsVisible(settings, false)
        precondition(!app.isLoading && app.course?.manifest == base.manifest)
        await transport.resume()

        await transport.prepare(archive: next)
        app.setSettingsVisible(settings, true)
        try await wait { !app.isLoading }
        precondition(app.course?.manifest == next.manifest && app.updateFailure == nil)
        let count = await transport.calls
        app.setSettingsVisible(settings, true)
        app.startOnce()
        precondition(!app.isLoading)
        let repeated = await transport.calls
        precondition(repeated == count)
        app.setSettingsVisible(settings, false)

        await transport.prepare(archive: next, failure: CourseHTTPError(status: 404))
        app.setSettingsVisible(settings, true)
        try await wait { !app.isLoading }
        precondition(app.course?.manifest == next.manifest && app.updateFailure == .notPublished)
        app.setSettingsVisible(settings, false)
        await transport.prepare(archive: next, failure: CourseHTTPError(status: 503))
        app.setSettingsVisible(settings, true)
        try await wait { !app.isLoading }
        precondition(app.updateFailure == .server)
        precondition(AppManager.UpdateFailure(URLError(.notConnectedToInternet)) == .network)
        app.setSettingsVisible(settings, false)

        #if DEBUG
        // Switching while an earlier source is suspended must never reveal the
        // previous source's content or its error, even if it completes later.
        let prodTransport = Transport(base)
        let devTransport = Transport(next)
        let prod = CourseLoader(source: .prod, directory: directory.appendingPathComponent("prod"),
            fetch: { try await prodTransport.fetch($0) })
        let dev = CourseLoader(source: .dev, directory: directory.appendingPathComponent("dev"),
            fetch: { try await devTransport.fetch($0) })
        defaults.set("Prod", forKey: "course.source")
        let switching = AppManager(defaults: defaults, makeLoader: { $0 == .prod ? prod : dev })
        await prodTransport.prepare(archive: base, hold: true, failure: CourseHTTPError(status: 410))
        switching.startOnce()
        try await wait { await prodTransport.continuation != nil }
        switching.selectReadingSource(.dev)
        try await wait { !switching.isLoading }
        precondition(switching.source == .dev && switching.course?.manifest == next.manifest)
        await prodTransport.resume()
        precondition(switching.source == .dev && switching.updateFailure == nil)
        #endif

        print("PASS: cold cache, explicit offline entry, settings-only refresh, cancellation, re-entry and HTTP error categories")
    }
}
