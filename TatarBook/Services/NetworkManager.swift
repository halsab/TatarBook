import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if DEBUG && canImport(OSLog)
import OSLog
#endif

enum ReadingDataSource: String, Hashable, Sendable {
    // Keep the installed production cache namespace; there is one publication.
    case prod = "Prod"

    var endpoint: URL {
        URL(string: "https://raw.githubusercontent.com/halsab/Database/main/TatarBook/")!
    }
}

struct CourseHTTPError: Error {
    let status: Int
}

// Test transports observe the same freshness and absolute deadline as URLSession.
typealias CourseFetch = @Sendable (String, Bool, ContinuousClock.Instant) async throws -> Data

#if DEBUG && canImport(OSLog)
private final class CourseMetricsDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let source: ReadingDataSource

    init(source: ReadingDataSource) { self.source = source }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let path = task.originalRequest?.url?.path ?? ""
        let file = path.components(separatedBy: "/TatarBook/").last ?? ""
        func milliseconds(_ from: Date?, _ to: Date?) -> String {
            guard let from, let to else { return "n/a" }
            return String(format: "%.1f", to.timeIntervalSince(from) * 1_000)
        }
        for item in metrics.transactionMetrics {
            let name = item.networkProtocolName ?? ""
            let protocolName = ["h2", "h3", "http/1.1", "http/1.0"].contains(name) ? name : "unknown"
            AppLog.network.debug("source=\(source.rawValue) file=\(AppLog.fileName(file)) protocol=\(protocolName) reused=\(item.isReusedConnection) fetchType=\(item.resourceFetchType.rawValue) dnsMs=\(milliseconds(item.domainLookupStartDate, item.domainLookupEndDate)) tlsMs=\(milliseconds(item.secureConnectionStartDate, item.secureConnectionEndDate)) ttfbMs=\(milliseconds(item.requestEndDate, item.responseStartDate)) transferMs=\(milliseconds(item.responseStartDate, item.responseEndDate)) wireBytes=\(item.countOfResponseBodyBytesReceived) decodedBytes=\(item.countOfResponseBodyBytesAfterDecoding)")
        }
    }
}
#endif

/// One session per source; core and library use the same connection pool but
/// their actors never block one another on decoding or disk installation.
private struct CourseTransport: Sendable {
    let source: ReadingDataSource
    let session: URLSession
    let fetchOverride: CourseFetch?
    let duration: Duration
    private static let maxAttempts = 3

    init(source: ReadingDataSource, duration: Duration, fetchOverride: CourseFetch?) {
        self.source = source
        self.duration = duration
        self.fetchOverride = fetchOverride
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 10
        // The operation has an absolute deadline, even when fragmented network
        // traffic keeps the idle timer alive. Allow a slow resource to use its
        // remaining share of the operation budget, rather than a fixed 20s cap.
        config.timeoutIntervalForResource = max(0.001, Self.seconds(duration))
        #if DEBUG && canImport(OSLog)
        session = URLSession(configuration: config, delegate: CourseMetricsDelegate(source: source), delegateQueue: nil)
        #else
        session = URLSession(configuration: config)
        #endif
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    func deadline() -> ContinuousClock.Instant { ContinuousClock.now + duration }

    static func check(_ deadline: ContinuousClock.Instant) throws {
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
    }

    private func download(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant) async throws -> Data {
        var url = path.split(separator: "/").reduce(source.endpoint) { $0.appendingPathComponent(String($1)) }
        if fresh, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            // Recover only once from a stale intermediary representation. The
            // manifest's exact SHA-256 remains authoritative.
            components.queryItems = [URLQueryItem(name: "retry", value: UUID().uuidString)]
            if let freshURL = components.url { url = freshURL }
        }
        try Self.check(deadline)
        let remaining = Self.seconds(deadline - ContinuousClock.now)
        guard remaining > 0 else { throw URLError(.timedOut) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: min(10, remaining))
        // The manifest is the only mutable object in a new publication. Do not
        // trust a locally fresh or unvalidated representation of it on a check.
        if path == "manifest.json" || fresh { request.setValue("no-cache", forHTTPHeaderField: "Cache-Control") }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        AppLog.network.debug("source=\(source.rawValue) file=\(AppLog.fileName(path)) HTTP=\(status) bytes=\(data.count) fresh=\(fresh)")
        guard status == 200 else { throw CourseHTTPError(status: status) }
        return data
    }

    private static func transient(_ error: Error) -> Bool {
        // Do not automatically hammer a rate-limited endpoint (429).
        if let http = error as? CourseHTTPError { return http.status == 408 || (500...599).contains(http.status) }
        if let url = error as? URLError {
            switch url.code {
            case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed, .resourceUnavailable:
                return true
            default: return false
            }
        }
        return false
    }

    private func fetchOnce(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant,
                           customFetch: CourseFetch?) async throws -> Data {
        try Self.check(deadline)
        // URLSession's async transfer responds to task cancellation. The timer
        // races the entire transfer, not just inactivity, and the task group
        // drains both children before returning. Injected test transports should
        // similarly cooperate with cancellation.
        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                if let fetch = customFetch ?? self.fetchOverride { return try await fetch(path, fresh, deadline) }
                return try await self.download(path, fresh: fresh, deadline: deadline)
            }
            group.addTask {
                try await ContinuousClock().sleep(until: deadline)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let data = try await group.next() else { throw URLError(.timedOut) }
            try Self.check(deadline)
            return data
        }
    }

    func fetch(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant,
               using customFetch: CourseFetch? = nil) async throws -> Data {
        for attempt in 1...Self.maxAttempts {
            try Self.check(deadline)
            let started = AppLog.startTime()
            let bypass = fresh || attempt > 1
            AppLog.network.debug("source=\(source.rawValue) file=\(AppLog.fileName(path)) attempt=\(attempt)/\(Self.maxAttempts) fresh=\(bypass)")
            do {
                let bytes = try await fetchOnce(path, fresh: bypass, deadline: deadline, customFetch: customFetch)
                AppLog.network.info("file=\(AppLog.fileName(path)) attempt=\(attempt) received=\(bytes.count) elapsed=\(AppLog.elapsed(since: started))")
                return bytes
            } catch {
                try Task.checkCancellation()
                let delay: Duration = attempt == 1 ? .milliseconds(300) : .milliseconds(900)
                let retry = attempt < Self.maxAttempts && Self.transient(error) && ContinuousClock.now + delay < deadline
                AppLog.network.log(retry ? .warning : .error, "file=\(AppLog.fileName(path)) attempt=\(attempt) elapsed=\(AppLog.elapsed(since: started)) retry=\(retry)", error: error)
                guard retry else { throw error }
                try await Task.sleep(for: delay)
            }
        }
        throw URLError(.timedOut)
    }

    static func publishedBodyMissing(_ error: Error) -> Bool {
        guard let error = error as? CourseHTTPError else { return false }
        return error.status == 404 || error.status == 410
    }
}

// Disk reads, validation and package installation are isolated from the UI.
actor CourseLoader {
    let source: ReadingDataSource
    nonisolated let store: CourseStore
    private let transport: CourseTransport
    private nonisolated let libraryResolver: LibraryWorkResolver
    private static let maxConcurrentFiles = 3

    private struct Snapshot {
        let archive: VerifiedCourseArchive
        let course: Course
    }

    private var snapshot: Snapshot?
    private var hasCheckedFormerCache = false

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory,
         fetch: (@Sendable (String) async throws -> Data)? = nil,
         fetchRequest: CourseFetch? = nil, maxUpdateDuration: Duration = .seconds(45)) {
        self.source = source
        store = CourseStore(source: source, directory: directory)
        let fetchOverride: CourseFetch?
        if let fetchRequest { fetchOverride = fetchRequest }
        else if let fetch { fetchOverride = { path, _, _ in try await fetch(path) } }
        else { fetchOverride = nil }
        let transport = CourseTransport(source: source, duration: maxUpdateDuration, fetchOverride: fetchOverride)
        self.transport = transport
        libraryResolver = LibraryWorkResolver(transport: transport, store: LibraryWorkStore(source: source, directory: directory),
                                              formerCache: directory.appendingPathComponent("library-Dev", isDirectory: true))
    }

    func cachedCourse() -> Course? {
        readCacheIfNeeded()
        return snapshot?.course
    }

    private func readCacheIfNeeded() {
        if let snapshot {
            AppLog.cache.debug("source=\(source.rawValue) memory hit package=\(snapshot.archive.manifest.version)")
            return
        }
        let interval = AppLog.course.beginInterval("Cache hydration")
        defer { AppLog.course.endInterval(interval) }
        let start = AppLog.startTime()
        do {
            let loaded = try store.load()
            snapshot = Snapshot(archive: loaded.archive, course: loaded.course)
            AppLog.cache.info("source=\(source.rawValue) disk hit package=\(loaded.archive.manifest.version) elapsed=\(AppLog.elapsed(since: start))")
        } catch {
            AppLog.cache.log((error as? CocoaError)?.code == .fileReadNoSuchFile ? .debug : .warning,
                             "source=\(source.rawValue) no usable disk package elapsed=\(AppLog.elapsed(since: start))", error: error)
            adoptFormerLocalCache()
        }
    }

    /// The app previously used a local Dev plist in Debug builds. With a
    /// single main publication, preserve a verified offline copy only when the
    /// production cache is absent or unusable. Never request the former source;
    /// the normal cold-start main manifest check still runs immediately after
    /// the cached course is exposed.
    private func adoptFormerLocalCache() {
        guard !hasCheckedFormerCache else { return }
        hasCheckedFormerCache = true
        let former = store.legacyFile.deletingLastPathComponent().appendingPathComponent("course-Dev.plist")
        do {
            let data = try Data(contentsOf: former)
            let archive = try PropertyListDecoder().decode(CourseArchive.self, from: data).verified()
            let course = try archive.validated()
            snapshot = Snapshot(archive: archive, course: course)
            do {
                _ = try store.install(archive, reusing: course)
                AppLog.cache.notice("former local package adopted version=\(archive.manifest.version)")
            } catch {
                // Keep both the verified in-memory course and the original
                // local file. The next launch can retry the atomic adoption.
                AppLog.cache.warning("former local package adoption postponed", error: error)
            }
        } catch {
            AppLog.cache.log((error as? CocoaError)?.code == .fileReadNoSuchFile ? .debug : .warning,
                             "no usable former local package", error: error)
        }
    }

    nonisolated func loadLibraryWork(_ descriptor: LibraryWorkDescriptor, course: Course) async throws -> LibraryWork {
        try await libraryResolver.load(descriptor, course: course)
    }

    // AppManager presents cachedCourse first, then starts this exact update.
    // Avoid repeating a failed (possibly expensive) disk validation in the same
    // transaction; independent calls still recover a newly available disk cache.
    func update(usingHydratedCache: Bool = false) async throws -> Course {
        try await update(fetching: nil, usingHydratedCache: usingHydratedCache)
    }

    func update(fetch: @escaping @Sendable (String) async throws -> Data) async throws -> Course {
        try await update(fetching: { path, _, _ in try await fetch(path) }, usingHydratedCache: false)
    }

    private enum CoherenceFailure: Error {
        case staleManifest
        case bodyMissing(CourseHTTPError)
        case checksum

        var publicError: Error {
            switch self {
            case .staleManifest: return CourseError.staleVersion
            case let .bodyMissing(error): return error
            case .checksum: return CourseError.invalidDownload
            }
        }
    }

    private func update(fetching fetch: CourseFetch?, usingHydratedCache: Bool) async throws -> Course {
        try Task.checkCancellation()
        let deadline = transport.deadline()
        let start = AppLog.startTime()
        let interval = AppLog.course.beginInterval("Course update")
        defer { AppLog.course.endInterval(interval) }
        AppLog.course.info("source=\(source.rawValue) update begin")
        defer { AppLog.course.info("source=\(source.rawValue) update ended elapsed=\(AppLog.elapsed(since: start))") }
        if !usingHydratedCache { readCacheIfNeeded() }
        var staged: [String: VerifiedFile] = [:]
        for recovery in [false, true] {
            let manifest = try await fetchManifest(fetch, fresh: recovery, deadline: deadline)
            do {
                return try await install(manifest, fetch: fetch, fresh: recovery, deadline: deadline, staged: &staged)
            } catch let failure as CoherenceFailure {
                guard !recovery else { throw failure.publicError }
                AppLog.course.warning("publication representations disagree; refreshing manifest once")
            }
        }
        throw CourseError.invalidDownload
    }

    private func fetchManifest(_ fetch: CourseFetch?, fresh: Bool, deadline: ContinuousClock.Instant) async throws -> Manifest {
        let metadata = try await transport.fetch("manifest.json", fresh: fresh, deadline: deadline, using: fetch)
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
            try manifest.validate()
            try CourseTransport.check(deadline)
            AppLog.course.info("manifest validated package=\(manifest.version) files=\(manifest.files.count) versions=\(manifest.files.map { "\($0.name.rawValue):\($0.version)" }.joined(separator: ","))")
            return manifest
        } catch {
            AppLog.course.error("manifest rejected", error: error)
            throw error
        }
    }

    // The only same-version descriptor change permitted is the exact migration
    // from the mutable legacy name to its content-addressed URL.
    private func validateAdvance(_ manifest: Manifest, from old: Manifest, allowCoherenceRetry: Bool) throws {
        if manifest == old { return }
        guard let nextVersion = CourseVersion(manifest.version),
              let previousVersion = CourseVersion(old.version) else { throw CourseError.staleVersion }
        if nextVersion < previousVersion && allowCoherenceRetry { throw CoherenceFailure.staleManifest }
        guard nextVersion > previousVersion,
              old.file(.library) == nil || manifest.file(.library) != nil else { throw CourseError.staleVersion }
        for entry in manifest.files {
            guard let prior = old.file(entry.name), prior != entry else { continue }
            let legacy = prior.name.rawValue + ".json"
            let immutable = "content/\(entry.name.rawValue)/\(entry.sha256).json"
            if prior.path == legacy, entry.path == immutable,
               prior.sha256 == entry.sha256, prior.version == entry.version { continue }
            // Never go back to a moving path after the immutable contract.
            guard prior.path == legacy || entry.path == immutable,
                  let next = CourseVersion(entry.version), let previous = CourseVersion(prior.version),
                  next > previous else { throw CourseError.staleVersion }
        }
    }

    private struct DownloadResult: Sendable {
        let entry: Manifest.File
        let result: Result<VerifiedFile, Error>
    }

    private func downloadChanged(_ entries: [Manifest.File], fetch: CourseFetch?, fresh: Bool,
                                 deadline: ContinuousClock.Instant, staged: inout [String: VerifiedFile]) async throws {
        let transport = transport
        // Capture successes even when a sibling's representation is stale, so
        // the bounded recovery never re-downloads verified unchanged bytes.
        var failures: [String: Error] = [:]
        let download: @Sendable (Manifest.File) async -> DownloadResult = { entry in
            do {
                let bytes = try await transport.fetch(entry.path, fresh: fresh, deadline: deadline, using: fetch)
                try CourseTransport.check(deadline)
                let file = try VerifiedFile(bytes, expectedSHA256: entry.sha256)
                try CourseTransport.check(deadline)
                return DownloadResult(entry: entry, result: .success(file))
            } catch { return DownloadResult(entry: entry, result: .failure(error)) }
        }
        await withTaskGroup(of: DownloadResult.self) { group in
            var iterator = entries.makeIterator()
            for _ in 0..<min(Self.maxConcurrentFiles, entries.count) {
                guard let entry = iterator.next() else { break }
                group.addTask { await download(entry) }
            }
            while let result = await group.next() {
                switch result.result {
                case let .success(file):
                    staged[result.entry.sha256] = file
                    AppLog.course.info("file=\(result.entry.name.rawValue) version=\(result.entry.version) SHA256 OK bytes=\(file.data.count)")
                case let .failure(error): failures[result.entry.path] = error
                }
                if Task.isCancelled { group.cancelAll() }
                else if let entry = iterator.next() { group.addTask { await download(entry) } }
            }
        }
        try CourseTransport.check(deadline)
        for entry in entries {
            guard let error = failures[entry.path] else { continue }
            if let courseError = error as? CourseError, case .invalidDownload = courseError { throw CoherenceFailure.checksum }
            if CourseTransport.publishedBodyMissing(error), let http = error as? CourseHTTPError { throw CoherenceFailure.bodyMissing(http) }
            throw error
        }
    }

    private func install(_ manifest: Manifest, fetch: CourseFetch?, fresh: Bool, deadline: ContinuousClock.Instant,
                         staged: inout [String: VerifiedFile]) async throws -> Course {
        let cached = snapshot
        if let cached {
            if cached.archive.manifest == manifest { return cached.course }
            try validateAdvance(manifest, from: cached.archive.manifest, allowCoherenceRetry: true)
        }

        // Reuse by component identity and verified hash, not the URL: the same
        // bytes remain valid when a legacy mutable path becomes immutable.
        var files: [String: VerifiedFile] = [:]
        var pending: [Manifest.File] = []
        for entry in manifest.files {
            if let prior = cached?.archive.manifest.file(entry.name), prior.sha256 == entry.sha256,
               let file = cached?.archive.files[prior.path] {
                files[entry.path] = file
            } else if let file = staged[entry.sha256] {
                files[entry.path] = file
            } else {
                pending.append(entry)
            }
        }
        if !pending.isEmpty {
            try await downloadChanged(pending, fetch: fetch, fresh: fresh, deadline: deadline, staged: &staged)
            for entry in pending {
                guard let file = staged[entry.sha256] else { throw CourseError.invalidDownload }
                files[entry.path] = file
            }
        }
        try CourseTransport.check(deadline)

        // Actor reentrancy: another transaction may have committed while these
        // independent transfers were suspended. Recheck monotonic versions
        // against the *current* snapshot. A newer coherent package may win;
        // never roll back a component or an entire package.
        if let current = snapshot {
            if current.archive.manifest == manifest { return current.course }
            try validateAdvance(manifest, from: current.archive.manifest, allowCoherenceRetry: false)
        }
        let archive = try VerifiedCourseArchive(manifest: manifest, files: files)
        let interval = AppLog.course.beginInterval("Course installation")
        defer { AppLog.course.endInterval(interval) }
        let course = try store.install(archive, reusing: snapshot?.course) {
            try CourseTransport.check(deadline)
        }
        snapshot = Snapshot(archive: archive, course: course)
        AppLog.course.notice("installed package=\(manifest.version) roots=\(course.book.content.count) tests=\(course.tests.content.count) words=\(course.dictionary.content.count)")
        return course
    }
}

/// A work flight spans transfer, verification, decoding and atomic install.
/// All waiters share bytes; cross-package semantic validation is per visible
/// snapshot because its dictionary and reserved IDs may differ.
private actor LibraryWorkResolver {
    private let transport: CourseTransport
    private let store: LibraryWorkStore
    private let formerCache: URL

    private struct ResolvedKey: Hashable {
        let descriptor: LibraryWorkDescriptor
        let manifest: Manifest
    }

    private struct Waiter {
        let descriptor: LibraryWorkDescriptor
        let course: Course
        let continuation: CheckedContinuation<LibraryWork, Error>
    }

    private struct Flight {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: Waiter]
    }

    private var flights: [String: Flight] = [:]
    // Bound fully resolved in-memory copies. Offline verified bodies remain on
    // disk independently of this tiny cache.
    private var resolved: [(key: ResolvedKey, work: LibraryWork)] = []
    private static let maxResolved = 2

    init(transport: CourseTransport, store: LibraryWorkStore, formerCache: URL) {
        self.transport = transport
        self.store = store
        self.formerCache = formerCache
    }

    private func remember(_ work: LibraryWork, for key: ResolvedKey) {
        resolved.removeAll { $0.key == key }
        resolved.append((key, work))
        if resolved.count > Self.maxResolved { resolved.removeFirst() }
    }

    private func cached(_ key: ResolvedKey) -> LibraryWork? {
        guard let index = resolved.firstIndex(where: { $0.key == key }) else { return nil }
        let hit = resolved.remove(at: index)
        resolved.append(hit)
        return hit.work
    }

    private func resolve(_ payload: LibraryWorkPayload, descriptor: LibraryWorkDescriptor, course: Course) throws -> LibraryWork {
        let key = ResolvedKey(descriptor: descriptor, manifest: course.manifest)
        if let work = cached(key) { return work }
        return try course.resolveLibraryWork(payload, descriptor: descriptor)
    }

    func load(_ descriptor: LibraryWorkDescriptor, course: Course) async throws -> LibraryWork {
        do {
            try Task.checkCancellation()
            try descriptor.validate()
            guard course.containsLibraryDescriptor(descriptor) else { throw CourseError.invalidContent }
            let key = ResolvedKey(descriptor: descriptor, manifest: course.manifest)
            if let work = cached(key) {
                try Task.checkCancellation()
                return work
            }
            // A flight is registered before any suspension and retained through
            // installation. A later caller cannot slip into a cache-miss gap.
            if flights[descriptor.sha256] == nil {
                if let file = try? store.readVerified(descriptor) {
                    return try openCached(file, descriptor: descriptor, course: course, key: key, adopting: false)
                }
                // The old Debug app kept exact immutable bodies in a separate
                // local folder. Main's visible catalogue is authoritative;
                // adopt only its exact digest and validated relationship graph.
                let previous = formerCache.appendingPathComponent(descriptor.sha256 + ".json")
                if let bytes = try? Data(contentsOf: previous),
                   let file = try? VerifiedFile(bytes, expectedSHA256: descriptor.sha256) {
                    return try openCached(file, descriptor: descriptor, course: course, key: key, adopting: true)
                }
            }
            let work = try await sharedWork(descriptor, course: course)
            try Task.checkCancellation()
            return work
        } catch {
            AppLog.library.log(Task.isCancelled || error is CancellationError ? .info : .error,
                               "work open \(Task.isCancelled || error is CancellationError ? "cancelled" : "rejected")", error: error)
            throw error
        }
    }

    private func openCached(_ file: VerifiedFile, descriptor: LibraryWorkDescriptor, course: Course,
                            key: ResolvedKey, adopting: Bool) throws -> LibraryWork {
        let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: file.data)
        let work = try resolve(payload, descriptor: descriptor, course: course)
        try Task.checkCancellation()
        if adopting {
            do {
                try store.install(file, descriptor: descriptor)
                AppLog.library.notice("former local work cache adopted bytes=\(file.data.count)")
            } catch {
                // Leave the verified original in its former folder. Disk
                // storage failure must not block an otherwise usable offline work.
                AppLog.library.warning("local work adoption postponed", error: error)
            }
        }
        try Task.checkCancellation()
        remember(work, for: key)
        AppLog.library.info("work cache hit bytes=\(file.data.count)")
        return work
    }

    private func sharedWork(_ descriptor: LibraryWorkDescriptor, course: Course) async throws -> LibraryWork {
        let key = descriptor.sha256
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<LibraryWork, Error>) in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                let waiter = Waiter(descriptor: descriptor, course: course, continuation: continuation)
                if var flight = flights[key] {
                    flight.waiters[waiterID] = waiter
                    flights[key] = flight
                } else {
                    let flightID = UUID()
                    let task = Task { [self] in
                        do {
                            let deadline = transport.deadline()
                            let file = try await download(descriptor, deadline: deadline)
                            try CourseTransport.check(deadline)
                            try finish(key, id: flightID, file: file, deadline: deadline)
                        } catch { fail(key, id: flightID, error: error) }
                    }
                    flights[key] = Flight(id: flightID, task: task, waiters: [waiterID: waiter])
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(key, waiter: waiterID) }
        }
    }

    private func download(_ descriptor: LibraryWorkDescriptor, deadline: ContinuousClock.Instant) async throws -> VerifiedFile {
        for fresh in [false, true] {
            do {
                let bytes = try await transport.fetch(descriptor.path, fresh: fresh, deadline: deadline)
                let file = try VerifiedFile(bytes, expectedSHA256: descriptor.sha256)
                try CourseTransport.check(deadline)
                return file
            } catch {
                try Task.checkCancellation()
                let invalidHash: Bool
                if let error = error as? CourseError, case .invalidDownload = error { invalidHash = true }
                else { invalidHash = false }
                guard !fresh, invalidHash || CourseTransport.publishedBodyMissing(error) else { throw error }
            }
        }
        throw CourseError.invalidDownload
    }

    private func finish(_ key: String, id: UUID, file: VerifiedFile, deadline: ContinuousClock.Instant) throws {
        guard let flight = flights[key], flight.id == id else { return }
        try CourseTransport.check(deadline)
        let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: file.data)
        var successes: [(Waiter, ResolvedKey, LibraryWork)] = []
        var failures: [(Waiter, Error)] = []
        var validated: [ResolvedKey: LibraryWork] = [:]
        for waiter in flight.waiters.values {
            let lookup = ResolvedKey(descriptor: waiter.descriptor, manifest: waiter.course.manifest)
            do {
                let work: LibraryWork
                if let prior = validated[lookup] { work = prior }
                else { work = try resolve(payload, descriptor: waiter.descriptor, course: waiter.course) }
                validated[lookup] = work
                successes.append((waiter, lookup, work))
            } catch { failures.append((waiter, error)) }
        }
        try CourseTransport.check(deadline)
        if let first = successes.first {
            // Install only after at least one exact visible snapshot validated.
            try store.install(file, descriptor: first.0.descriptor)
            AppLog.library.notice("work cache installed bytes=\(file.data.count)")
            for (_, lookup, work) in successes { remember(work, for: lookup) }
        }
        flights.removeValue(forKey: key)
        for (waiter, _, work) in successes { waiter.continuation.resume(returning: work) }
        for (waiter, error) in failures { waiter.continuation.resume(throwing: error) }
    }

    private func fail(_ key: String, id: UUID, error: Error) {
        guard let flight = flights[key], flight.id == id else { return }
        flights.removeValue(forKey: key)
        for waiter in flight.waiters.values { waiter.continuation.resume(throwing: error) }
    }

    private func cancelWaiter(_ key: String, waiter id: UUID) {
        guard var flight = flights[key], let waiter = flight.waiters.removeValue(forKey: id) else { return }
        if flight.waiters.isEmpty {
            flight.task.cancel()
            flights.removeValue(forKey: key)
        } else { flights[key] = flight }
        waiter.continuation.resume(throwing: CancellationError())
    }
}
