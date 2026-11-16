import Foundation

/// How files are arranged inside the shoot folder.
public struct LayoutOptions: Codable, Hashable, Sendable {
    /// Put photos and videos in separate subfolders.
    public var splitByKind: Bool
    public var photoFolderName: String
    public var videoFolderName: String
    /// Keep the card's own subfolders (e.g. `100MSDCF`) instead of flattening.
    public var keepCardFolders: Bool

    public init(splitByKind: Bool = true, photoFolderName: String = "Foto's",
                videoFolderName: String = "Video's", keepCardFolders: Bool = false) {
        self.splitByKind = splitByKind
        self.photoFolderName = photoFolderName
        self.videoFolderName = videoFolderName
        self.keepCardFolders = keepCardFolders
    }
}

public enum CopyPlanner {
    /// Builds a job: works out where every file on the card will land on the drive.
    public static func plan(scan: ScanResult, shoot: String, cardID: UUID, cardName: String,
                            driveID: UUID, driveName: String, destinationFolder: String,
                            layout: LayoutOptions, camera: CameraSummary? = nil) -> CopyJob {
        // Sidecars follow whatever kind of media dominates their folder.
        var dirKinds: [String: [MediaKind: Int]] = [:]
        for f in scan.files where f.kind != .sidecar {
            dirKinds[MediaScanner.parent(of: f.relativePath), default: [:]][f.kind, default: 0] += 1
        }
        func effectiveKind(_ f: MediaFile) -> MediaKind {
            guard f.kind == .sidecar else { return f.kind }
            var dir = MediaScanner.parent(of: f.relativePath)
            while true {
                if let counts = dirKinds[dir] {
                    return (counts[.video] ?? 0) > (counts[.photo] ?? 0) ? .video : .photo
                }
                if dir.isEmpty { break }
                dir = MediaScanner.parent(of: dir)
            }
            // A sidecar in a folder of its own (e.g. Sony's CLIP/*.XML) belongs to video.
            return dirKinds.values.contains { ($0[.video] ?? 0) > 0 } ? .video : .photo
        }

        let roots = Dictionary(uniqueKeysWithValues: scan.locations.map { ($0.kind, $0.commonParent) })
        var used = Set<String>()
        var entries: [CopyJob.Entry] = []

        for (i, file) in scan.files.enumerated() {
            let kind = effectiveKind(file)
            var parts: [String] = destinationFolder.isEmpty ? [] : [destinationFolder]
            if layout.splitByKind {
                let name = PathTemplate.sanitize(kind == .video ? layout.videoFolderName : layout.photoFolderName)
                if !name.isEmpty { parts.append(name) }
            }
            if layout.keepCardFolders {
                let dir = MediaScanner.parent(of: file.relativePath)
                let root = roots[kind] ?? ""
                if MediaScanner.isInside(dir, root), dir.count > root.count {
                    let sub = String(dir.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    if !sub.isEmpty { parts.append(sub) }
                }
            }
            let folder = parts.joined(separator: "/")
            let dest = uniqueName(folder: folder, file: (file.relativePath as NSString).lastPathComponent, used: &used)
            entries.append(CopyJob.Entry(id: i, source: file.relativePath, destination: dest, size: file.size, kind: file.kind))
        }

        return CopyJob(shoot: shoot, cardID: cardID, cardName: cardName, driveID: driveID,
                       driveName: driveName, destinationFolder: destinationFolder,
                       entries: entries, camera: camera)
    }

    /// `DSC0001.ARW` -> `DSC0001-2.ARW` when two card folders contain the same name.
    static func uniqueName(folder: String, file: String, used: inout Set<String>) -> String {
        let base = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        var candidate = file
        var n = 2
        func full(_ name: String) -> String { folder.isEmpty ? name : folder + "/" + name }
        while used.contains(full(candidate).lowercased()) {
            candidate = ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(ext)"
            n += 1
        }
        used.insert(full(candidate).lowercased())
        return full(candidate)
    }
}
