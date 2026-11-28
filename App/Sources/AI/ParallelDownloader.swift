import Foundation
import CryptoKit

/// Multi-connection, resumable HTTP downloader for multi-gigabyte model files.
/// Splits the file into byte-range chunks fetched over several concurrent lanes, keeps finished
/// chunks on disk so interrupted downloads resume, then merges and verifies size + SHA-256.
final class ParallelDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    struct Progress: Sendable {
        var received: Int64
        var total: Int64
        var bytesPerSecond: Double
        var activeLanes: Int
        var phase: String
        var fraction: Double { total > 0 ? min(1, Double(received) / Double(total)) : 0 }
        var eta: TimeInterval? { bytesPerSecond > 1 && total > received ? Double(total - received) / bytesPerSecond : nil }
    }

    enum DownloadError: LocalizedError {
        case badStatus(Int)
        case sizeMismatch(expected: Int64, actual: Int64)
        case checksumMismatch
        case notEnoughSpace(needed: Int64, available: Int64)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return code == 401 || code == 403 ? "The model host refused the download (HTTP \(code)). Try again in a minute." : "The download server returned an error (HTTP \(code))."
            case .sizeMismatch(let e, let a): return "The downloaded file is \(ByteCountFormatter.string(fromByteCount: a, countStyle: .file)) but should be \(ByteCountFormatter.string(fromByteCount: e, countStyle: .file)). Please retry."
            case .checksumMismatch: return "The downloaded file failed its integrity check and was discarded. Please retry."
            case .notEnoughSpace(let n, let a): return "Not enough free space: need \(ByteCountFormatter.string(fromByteCount: n, countStyle: .file)), have \(ByteCountFormatter.string(fromByteCount: a, countStyle: .file))."
            case .cancelled: return "Download paused."
            }
        }
    }

    let source: URL
    let destination: URL
    let expectedBytes: Int64?
    let expectedSHA256: String?
    let lanes: Int
    let chunkSize: Int64

    private var session: URLSession!
    private let lock = NSLock()
    private var continuations: [Int: CheckedContinuation<URL, Error>] = [:]
    private var inflight: [Int: Int64] = [:]
    private var completedBytes: Int64 = 0
    private var cancelled = false
    private var lastSample: (time: Date, bytes: Int64) = (Date(), 0)
    private var speed: Double = 0
    private var progressHandler: ((Progress) -> Void)?
    private var totalBytes: Int64 = 0
    private var lastReport = Date.distantPast

    var partsDirectory: URL { destination.deletingLastPathComponent().appendingPathComponent(".\(destination.lastPathComponent).parts", isDirectory: true) }

    init(source: URL, destination: URL, expectedBytes: Int64?, expectedSHA256: String?, lanes: Int = 6, chunkSize: Int64 = 16 * 1024 * 1024) {
        self.source = source
        self.destination = destination
        self.expectedBytes = expectedBytes
        self.expectedSHA256 = expectedSHA256?.lowercased()
        self.lanes = max(1, lanes)
        self.chunkSize = chunkSize
        super.init()
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = self.lanes + 1
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 60 * 60 * 6
        config.waitsForConnectivity = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        session.getAllTasks { $0.forEach { $0.cancel() } }
    }

    /// Bytes already present from a previous, interrupted attempt.
    static func resumableBytes(for destination: URL) -> Int64 {
        let dir = destination.deletingLastPathComponent().appendingPathComponent(".\(destination.lastPathComponent).parts", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.filter { $0.lastPathComponent.hasPrefix("part-") }.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func run(progress: @escaping (Progress) -> Void) async throws {
        progressHandler = progress
        defer { session.finishTasksAndInvalidate() }
        try FileManager.default.createDirectory(at: partsDirectory, withIntermediateDirectories: true)
        report(phase: "Connecting", force: true)

        let (finalURL, total, ranges) = try await resolve()
        totalBytes = total > 0 ? total : (expectedBytes ?? 0)
        if let expectedBytes, total > 0, total != expectedBytes { throw DownloadError.sizeMismatch(expected: expectedBytes, actual: total) }
        try checkSpace(needed: totalBytes)

        if ranges && totalBytes > chunkSize {
            try await downloadChunks(url: finalURL)
        } else {
            try await downloadSingle(url: finalURL)
        }
        try Task.checkCancellation()
        report(phase: "Verifying", force: true)
        try merge()
    }

    // MARK: Resolve

    private func resolve() async throws -> (URL, Int64, Bool) {
        var request = URLRequest(url: source)
        request.httpMethod = "HEAD"
        request.setValue("NEXUS-iOS", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { return (source, expectedBytes ?? 0, false) }
        guard (200..<400).contains(http.statusCode) else { throw DownloadError.badStatus(http.statusCode) }
        let length = Int64(http.value(forHTTPHeaderField: "Content-Length") ?? "") ?? -1
        let linked = Int64(http.value(forHTTPHeaderField: "X-Linked-Size") ?? "") ?? -1
        let ranges = (http.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased().contains("bytes")
        return (http.url ?? source, max(length, linked, 0), ranges)
    }

    private func checkSpace(needed: Int64) throws {
        guard needed > 0 else { return }
        let dir = destination.deletingLastPathComponent()
        if let values = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let available = values.volumeAvailableCapacityForImportantUsage {
            let already = ParallelDownloader.resumableBytes(for: destination)
            // Parts are deleted as they are merged, so only the remaining bytes plus headroom are needed.
            let required = max(0, needed - already) + chunkSize + 200 * 1024 * 1024
            if available < required { throw DownloadError.notEnoughSpace(needed: required, available: available) }
        }
    }

    // MARK: Chunked download

    private func partURL(_ index: Int) -> URL { partsDirectory.appendingPathComponent(String(format: "part-%05d", index)) }

    private func downloadChunks(url: URL) async throws {
        let count = Int((totalBytes + chunkSize - 1) / chunkSize)
        var pending: [Int] = []
        var done: Int64 = 0
        for i in 0..<count {
            let expected = min(chunkSize, totalBytes - Int64(i) * chunkSize)
            let size = Int64((try? partURL(i).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1)
            if size == expected { done += expected } else { try? FileManager.default.removeItem(at: partURL(i)); pending.append(i) }
        }
        lock.withLock { completedBytes = done; lastSample = (Date(), done) }
        report(phase: "Downloading", force: true)

        var currentURL = url
        var lastResolve = Date()
        try await withThrowingTaskGroup(of: Void.self) { group in
            var iterator = pending.makeIterator()
            var running = 0
            func addNext() -> Bool {
                guard let index = iterator.next() else { return false }
                let start = Int64(index) * chunkSize
                let end = min(totalBytes, start + chunkSize) - 1
                let target = partURL(index)
                let urlForChunk = currentURL
                group.addTask { [self] in
                    try await self.fetchChunk(index: index, range: start...end, url: urlForChunk, target: target)
                }
                running += 1
                return true
            }
            for _ in 0..<lanes { if !addNext() { break } }
            while running > 0 {
                do {
                    try await group.next()
                } catch {
                    group.cancelAll()
                    throw error
                }
                running -= 1
                if isCancelled { group.cancelAll(); throw DownloadError.cancelled }
                if running < lanes { _ = addNext() }
                // CDN links are signed and expire; refresh periodically for long downloads.
                if Date().timeIntervalSince(lastResolve) > 2400, let fresh = try? await resolve() {
                    currentURL = fresh.0
                    lastResolve = Date()
                }
            }
        }
    }

    private var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    private func fetchChunk(index: Int, range: ClosedRange<Int64>, url: URL, target: URL) async throws {
        var attempt = 0
        var chunkURL = url
        while true {
            if isCancelled { throw DownloadError.cancelled }
            do {
                var request = URLRequest(url: chunkURL)
                request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
                request.setValue("NEXUS-iOS", forHTTPHeaderField: "User-Agent")
                let task = session.downloadTask(with: request)
                let tmp: URL = try await withCheckedThrowingContinuation { cont in
                    lock.lock(); continuations[task.taskIdentifier] = cont; lock.unlock()
                    task.resume()
                }
                let size = Int64((try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                guard size == range.count64 else { throw DownloadError.sizeMismatch(expected: range.count64, actual: size) }
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: tmp, to: target)
                lock.withLock { completedBytes += size }
                report(phase: "Downloading")
                return
            } catch DownloadError.badStatus(let code) where (code == 403 || code == 410) && attempt < 3 {
                attempt += 1
                if let fresh = try? await resolve() { chunkURL = fresh.0 }
            } catch {
                if isCancelled { throw DownloadError.cancelled }
                attempt += 1
                if attempt > 4 { throw error }
                try await Task.sleep(nanoseconds: UInt64(pow(2.0, Double(attempt))) * 500_000_000)
            }
        }
    }

    private func downloadSingle(url: URL) async throws {
        report(phase: "Downloading", force: true)
        var request = URLRequest(url: url)
        request.setValue("NEXUS-iOS", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        let tmp: URL = try await withCheckedThrowingContinuation { cont in
            lock.lock(); continuations[task.taskIdentifier] = cont; lock.unlock()
            task.resume()
        }
        try? FileManager.default.removeItem(at: partURL(0))
        try FileManager.default.moveItem(at: tmp, to: partURL(0))
        let size = Int64((try? partURL(0).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        if totalBytes <= 0 { totalBytes = size }
        lock.withLock { completedBytes = size }
    }

    // MARK: Merge + verify

    private func merge() throws {
        let fm = FileManager.default
        let parts = try fm.contentsOfDirectory(at: partsDirectory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("part-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let temp = destination.appendingPathExtension("merging")
        try? fm.removeItem(at: temp)
        fm.createFile(atPath: temp.path, contents: nil)
        let out = try FileHandle(forWritingTo: temp)
        var hasher = SHA256()
        var written: Int64 = 0
        do {
            for part in parts {
                let input = try FileHandle(forReadingFrom: part)
                while true {
                    let data = try input.read(upToCount: 8 * 1024 * 1024) ?? Data()
                    if data.isEmpty { break }
                    hasher.update(data: data)
                    try out.write(contentsOf: data)
                    written += Int64(data.count)
                    if Date().timeIntervalSince(lastReport) > 0.25 {
                        lastReport = Date()
                        progressHandler?(Progress(received: written, total: max(totalBytes, written), bytesPerSecond: 0, activeLanes: 0, phase: "Verifying"))
                    }
                }
                try input.close()
                // Free space as we go so a multi-GB model never needs twice its size on disk.
                try? fm.removeItem(at: part)
            }
            try out.close()
        } catch {
            try? out.close()
            try? fm.removeItem(at: temp)
            throw error
        }
        if let expectedBytes, written != expectedBytes {
            try? fm.removeItem(at: temp)
            try? fm.removeItem(at: partsDirectory)
            throw DownloadError.sizeMismatch(expected: expectedBytes, actual: written)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        if let expectedSHA256, !expectedSHA256.isEmpty, digest != expectedSHA256 {
            try? fm.removeItem(at: temp)
            try? fm.removeItem(at: partsDirectory)
            throw DownloadError.checksumMismatch
        }
        try? fm.removeItem(at: destination)
        try fm.moveItem(at: temp, to: destination)
        try? fm.removeItem(at: partsDirectory)
        progressHandler?(Progress(received: written, total: written, bytesPerSecond: 0, activeLanes: 0, phase: "Installed"))
    }

    // MARK: Progress

    private func report(phase: String, force: Bool = false) {
        lock.lock()
        let now = Date()
        let received = completedBytes + inflight.values.reduce(0, +)
        let dt = now.timeIntervalSince(lastSample.time)
        if dt >= 1 {
            let instant = Double(received - lastSample.bytes) / dt
            speed = speed == 0 ? instant : speed * 0.6 + instant * 0.4
            lastSample = (now, received)
        }
        let shouldReport = force || now.timeIntervalSince(lastReport) > 0.2
        if shouldReport { lastReport = now }
        let snapshot = Progress(received: received, total: totalBytes, bytesPerSecond: max(0, speed), activeLanes: inflight.count, phase: phase)
        lock.unlock()
        if shouldReport { progressHandler?(snapshot) }
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        lock.lock(); inflight[downloadTask.taskIdentifier] = totalBytesWritten; lock.unlock()
        report(phase: "Downloading")
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        lock.lock()
        let cont = continuations.removeValue(forKey: downloadTask.taskIdentifier)
        inflight.removeValue(forKey: downloadTask.taskIdentifier)
        lock.unlock()
        guard let cont else { return }
        guard (200..<300).contains(status) else { cont.resume(throwing: DownloadError.badStatus(status)); return }
        // The system deletes `location` after this callback returns — move it first.
        let keep = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: keep)
            cont.resume(returning: keep)
        } catch {
            cont.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        lock.lock()
        let cont = continuations.removeValue(forKey: task.taskIdentifier)
        inflight.removeValue(forKey: task.taskIdentifier)
        let wasCancelled = cancelled
        lock.unlock()
        cont?.resume(throwing: wasCancelled ? DownloadError.cancelled : error)
    }
}

private extension ClosedRange where Bound == Int64 {
    var count64: Int64 { upperBound - lowerBound + 1 }
}
