import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum ReadingDataSource: String, Hashable {
    case prod = "Prod"
    #if DEBUG
    case dev = "Dev"
    #endif

    var endpoint: URL {
        switch self {
        case .prod:
            return URL(string: "https://raw.githubusercontent.com/halsab/Database/main/TatarBook/")!
        #if DEBUG
        case .dev:
            return URL(string: "https://raw.githubusercontent.com/halsab/Database/dev/TatarBook/")!
        #endif
        }
    }
}

struct CourseHTTPError: Error {
    let status: Int
}

// Disk reads, validation and package installation are isolated from the UI.
actor CourseLoader {
    let source: ReadingDataSource
    nonisolated let store: CourseStore
    private let session: URLSession
    private let libraryStore: LibraryWorkStore
    private let fetchOverride: (@Sendable (String) async throws -> Data)?
    private typealias Fetch = (String, Bool, ContinuousClock.Instant) async throws -> Data
    private static let maxAttempts = 3
    private static let maxUpdateDuration: Duration = .seconds(45)

    private struct Snapshot {
        let archive: CourseArchive
        let course: Course
    }

    private var snapshot: Snapshot?

    private struct WorkFlight {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<Data, Error>]
    }
    private var workFlights: [String: WorkFlight] = [:]

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory,
         fetch: (@Sendable (String) async throws -> Data)? = nil) {
        self.source = source
        store = CourseStore(source: source, directory: directory)
        libraryStore = LibraryWorkStore(source: source, directory: directory)
        fetchOverride = fetch
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config)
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
        do {
            let archive = try store.read()
            let course = try archive.validated()
            snapshot = Snapshot(archive: archive, course: course)
            AppLog.cache.info("source=\(source.rawValue) disk hit package=\(archive.manifest.version)")
        } catch {
            AppLog.cache.log((error as? CocoaError)?.code == .fileReadNoSuchFile ? .debug : .warning,
                             "source=\(source.rawValue) no usable disk package", error: error)
        }
    }

    private func download(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant) async throws -> Data {
        var url = path.split(separator: "/").reduce(source.endpoint) { $0.appendingPathComponent(String($1)) }
        if fresh, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            // CDN branch caches can briefly disagree. Only recovery requests
            // bypass them; the manifest's exact SHA-256 remains authoritative.
            components.queryItems = [URLQueryItem(name: "retry", value: UUID().uuidString)]
            if let freshURL = components.url { url = freshURL }
        }
        let remaining = (deadline - ContinuousClock.now).components
        let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
        guard seconds > 0 else { throw URLError(.timedOut) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: min(10, seconds))
        if fresh { request.setValue("no-cache", forHTTPHeaderField: "Cache-Control") }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        AppLog.network.debug("source=\(source.rawValue) file=\(AppLog.fileName(path)) HTTP=\(status) bytes=\(data.count) fresh=\(fresh)")
        guard status == 200 else { throw CourseHTTPError(status: status) }
        return data
    }

    private static func transient(_ error: Error) -> Bool {
        // Avoid hammering a rate-limited endpoint (429). Permanent status
        // codes need an explicit later retry, not an automatic loop.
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

    private func fetchFile(_ path: String, fresh: Bool, deadline: ContinuousClock.Instant,
                           fetch: Fetch) async throws -> Data {
        for attempt in 1...Self.maxAttempts {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            let started = AppLog.startTime()
            AppLog.network.debug("source=\(source.rawValue) file=\(AppLog.fileName(path)) attempt=\(attempt)/\(Self.maxAttempts) fresh=\(fresh || attempt > 1)")
            do {
                let data = try await fetch(path, fresh || attempt > 1, deadline)
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
                AppLog.network.info("file=\(AppLog.fileName(path)) attempt=\(attempt) received=\(data.count) elapsed=\(AppLog.elapsed(since: started))")
                return data
            } catch {
                try Task.checkCancellation()
                let delay: Duration = attempt == 1 ? .milliseconds(300) : .milliseconds(900)
                let retry = attempt < Self.maxAttempts && Self.transient(error) && ContinuousClock.now + delay < deadline
                AppLog.network.log(retry ? .warning : .error, "file=\(AppLog.fileName(path)) attempt=\(attempt) elapsed=\(AppLog.elapsed(since: started)) retry=\(retry)", error: error)
                guard retry else { throw error }
                try await Task.sleep(for: delay)
            }
        }
        AppLog.network.fault("retry loop ended without a result")
        throw URLError(.timedOut)
    }

    /// The caller passes the exact visible course snapshot, which may be older
    /// than a background-installed catalogue. Never fetch a different work body.
    func loadLibraryWork(_ descriptor: LibraryWorkDescriptor, course: Course) async throws -> LibraryWork {
        AppLog.library.info("source=\(source.rawValue) open requested")
        do {
            try Task.checkCancellation()
            try descriptor.validate()
            guard course.containsLibraryDescriptor(descriptor) else { throw CourseError.invalidContent }
            func resolve(_ data: Data) throws -> LibraryWork {
                guard CourseArchive.checksum(data) == descriptor.sha256 else { throw CourseError.invalidDownload }
                let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: data)
                let work = try course.resolveLibraryWork(payload, descriptor: descriptor)
                AppLog.library.info("version=\(descriptor.version) validated bytes=\(data.count) sections=\(work.sections.count) links=\(work.links.count)")
                return work
            }
            if let bytes = try? libraryStore.read(descriptor), CourseArchive.checksum(bytes) == descriptor.sha256 {
                AppLog.library.info("work cache hit bytes=\(bytes.count)")
                try Task.checkCancellation()
                return try resolve(bytes)
            }
            AppLog.library.debug("work cache miss or checksum mismatch; fetching")
            let bytes = try await sharedLibraryBytes(descriptor)
            try Task.checkCancellation()
            let work = try resolve(bytes)
            try Task.checkCancellation()
            try libraryStore.install(bytes, descriptor: descriptor)
            AppLog.library.notice("work cache installed bytes=\(bytes.count)")
            return work
        } catch {
            AppLog.library.log(Task.isCancelled || error is CancellationError ? .info : .error,
                               "work open \(Task.isCancelled || error is CancellationError ? "cancelled" : "rejected")", error: error)
            throw error
        }
    }

    private func sharedLibraryBytes(_ descriptor: LibraryWorkDescriptor) async throws -> Data {
        let key = descriptor.sha256
        let waiter = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                if var flight = workFlights[key] {
                    flight.waiters[waiter] = continuation
                    workFlights[key] = flight
                } else {
                    let flightID = UUID()
                    let task = Task { [self] in
                        do {
                            let data = try await downloadLibraryBytes(descriptor)
                            finishWorkFlight(key, id: flightID, result: .success(data))
                        } catch { finishWorkFlight(key, id: flightID, result: .failure(error)) }
                    }
                    workFlights[key] = WorkFlight(id: flightID, task: task, waiters: [waiter: continuation])
                }
            }
        } onCancel: {
            Task { await self.cancelWorkWaiter(key, waiter: waiter) }
        }
    }

    private func finishWorkFlight(_ key: String, id: UUID, result: Result<Data, Error>) {
        guard let flight = workFlights[key], flight.id == id else { return }
        workFlights.removeValue(forKey: key)
        for continuation in flight.waiters.values { continuation.resume(with: result) }
    }

    private func cancelWorkWaiter(_ key: String, waiter: UUID) {
        guard var flight = workFlights[key], let continuation = flight.waiters.removeValue(forKey: waiter) else { return }
        if flight.waiters.isEmpty {
            flight.task.cancel()
            workFlights.removeValue(forKey: key)
        } else { workFlights[key] = flight }
        continuation.resume(throwing: CancellationError())
    }

    private func downloadLibraryBytes(_ descriptor: LibraryWorkDescriptor) async throws -> Data {
        let deadline = ContinuousClock.now + Self.maxUpdateDuration
        let fetch: Fetch
        if let fetchOverride { fetch = { path, _, _ in try await fetchOverride(path) } }
        else { fetch = download }
        let bytes = try await fetchFile(descriptor.path, fresh: false, deadline: deadline, fetch: fetch)
        if CourseArchive.checksum(bytes) == descriptor.sha256 { return bytes }
        let retry = try await fetchFile(descriptor.path, fresh: true, deadline: deadline, fetch: fetch)
        guard CourseArchive.checksum(retry) == descriptor.sha256 else { throw CourseError.invalidDownload }
        return retry
    }

    func update() async throws -> Course {
        if let fetchOverride { return try await update(fetch: fetchOverride) }
        return try await update(fetching: download)
    }

    func update(fetch: (String) async throws -> Data) async throws -> Course {
        try await update(fetching: { path, _, _ in try await fetch(path) })
    }

    private func update(fetching fetch: Fetch) async throws -> Course {
        try Task.checkCancellation()
        let deadline = ContinuousClock.now + Self.maxUpdateDuration
        let start = AppLog.startTime()
        AppLog.course.info("source=\(source.rawValue) update begin deadline=\(Self.maxUpdateDuration)")
        defer { AppLog.course.info("source=\(source.rawValue) update ended elapsed=\(AppLog.elapsed(since: start))") }
        readCacheIfNeeded()
        let manifest = try await fetchManifest(fetch, fresh: false, deadline: deadline)
        // Keep only verified bytes across one publication-coherence recovery.
        // Successfully fetched unchanged files are never downloaded twice.
        var staged: [String: Data] = [:]
        do {
            return try await install(manifest, fetch: fetch, fresh: false, deadline: deadline, staged: &staged)
        } catch CourseError.invalidDownload {
            AppLog.course.warning("checksum mismatch, refetch manifest and retry once without CDN cache")
            let latest = try await fetchManifest(fetch, fresh: true, deadline: deadline)
            return try await install(latest, fetch: fetch, fresh: true, deadline: deadline, staged: &staged)
        }
    }

    private func fetchManifest(_ fetch: Fetch, fresh: Bool, deadline: ContinuousClock.Instant) async throws -> Manifest {
        let metadata = try await fetchFile("manifest.json", fresh: fresh, deadline: deadline, fetch: fetch)
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: metadata)
            try manifest.validate()
            try Task.checkCancellation()
            AppLog.course.info("manifest validated package=\(manifest.version) files=\(manifest.files.count) versions=\(manifest.files.map { "\($0.path):\($0.version)" }.joined(separator: ","))")
            return manifest
        } catch {
            AppLog.course.error("manifest rejected", error: error)
            throw error
        }
    }

    private func install(_ manifest: Manifest, fetch: Fetch, fresh: Bool, deadline: ContinuousClock.Instant,
                         staged: inout [String: Data]) async throws -> Course {
        let cached = snapshot
        if let old = cached {
            if old.archive.manifest == manifest {
                AppLog.course.info("package=\(manifest.version) unchanged; all files reused")
                return old.course
            }
            guard let nextVersion = CourseVersion(manifest.version),
                  let oldVersion = CourseVersion(old.archive.manifest.version),
                  nextVersion > oldVersion,
                  old.archive.manifest.file(.library) == nil || manifest.file(.library) != nil
            else { throw CourseError.staleVersion }
            for entry in manifest.files {
                if let prior = old.archive.manifest.file(entry.name), prior != entry {
                    guard let next = CourseVersion(entry.version), let previous = CourseVersion(prior.version),
                          next > previous else { throw CourseError.staleVersion }
                }
            }
        }

        var files: [String: Data] = [:]
        for entry in manifest.files {
            try Task.checkCancellation()
            if let bytes = cached?.archive.files[entry.path],
               cached?.archive.manifest.file(entry.name)?.sha256 == entry.sha256 {
                files[entry.path] = bytes
                AppLog.cache.debug("file=\(entry.path) version=\(entry.version) reuse installed bytes=\(bytes.count)")
            } else if let bytes = staged[entry.sha256] {
                files[entry.path] = bytes
                AppLog.cache.debug("file=\(entry.path) version=\(entry.version) reuse verified download bytes=\(bytes.count)")
            } else {
                let data = try await fetchFile(entry.path, fresh: fresh, deadline: deadline, fetch: fetch)
                let hash = CourseArchive.checksum(data)
                guard hash == entry.sha256 else {
                    AppLog.course.warning("file=\(entry.path) version=\(entry.version) SHA256 mismatch expected=\(entry.sha256) got=\(hash)")
                    throw CourseError.invalidDownload
                }
                staged[entry.sha256] = data
                files[entry.path] = data
                AppLog.course.info("file=\(entry.path) version=\(entry.version) SHA256 OK bytes=\(data.count)")
            }
        }
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
        // The atomic store install and snapshot publication execute on the actor.
        // Another update that finished downloading first must not be overwritten.
        guard snapshot?.archive.manifest == cached?.archive.manifest
        else { throw CourseError.staleVersion }
        let archive = CourseArchive(manifest: manifest, files: files)
        let course = try store.install(archive)
        snapshot = Snapshot(archive: archive, course: course)
        AppLog.course.notice("installed package=\(manifest.version) roots=\(course.book.content.count) tests=\(course.tests.content.count) words=\(course.dictionary.content.count)")
        return course
    }
}
