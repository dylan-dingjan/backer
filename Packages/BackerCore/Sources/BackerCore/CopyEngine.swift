import CryptoKit
import Darwin
import Foundation

public struct CopyProgress: Sendable {
    public enum Phase: String, Sendable { case copying, verifying }

    public var phase: Phase
    public var filesDone: Int
    public var filesTotal: Int
    public var fraction: Double
    public var currentFile: String
    public var bytesPerSecond: Double
    public var secondsRemaining: Double?

    public init(phase: Phase, filesDone: Int, filesTotal: Int, fraction: Double, currentFile: String,
                bytesPerSecond: Double, secondsRemaining: Double?) {
        self.phase = phase
        self.filesDone = filesDone
        self.filesTotal = filesTotal
        self.fraction = fraction
        self.currentFile = currentFile
        self.bytesPerSecond = bytesPerSecond
        self.secondsRemaining = secondsRemaining
    }
}

/// Copies a job's files, hashing on the way, then reads every copy back to verify it.
///
/// `run()` is synchronous and meant to be called from a background thread. It saves the
/// job after every file, so a crash, an unplugged card or a pulled SSD loses at most one
/// file's worth of work.
public final class CopyEngine: @unchecked Sendable {
    public let sourceRoot: URL
    public let destinationRoot: URL
    public private(set) var job: CopyJob
    private let store: JobStore?
    private let lock = NSLock()
    private var cancelled = false

    static let chunkSize = 8 << 20
    static let partialSuffix = ".backer-partial"

    struct Cancelled: Error {}
    struct VolumeGone: Error {}

    private let sourceVolumeID: NSObject?
    private let destinationVolumeID: NSObject?

    public init(job: CopyJob, sourceRoot: URL, destinationRoot: URL, store: JobStore?) {
        self.job = job
        self.sourceRoot = sourceRoot
        self.destinationRoot = destinationRoot
        self.store = store
        sourceVolumeID = Self.volumeID(of: sourceRoot)
        destinationVolumeID = Self.volumeID(of: destinationRoot)
    }

    static func volumeID(of url: URL) -> NSObject? {
        // Fresh URL so no cached resource values are used.
        let fresh = URL(fileURLWithPath: url.path)
        return (try? fresh.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
    }

    public func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    // MARK: - Run

    @discardableResult
    public func run(onProgress: @escaping @Sendable (CopyProgress) -> Void) -> CopyJob {
        job.state = .running
        removeLeftoverPartials()
        // Retry anything that failed last time.
        for i in job.entries.indices where job.entries[i].status == .failed || job.entries[i].status == .sourceMissing {
            job.entries[i].status = job.entries[i].sourceHash == nil ? .pending : .copied
            job.entries[i].message = nil
            job.entries[i].problem = nil
        }
        store?.save(job)

        let meter = SpeedMeter(totalUnits: Double(job.totalBytes) * 2, doneUnits: job.fractionDone * Double(job.totalBytes) * 2)
        var lastSave = Date()
        var lastReport = Date.distantPast

        func report(_ phase: CopyProgress.Phase, _ file: String, force: Bool = false) {
            guard force || Date().timeIntervalSince(lastReport) > 0.1 else { return }
            lastReport = Date()
            let done = job.entries.filter { phase == .copying ? $0.status != .pending : ($0.status != .pending && $0.status != .copied) }.count
            onProgress(CopyProgress(phase: phase, filesDone: done, filesTotal: job.totalFiles,
                                    fraction: meter.fraction, currentFile: file,
                                    bytesPerSecond: meter.speed, secondsRemaining: meter.remaining))
        }
        func checkpoint(force: Bool = false) {
            if force || Date().timeIntervalSince(lastSave) > 0.5 {
                store?.save(job)
                lastSave = Date()
            }
        }

        do {
            // Phase 1: copy.
            for i in job.entries.indices where job.entries[i].status == .pending {
                try ensureVolumesPresent()
                if isCancelled { throw Cancelled() }
                let name = (job.entries[i].source as NSString).lastPathComponent
                report(.copying, name, force: true)
                do {
                    try copyEntry(at: i) { bytes in
                        meter.add(Double(bytes))
                        report(.copying, name)
                        return self.isCancelled
                    }
                } catch is Cancelled {
                    throw Cancelled()
                } catch {
                    try ensureVolumesPresentAfterError()
                    job.entries[i].status = .failed
                    job.entries[i].message = describe(error)
                    job.entries[i].problem = .ioError(describe(error))
                    meter.add(Double(job.entries[i].size) * 2)
                }
                checkpoint()
            }
            checkpoint(force: true)

            // Phase 2: read every copy back from the drive and compare.
            for i in job.entries.indices where job.entries[i].status == .copied {
                try ensureVolumesPresent()
                if isCancelled { throw Cancelled() }
                let entry = job.entries[i]
                let name = (entry.destination as NSString).lastPathComponent
                report(.verifying, name, force: true)
                let dst = destinationRoot.appendingPathComponent(entry.destination)
                do {
                    let hash = try Self.hash(file: dst) { bytes in
                        meter.add(Double(bytes))
                        report(.verifying, name)
                        return self.isCancelled
                    }
                    job.entries[i].destinationHash = hash
                    let size = (try? FileManager.default.attributesOfItem(atPath: dst.path)[.size] as? Int64) ?? -1
                    if hash == entry.sourceHash && size == entry.size {
                        job.entries[i].status = .verified
                    } else {
                        job.entries[i].status = .mismatch
                        job.entries[i].problem = size != entry.size
                            ? .sizeMismatch(actual: size, expected: entry.size)
                            : .checksumMismatch
                    }
                } catch is Cancelled {
                    throw Cancelled()
                } catch {
                    try ensureVolumesPresentAfterError()
                    job.entries[i].status = .failed
                    job.entries[i].message = describe(error)
                    job.entries[i].problem = .readBackFailed(describe(error))
                }
                checkpoint()
            }

            job.state = job.allVerified ? .verified : .finishedWithIssues
        } catch is Cancelled {
            job.state = .paused
        } catch {
            job.state = .interrupted
        }

        store?.save(job)
        report(.verifying, "", force: true)
        return job
    }

    // MARK: - Copy one file

    private func copyEntry(at i: Int, progress: (Int) -> Bool) throws {
        var entry = job.entries[i]
        let src = sourceRoot.appendingPathComponent(entry.source)
        guard FileManager.default.fileExists(atPath: src.path) else {
            job.entries[i].status = .sourceMissing
            job.entries[i].problem = .sourceMissing
            return
        }

        var dst = destinationRoot.appendingPathComponent(entry.destination)
        try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)

        // Something already lives there: either our own earlier copy, or a different file.
        if FileManager.default.fileExists(atPath: dst.path) {
            let srcHash = try Self.hash(file: src) { _ in self.isCancelled }
            let existing = try? Self.hash(file: dst) { _ in self.isCancelled }
            if existing == srcHash {
                entry.sourceHash = srcHash
                entry.destinationHash = srcHash
                entry.status = .verified
                entry.wasAlreadyPresent = true
                job.entries[i] = entry
                _ = progress(Int(entry.size * 2))
                return
            }
            entry.destination = Self.freeName(for: entry.destination, in: destinationRoot)
            dst = destinationRoot.appendingPathComponent(entry.destination)
        }

        let partial = dst.deletingLastPathComponent()
            .appendingPathComponent("." + dst.lastPathComponent + Self.partialSuffix)
        try? FileManager.default.removeItem(at: partial)
        defer { try? FileManager.default.removeItem(at: partial) }

        let hash = try Self.copy(from: src, to: partial, progress: progress)
        Self.copyMetadata(from: src, to: partial)
        try FileManager.default.moveItem(at: partial, to: dst)

        entry.sourceHash = hash
        entry.status = .copied
        job.entries[i] = entry
    }

    /// Half-written files from an interrupted run (e.g. the SSD was pulled mid-file).
    private func removeLeftoverPartials() {
        let folder = destinationRoot.appendingPathComponent(job.destinationFolder)
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in walker where url.lastPathComponent.hasSuffix(Self.partialSuffix) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Throws if the card or drive is gone. A pulled volume can leave its mount point behind
    /// for a moment, so we compare volume identity, not just the path.
    private func ensureVolumesPresent() throws {
        func present(_ url: URL, _ id: NSObject?) -> Bool {
            guard FileManager.default.fileExists(atPath: url.path) else { return false }
            guard let id else { return true }
            return Self.volumeID(of: url)?.isEqual(id) ?? false
        }
        guard present(sourceRoot, sourceVolumeID), present(destinationRoot, destinationVolumeID) else {
            throw VolumeGone()
        }
    }

    /// After an I/O error: give an unmount in progress a moment, then decide whether the
    /// media disappeared (interrupt the job) or just this file failed.
    private func ensureVolumesPresentAfterError() throws {
        for _ in 0..<4 {
            try ensureVolumesPresent()
            Thread.sleep(forTimeInterval: 0.25)
        }
        try ensureVolumesPresent()
    }

    private func describe(_ error: Error) -> String {
        if let posix = error as? POSIXError { return String(cString: strerror(posix.code.rawValue)) }
        return (error as NSError).localizedDescription
    }

    // MARK: - Low level I/O

    /// Streams `src` to `dst`, returning the SHA-256 of what was read. The page cache is
    /// bypassed so we hash what's really on the card, and verification later reads the drive.
    static func copy(from src: URL, to dst: URL, progress: (Int) -> Bool) throws -> String {
        let input = open(src.path, O_RDONLY)
        guard input >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(input) }
        _ = fcntl(input, F_NOCACHE, 1)

        let output = open(dst.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard output >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(output) }
        _ = fcntl(output, F_NOCACHE, 1)

        var hasher = SHA256()
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 16_384)
        defer { buffer.deallocate() }

        while true {
            let n = read(input, buffer, chunkSize)
            if n < 0 {
                if errno == EINTR { continue }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            if n == 0 { break }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: n))
            var offset = 0
            while offset < n {
                let w = write(output, buffer + offset, n - offset)
                if w < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                offset += w
            }
            if progress(n) { throw Cancelled() }
        }
        guard fsync(output) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return hasher.finalize().hex
    }

    public static func hash(file url: URL, progress: (Int) -> Bool = { _ in false }) throws -> String {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        _ = fcntl(fd, F_NOCACHE, 1)
        var hasher = SHA256()
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 16_384)
        defer { buffer.deallocate() }
        while true {
            let n = read(fd, buffer, chunkSize)
            if n < 0 {
                if errno == EINTR { continue }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            if n == 0 { break }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: n))
            if progress(n) { throw Cancelled() }
        }
        return hasher.finalize().hex
    }

    /// Extended attributes, Finder tags, permissions and timestamps.
    static func copyMetadata(from src: URL, to dst: URL) {
        _ = copyfile(src.path, dst.path, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_STAT))
        // Hidden/locked flags from the card shouldn't follow the file.
        chflags(dst.path, 0)
        if let created = try? src.resourceValues(forKeys: [.creationDateKey]).creationDate {
            var values = URLResourceValues()
            values.creationDate = created
            var target = dst
            try? target.setResourceValues(values)
        }
    }

    static func freeName(for relative: String, in root: URL) -> String {
        let folder = (relative as NSString).deletingLastPathComponent
        let file = (relative as NSString).lastPathComponent
        let base = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(ext)"
            let candidate = folder.isEmpty ? name : folder + "/" + name
            if !FileManager.default.fileExists(atPath: root.appendingPathComponent(candidate).path) { return candidate }
            n += 1
        }
    }
}

/// Smoothed throughput and time-remaining estimate.
final class SpeedMeter: @unchecked Sendable {
    private let total: Double
    private var done: Double
    private var samples: [(Date, Double)] = []

    init(totalUnits: Double, doneUnits: Double) {
        total = totalUnits
        done = doneUnits
    }

    func add(_ units: Double) {
        done += units
        let now = Date()
        samples.append((now, done))
        samples.removeAll { now.timeIntervalSince($0.0) > 5 }
    }

    var fraction: Double { total > 0 ? min(1, done / total) : 1 }

    var speed: Double {
        guard let first = samples.first, let last = samples.last else { return 0 }
        let dt = last.0.timeIntervalSince(first.0)
        return dt > 0.2 ? (last.1 - first.1) / dt : 0
    }

    var remaining: Double? {
        let s = speed
        return s > 0 ? (total - done) / s : nil
    }
}

extension Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
