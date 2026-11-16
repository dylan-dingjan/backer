import Foundation

/// Removes files from a card, but only the ones that were verified on the drive.
public enum CardCleaner {
    public struct Result: Sendable {
        public var deleted: Int
        public var skipped: [String]
    }

    public static func deleteVerifiedFiles(of job: CopyJob, cardRoot: URL) -> Result {
        var deleted = 0
        var skipped: [String] = []
        let fm = FileManager.default

        for entry in job.entries {
            guard entry.status == .verified else {
                skipped.append(entry.source)
                continue
            }
            let url = cardRoot.appendingPathComponent(entry.source)
            // Last sanity check: same file size as what we verified.
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? -1
            guard size == entry.size else {
                skipped.append(entry.source)
                continue
            }
            do {
                try fm.removeItem(at: url)
                deleted += 1
            } catch {
                skipped.append(entry.source)
            }
        }

        // Clear out macOS litter in the folders we touched.
        let dirs = Set(job.entries.map { ($0.source as NSString).deletingLastPathComponent })
        for dir in dirs {
            let d = cardRoot.appendingPathComponent(dir)
            for junk in [".DS_Store"] { try? fm.removeItem(at: d.appendingPathComponent(junk)) }
            if let items = try? fm.contentsOfDirectory(atPath: d.path) {
                for item in items where item.hasPrefix("._") { try? fm.removeItem(at: d.appendingPathComponent(item)) }
            }
        }
        return Result(deleted: deleted, skipped: skipped)
    }
}
