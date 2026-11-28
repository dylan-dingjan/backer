import Foundation

/// A single file found on a card, relative to the card's root.
public struct MediaFile: Codable, Hashable, Sendable {
    public var relativePath: String
    public var size: Int64
    public var kind: MediaKind
    public var modified: Date
    public var created: Date?

    public init(relativePath: String, size: Int64, kind: MediaKind, modified: Date, created: Date? = nil) {
        self.relativePath = relativePath
        self.size = size
        self.kind = kind
        self.modified = modified
        self.created = created
    }

    /// The best guess for when this was shot. Cameras write the capture time as the file time.
    public var captureDate: Date { min(created ?? modified, modified) }
}

/// Where to look for media on a card. Empty lists mean "search the whole card".
public struct ScanOptions: Codable, Hashable, Sendable {
    public var photoFolders: [String]
    public var videoFolders: [String]

    public init(photoFolders: [String] = [], videoFolders: [String] = []) {
        self.photoFolders = photoFolders
        self.videoFolders = videoFolders
    }
}

/// A folder where media was found, for display ("DCIM · 3 folders").
public struct MediaLocation: Hashable, Sendable {
    public var kind: MediaKind
    public var commonParent: String
    public var folderCount: Int
    public var fileCount: Int
}

public struct ScanResult: Sendable {
    public var files: [MediaFile]
    public var locations: [MediaLocation]

    public var photos: [MediaFile] { files.filter { $0.kind == .photo } }
    public var videos: [MediaFile] { files.filter { $0.kind == .video } }
    public var sidecars: [MediaFile] { files.filter { $0.kind == .sidecar } }
    public var rawCount: Int { photos.filter { MediaClassifier.isRaw($0.relativePath) }.count }
    public var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }
    public var isEmpty: Bool { photos.isEmpty && videos.isEmpty }

    public var dateRange: ClosedRange<Date>? {
        let dates = files.filter { $0.kind != .sidecar }.map(\.captureDate)
        guard let lo = dates.min(), let hi = dates.max() else { return nil }
        return lo...hi
    }

    /// Extensions with counts, most common first, e.g. [("ARW", 412), ("MP4", 18)].
    public var formats: [(String, Int)] {
        var counts: [String: Int] = [:]
        for f in files where f.kind != .sidecar {
            counts[(f.relativePath as NSString).pathExtension.uppercased(), default: 0] += 1
        }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    }
}

public enum MediaScanner {
    private static let skippedDirectories: Set<String> = [
        ".spotlight-v100", ".trashes", ".fseventsd", ".temporaryitems", ".documentrevisions-v100",
        "system volume information", "$recycle.bin", "lost.dir"
    ]

    /// Scans a mounted card for photos, videos and sidecars.
    public static func scan(root: URL, options: ScanOptions = ScanOptions()) throws -> ScanResult {
        let photoRoots = normalized(options.photoFolders)
        let videoRoots = normalized(options.videoFolders)

        // Which folders to walk. If either kind has no configured folders we walk the whole card.
        var searchRoots: [String]
        if photoRoots.isEmpty || videoRoots.isEmpty {
            searchRoots = [""]
        } else {
            searchRoots = Array(Set(photoRoots + videoRoots)).sorted()
        }
        // Remove roots nested inside other roots.
        searchRoots = searchRoots.filter { r in !searchRoots.contains { $0 != r && isInside(r, $0) } }

        var seen = Set<String>()
        var files: [MediaFile] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey,
                                      .contentModificationDateKey, .creationDateKey, .nameKey]

        for searchRoot in searchRoots {
            let start = searchRoot.isEmpty ? root : root.appendingPathComponent(searchRoot, isDirectory: true)
            guard FileManager.default.fileExists(atPath: start.path) else { continue }
            guard let walker = FileManager.default.enumerator(
                at: start, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true {
                    if skippedDirectories.contains(url.lastPathComponent.lowercased()) { walker.skipDescendants() }
                    continue
                }
                guard values?.isRegularFile == true else { continue }
                let rel = relativePath(of: url, in: root)
                guard !seen.contains(rel), let kind = MediaClassifier.kind(forPath: rel) else { continue }

                switch kind {
                case .photo where !photoRoots.isEmpty && !photoRoots.contains(where: { isInside(rel, $0) }):
                    continue
                case .video where !videoRoots.isEmpty && !videoRoots.contains(where: { isInside(rel, $0) }):
                    continue
                default: break
                }

                seen.insert(rel)
                files.append(MediaFile(
                    relativePath: rel,
                    size: Int64(values?.fileSize ?? 0),
                    kind: kind,
                    modified: values?.contentModificationDate ?? Date(),
                    created: values?.creationDate
                ))
            }
        }

        // Sidecars only count if there is real media in the same folder tree.
        let mediaDirs = Set(files.filter { $0.kind != .sidecar }.map { parent(of: $0.relativePath) })
        files.removeAll { f in
            guard f.kind == .sidecar else { return false }
            var dir = parent(of: f.relativePath)
            // Sony XAVC spreads one clip over CLIP/, THMBNL/ and SUB/ inside M4ROOT.
            if let r = dir.range(of: "M4ROOT", options: .caseInsensitive) { dir = String(dir[..<r.upperBound]) }
            return !mediaDirs.contains { isInside(dir, $0) || isInside($0, dir) }
        }

        files.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        return ScanResult(files: files, locations: locations(for: files))
    }

    static func locations(for files: [MediaFile]) -> [MediaLocation] {
        [MediaKind.photo, .video].compactMap { kind in
            let ofKind = files.filter { $0.kind == kind }
            guard !ofKind.isEmpty else { return nil }
            let dirs = Set(ofKind.map { parent(of: $0.relativePath) })
            return MediaLocation(kind: kind, commonParent: commonAncestor(Array(dirs)),
                                 folderCount: dirs.count, fileCount: ofKind.count)
        }
    }

    // MARK: - Path helpers

    public static func relativePath(of url: URL, in root: URL) -> String {
        let r = root.standardizedFileURL.path
        let p = url.standardizedFileURL.path
        guard p.hasPrefix(r) else { return url.lastPathComponent }
        return String(p.dropFirst(r.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func parent(of rel: String) -> String { (rel as NSString).deletingLastPathComponent }

    /// True if `path` is `folder` or lies inside it (case-insensitive, like FAT/exFAT).
    static func isInside(_ path: String, _ folder: String) -> Bool {
        if folder.isEmpty { return true }
        let p = path.lowercased(), f = folder.lowercased()
        return p == f || p.hasPrefix(f + "/")
    }

    static func normalized(_ folders: [String]) -> [String] {
        folders.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }.filter { !$0.isEmpty }
    }

    public static func commonAncestor(_ paths: [String]) -> String {
        guard var common = paths.first?.split(separator: "/").map(String.init) else { return "" }
        for p in paths.dropFirst() {
            let parts = p.split(separator: "/").map(String.init)
            var i = 0
            while i < common.count, i < parts.count, common[i].lowercased() == parts[i].lowercased() { i += 1 }
            common = Array(common.prefix(i))
        }
        return common.joined(separator: "/")
    }
}
