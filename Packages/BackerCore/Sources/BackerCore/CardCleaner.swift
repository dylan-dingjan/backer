import Foundation

/// Removes media from a card.
public enum CardCleaner {
    public struct Result: Sendable, Equatable {
        public var deleted: Int
        public var skipped: [String]
    }

    /// After a copy: removes only the files that were verified on the drive.
    public static func deleteVerifiedFiles(of job: CopyJob, cardRoot: URL) -> Result {
        let verified = job.entries.filter { $0.status == .verified }.map { ($0.source, $0.size) }
        var result = delete(verified, cardRoot: cardRoot)
        result.skipped += job.entries.filter { $0.status != .verified }.map(\.source)
        return result
    }

    /// Without a copy: removes the photos, videos and sidecars a scan found. The camera's own
    /// database files and Backer's label stay.
    public static func deleteScannedFiles(_ files: [MediaFile], cardRoot: URL) -> Result {
        delete(files.map { ($0.relativePath, $0.size) }, cardRoot: cardRoot)
    }

    private static func delete(_ files: [(path: String, size: Int64)], cardRoot: URL) -> Result {
        var deleted = 0
        var skipped: [String] = []
        let fm = FileManager.default

        for file in files {
            let url = cardRoot.appendingPathComponent(file.path)
            // Last sanity check: still the same file size as when we looked at it.
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? -1
            guard size == file.size else {
                skipped.append(file.path)
                continue
            }
            do {
                try fm.removeItem(at: url)
                deleted += 1
            } catch {
                skipped.append(file.path)
            }
        }

        // Clear out macOS litter in the folders we touched.
        let dirs = Set(files.map { ($0.path as NSString).deletingLastPathComponent })
        for dir in dirs {
            let d = cardRoot.appendingPathComponent(dir)
            try? fm.removeItem(at: d.appendingPathComponent(".DS_Store"))
            if let items = try? fm.contentsOfDirectory(atPath: d.path) {
                for item in items where item.hasPrefix("._") { try? fm.removeItem(at: d.appendingPathComponent(item)) }
            }
        }
        return Result(deleted: deleted, skipped: skipped)
    }
}
