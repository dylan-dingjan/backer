import Foundation

/// Keeps the camera's own index files on the card consistent after Backer removes media.
///
/// Sony cameras keep two databases on the card itself:
///
/// - `PRIVATE/M4ROOT/MEDIAPRO.XML`: plain XML listing every XAVC clip together with its
///   metadata XML (`CLIP/C0001M01.XML`) and thumbnail (`THMBNL/C0001T01.JPG`). Entries for
///   clips that no longer exist make the camera complain, so we drop them.
/// - `AVF_INFO/`: a proprietary binary "image database" covering photos and clips. It can't be
///   edited safely, but the camera rebuilds it when it's missing. We reset it only when the
///   card holds no media any more; otherwise the camera's "Recover Image DB" fixes it.
public enum CameraDatabase {
    public struct Result: Sendable, Equatable {
        /// Clip entries removed from MEDIAPRO.XML.
        public var clipEntriesRemoved = 0
        /// Thumbnails and clip XMLs of removed clips that were still on the card.
        public var orphansRemoved = 0
        /// AVF_INFO was cleared so the camera rebuilds it.
        public var imageDatabaseReset = false
        /// Media is left on the card while AVF_INFO exists: the camera may ask to recover.
        public var needsInCameraRecovery = false

        public var changedAnything: Bool { clipEntriesRemoved > 0 || orphansRemoved > 0 || imageDatabaseReset }
    }

    public static func repair(cardRoot: URL) -> Result {
        var result = Result()
        repairMediaProfile(cardRoot: cardRoot, result: &result)
        repairImageDatabase(cardRoot: cardRoot, result: &result)
        return result
    }

    // MARK: - MEDIAPRO.XML

    private static let materialPattern = try! NSRegularExpression(
        pattern: #"[ \t]*<Material\s[^>]*?uri="([^"]+)"[^>]*>.*?</Material>[ \t]*\r?\n?"#,
        options: [.dotMatchesLineSeparators]
    )
    private static let relevantPattern = try! NSRegularExpression(pattern: #"<RelevantInfo\s[^>]*?uri="([^"]+)""#)

    static func repairMediaProfile(cardRoot: URL, result: inout Result) {
        let m4root = cardRoot.appendingPathComponent("PRIVATE/M4ROOT")
        let profile = m4root.appendingPathComponent("MEDIAPRO.XML")
        guard let xml = try? String(contentsOf: profile, encoding: .utf8) else { return }
        let fm = FileManager.default
        let ns = xml as NSString
        var kept = ""
        var cursor = 0

        for match in materialPattern.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let clip = ns.substring(with: match.range(at: 1))
            kept += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            cursor = match.range.location + match.range.length

            if fm.fileExists(atPath: resolve(clip, in: m4root).path) {
                kept += ns.substring(with: match.range)
                continue
            }
            // The clip is gone: drop the entry and whatever belonged to it.
            result.clipEntriesRemoved += 1
            let block = ns.substring(with: match.range) as NSString
            for rel in relevantPattern.matches(in: block as String, range: NSRange(location: 0, length: block.length)) {
                let url = resolve(block.substring(with: rel.range(at: 1)), in: m4root)
                if fm.fileExists(atPath: url.path), (try? fm.removeItem(at: url)) != nil {
                    result.orphansRemoved += 1
                }
                removeAppleDouble(of: url)
            }
        }
        guard result.clipEntriesRemoved > 0 else { return }
        kept += ns.substring(from: cursor)
        try? kept.write(to: profile, atomically: true, encoding: .utf8)
    }

    // MARK: - AVF_INFO

    static func repairImageDatabase(cardRoot: URL, result: inout Result) {
        let avf = cardRoot.appendingPathComponent("AVF_INFO")
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: avf.path), !items.isEmpty else { return }

        if hasMedia(cardRoot) {
            result.needsInCameraRecovery = true
            return
        }
        for item in items {
            try? fm.removeItem(at: avf.appendingPathComponent(item))
        }
        result.imageDatabaseReset = true
    }

    /// Any photo or video left on the card (camera folders only, ignoring thumbnails).
    static func hasMedia(_ cardRoot: URL) -> Bool {
        let fm = FileManager.default
        for folder in ["DCIM", "PRIVATE/M4ROOT/CLIP", "PRIVATE/AVCHD/BDMV/STREAM"] {
            let dir = cardRoot.appendingPathComponent(folder)
            guard let walker = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker {
                let rel = MediaScanner.relativePath(of: url, in: cardRoot)
                if let kind = MediaClassifier.kind(forPath: rel), kind != .sidecar { return true }
            }
        }
        return false
    }

    // MARK: - Helpers

    /// MEDIAPRO uses paths like `./CLIP/C0001.MP4`, relative to M4ROOT.
    static func resolve(_ uri: String, in m4root: URL) -> URL {
        var path = uri
        if path.hasPrefix("./") { path.removeFirst(2) }
        return m4root.appendingPathComponent(path)
    }

    static func removeAppleDouble(of url: URL) {
        let ad = url.deletingLastPathComponent().appendingPathComponent("._" + url.lastPathComponent)
        try? FileManager.default.removeItem(at: ad)
    }
}
