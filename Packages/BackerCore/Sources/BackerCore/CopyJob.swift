import Foundation

/// A copy from one card to one drive. Saved to disk as it runs, so it can be resumed.
public struct CopyJob: Codable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable {
        /// Planned, nothing copied yet.
        case ready
        /// Currently running.
        case running
        /// The card or drive disappeared, or the app quit mid-copy.
        case interrupted
        /// Stopped by the user. Can be resumed.
        case paused
        /// Every file copied and verified.
        case verified
        /// Finished, but some files differ or failed.
        case finishedWithIssues
        /// Verified and the card has been cleaned.
        case cleaned
        /// Thrown away by the user.
        case discarded

        public var isResumable: Bool { self == .interrupted || self == .paused || self == .running || self == .ready }
        public var isFinished: Bool { self == .verified || self == .finishedWithIssues || self == .cleaned }
    }

    public enum EntryStatus: String, Codable, Sendable {
        case pending
        case copied
        case verified
        /// The copy on the drive does not match the card.
        case mismatch
        /// Reading or writing failed.
        case failed
        /// The file was on the card when the job was planned but is gone now.
        case sourceMissing

        public var isProblem: Bool { self == .mismatch || self == .failed || self == .sourceMissing }
    }

    /// Why a file isn't verified, independent of UI language.
    public enum Problem: Codable, Hashable, Sendable {
        case sizeMismatch(actual: Int64, expected: Int64)
        case checksumMismatch
        case sourceMissing
        case readBackFailed(String)
        case ioError(String)
    }

    public struct Entry: Codable, Identifiable, Hashable, Sendable {
        public var id: Int
        /// Relative to the card root.
        public var source: String
        /// Relative to the drive root.
        public var destination: String
        public var size: Int64
        public var kind: MediaKind
        public var status: EntryStatus = .pending
        public var sourceHash: String?
        public var destinationHash: String?
        /// Raw detail (system error text). Use `problem` to describe the issue.
        public var message: String?
        public var problem: Problem?
        /// True if the file already existed on the drive with identical contents.
        public var wasAlreadyPresent: Bool = false

        public init(id: Int, source: String, destination: String, size: Int64, kind: MediaKind,
                    status: EntryStatus = .pending, message: String? = nil) {
            self.id = id
            self.source = source
            self.destination = destination
            self.size = size
            self.kind = kind
            self.status = status
            self.message = message
        }
    }

    public var id: UUID
    public var createdAt: Date
    public var updatedAt: Date
    public var shoot: String
    public var cardID: UUID
    public var cardName: String
    public var driveID: UUID
    public var driveName: String
    /// The shoot folder, relative to the drive root.
    public var destinationFolder: String
    public var state: State
    public var entries: [Entry]
    public var camera: CameraSummary?

    public init(id: UUID = UUID(), shoot: String, cardID: UUID, cardName: String, driveID: UUID,
                driveName: String, destinationFolder: String, entries: [Entry], camera: CameraSummary? = nil) {
        self.id = id
        self.createdAt = Date()
        self.updatedAt = Date()
        self.shoot = shoot
        self.cardID = cardID
        self.cardName = cardName
        self.driveID = driveID
        self.driveName = driveName
        self.destinationFolder = destinationFolder
        self.state = .ready
        self.entries = entries
        self.camera = camera
    }

    // MARK: - Summary

    public var totalFiles: Int { entries.count }
    public var totalBytes: Int64 { entries.reduce(0) { $0 + $1.size } }
    public var verifiedCount: Int { entries.filter { $0.status == .verified }.count }
    public var problems: [Entry] { entries.filter { $0.status.isProblem } }
    public var remainingCount: Int { entries.filter { $0.status == .pending || $0.status == .copied }.count }
    public var allVerified: Bool { !entries.isEmpty && entries.allSatisfy { $0.status == .verified } }
    public var verifiedBytes: Int64 { entries.filter { $0.status == .verified }.reduce(0) { $0 + $1.size } }

    /// Fraction of work done; copying and verifying each count for half.
    public var fractionDone: Double {
        let total = Double(totalBytes) * 2
        guard total > 0 else { return 0 }
        let done = entries.reduce(0.0) { acc, e in
            switch e.status {
            case .copied: return acc + Double(e.size)
            case .pending: return acc
            default: return acc + Double(e.size) * 2
            }
        }
        return done / total
    }
}

/// Keeps every job on disk as JSON so nothing is lost when media disappears or the app quits.
public final class JobStore: @unchecked Sendable {
    public let directory: URL
    private let queue = DispatchQueue(label: "backer.jobstore")
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func url(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }

    public func save(_ job: CopyJob) {
        var job = job
        job.updatedAt = Date()
        queue.sync {
            if let data = try? encoder.encode(job) {
                try? data.write(to: url(for: job.id), options: .atomic)
            }
        }
    }

    public func load(_ id: UUID) -> CopyJob? {
        queue.sync {
            guard let data = try? Data(contentsOf: url(for: id)) else { return nil }
            return try? decoder.decode(CopyJob.self, from: data)
        }
    }

    public func all() -> [CopyJob] {
        queue.sync {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "json" }
                .compactMap { try? decoder.decode(CopyJob.self, from: Data(contentsOf: $0)) }
                .sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    public func delete(_ id: UUID) {
        queue.sync { try? FileManager.default.removeItem(at: url(for: id)) }
    }

    /// Jobs that were cut off and can be picked up again.
    public func resumable() -> [CopyJob] { all().filter { $0.state.isResumable && $0.state != .ready } }

    /// Removes finished jobs older than the given age, keeping the history small.
    public func prune(olderThan age: TimeInterval) {
        let cutoff = Date().addingTimeInterval(-age)
        for job in all() where (job.state.isFinished || job.state == .discarded) && job.updatedAt < cutoff {
            delete(job.id)
        }
    }
}
