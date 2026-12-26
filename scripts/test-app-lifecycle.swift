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
        let later = CourseArchive(manifest: Manifest(schemaVersion: manifest.schemaVersion,
            version: "\(parts[0]).\(parts[1]).\(parts[2] + 2)", files: manifest.files), files: files)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "app.lifecycle." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set("Prod", forKey: "course.source")
        let transport = Transport(base)
        let loader = CourseLoader(source: .prod, directory: directory, fetch: { try await transport.fetch($0) })
        _ = try loader.store.install(base)
        let app = AppManager(defaults: defaults, makeLoader: { _ in loader })
        let settings = UUID()

        // A held cold-start network request cannot block the cached reader.
        await transport.prepare(archive: next, hold: true)
        app.startOnce()
        try await wait { app.course?.manifest == base.manifest && app.isLoading }
        try await wait { await transport.continuation != nil }
        app.startOnce()
        app.updateConfig() // Reading screen cannot request a refresh.
        let launchCalls = await transport.calls
        precondition(launchCalls == 1)

        // Briefly opening and leaving Settings must not cancel the launch check.
        app.setSettingsVisible(settings, true)
        app.setSettingsVisible(settings, false)
        precondition(app.isLoading && app.course?.manifest == base.manifest)
        await transport.resume()
        try await wait { !app.isLoading }
        precondition(app.course?.manifest == base.manifest && app.updateFailure == nil)
        let downloaded = await loader.cachedCourse()
        precondition(downloaded?.manifest == next.manifest)

        // A new cold launch exposes the installed data even when offline.
        let restartTransport = Transport(next)
        let restartedLoader = CourseLoader(source: .prod, directory: directory,
            fetch: { try await restartTransport.fetch($0) })
        let restarted = AppManager(defaults: defaults, makeLoader: { _ in restartedLoader })
        await restartTransport.prepare(archive: next, hold: true, failure: CourseHTTPError(status: 503))
        restarted.startOnce()
        try await wait { restarted.course?.manifest == next.manifest && restarted.isLoading }
        try await wait { await restartTransport.continuation != nil }
        await restartTransport.resume()
        try await wait { !restarted.isLoading }
        precondition(restarted.course?.manifest == next.manifest && restarted.updateFailure == .server)

        let afterLaunch = await transport.calls
        app.startOnce()
        app.updateConfig()
        precondition(!app.isLoading)
        let repeatedLaunchCalls = await transport.calls
        precondition(repeatedLaunchCalls == afterLaunch)

        // Entering Settings publishes the staged snapshot; leaving before the
        // new Settings request completes cancels only that request.
        await transport.prepare(archive: later, hold: true)
        app.setSettingsVisible(settings, true)
        try await wait { app.course?.manifest == next.manifest }
        try await wait { await transport.continuation != nil }
        app.setSettingsVisible(settings, false)
        precondition(!app.isLoading && app.course?.manifest == next.manifest)
        await transport.resume()

        await transport.prepare(archive: later)
        app.setSettingsVisible(settings, true)
        try await wait { !app.isLoading }
        precondition(app.course?.manifest == later.manifest && app.updateFailure == nil)
        let count = await transport.calls
        app.setSettingsVisible(settings, true)
        app.startOnce()
        precondition(!app.isLoading)
        let repeated = await transport.calls
        precondition(repeated == count)
        app.setSettingsVisible(settings, false)

        await transport.prepare(archive: later, failure: CourseHTTPError(status: 404))
        app.setSettingsVisible(settings, true)
        try await wait { !app.isLoading }
        precondition(app.course?.manifest == later.manifest && app.updateFailure == .notPublished)
        app.setSettingsVisible(settings, false)
        await transport.prepare(archive: later, failure: CourseHTTPError(status: 503))
        app.setSettingsVisible(settings, true)
        try await wait { !app.isLoading }
        precondition(app.updateFailure == .server)
        precondition(AppManager.UpdateFailure(URLError(.notConnectedToInternet)) == .network)
        app.setSettingsVisible(settings, false)

        // A genuine first load has no data until download succeeds. Failure
        // exposes retry, not a source choice or an invalid empty reader.
        let initialTransport = Transport(base)
        let initialLoader = CourseLoader(source: .prod, directory: directory.appendingPathComponent("empty"),
            fetch: { try await initialTransport.fetch($0) })
        let initial = AppManager(defaults: defaults, makeLoader: { _ in initialLoader })
        await initialTransport.prepare(archive: base, failure: CourseHTTPError(status: 503))
        initial.startOnce()
        try await wait { !initial.isLoading }
        precondition(initial.course == nil && initial.updateFailed)
        await initialTransport.prepare(archive: base, hold: true)
        initial.updateConfig()
        try await wait { await initialTransport.continuation != nil }
        precondition(initial.course == nil && initial.isLoading && !initial.updateFailed)
        await initialTransport.resume()
        try await wait { !initial.isLoading }
        precondition(initial.course?.manifest == base.manifest && !initial.updateFailed)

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

        print("PASS: immediate cold cache, staged background update, offline restart, Settings refresh and cancellation, first-load retry and HTTP error categories")
    }
}
