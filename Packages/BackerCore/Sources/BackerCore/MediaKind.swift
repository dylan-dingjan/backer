import Foundation

/// The kind of file Backer cares about on a camera card.
public enum MediaKind: String, Codable, CaseIterable, Sendable {
    case photo
    case video
    case sidecar
}

/// Decides which files on a card are photos, videos or sidecars, based on extension.
public enum MediaClassifier {
    public static let photoExtensions: Set<String> = [
        // Common
        "jpg", "jpeg", "heic", "heif", "hif", "png", "tif", "tiff", "dng", "webp", "avif",
        // RAW formats
        "arw", "srf", "sr2", "cr2", "cr3", "crw", "nef", "nrw", "raf", "rw2", "rwl", "orf",
        "ori", "pef", "srw", "x3f", "3fr", "fff", "iiq", "erf", "mef", "mos", "mrw", "kdc",
        "dcr", "gpr", "raw", "bay", "cap", "eip", "insp"
    ]

    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mxf", "avi", "mts", "m2ts", "m2t", "mpg", "mpeg", "3gp",
        "braw", "r3d", "crm", "insv", "360", "hevc", "h264", "mkv", "webm", "vrx"
    ]

    public static let sidecarExtensions: Set<String> = [
        "xmp", "xml", "thm", "lrf", "lrv", "srt", "wav", "bim", "cpi", "mpl", "bdm",
        "ppn", "smi", "rmd", "glv", "sav", "ctg"
    ]

    /// Camera database files that should stay on the card. Copying them is useless and
    /// deleting them confuses the camera.
    public static let ignoredFileNames: Set<String> = [
        "mediapro.xml", "cueup.xml", "status.bin", "index.bdm", "movieobj.bdm",
        ".backer"
    ]

    public static func kind(forPath path: String) -> MediaKind? {
        let name = (path as NSString).lastPathComponent
        let lower = name.lowercased()
        if lower.hasPrefix(".") || ignoredFileNames.contains(lower) { return nil }
        let ext = (lower as NSString).pathExtension
        // Sony XAVC keeps clip thumbnails and proxy recordings next to the clips. They travel
        // with the video but aren't photos or videos of their own.
        let folder = "/" + (path.lowercased() as NSString).deletingLastPathComponent + "/"
        if folder.contains("/m4root/thmbnl/") || folder.contains("/m4root/sub/") {
            return photoExtensions.contains(ext) || videoExtensions.contains(ext) ? .sidecar : nil
        }
        if photoExtensions.contains(ext) { return .photo }
        if videoExtensions.contains(ext) { return .video }
        if sidecarExtensions.contains(ext) { return .sidecar }
        return nil
    }

    /// RAW formats are reported separately in the UI.
    public static func isRaw(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return photoExtensions.contains(ext) && !["jpg", "jpeg", "heic", "heif", "hif", "png", "tif", "tiff", "webp", "avif"].contains(ext)
    }
}
