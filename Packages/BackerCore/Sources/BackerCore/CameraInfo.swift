import Foundation
import ImageIO

/// What the photos on a card say about the camera and the photographer.
public struct CameraSummary: Codable, Hashable, Sendable {
    public var cameras: [String] = []
    public var lenses: [String] = []
    public var artists: [String] = []
    public var copyrights: [String] = []
    public var firstCapture: Date?
    public var lastCapture: Date?

    public init() {}

    /// Short camera label suitable for folder names, e.g. "ILCE-7M4".
    public var primaryModel: String? { cameras.first.map { $0.split(separator: " ").last.map(String.init) ?? $0 } }
    public var isEmpty: Bool { cameras.isEmpty && lenses.isEmpty && artists.isEmpty && copyrights.isEmpty }
}

public enum CameraInfoReader {
    /// Reads EXIF from a sample of photos spread across the card. Reading headers is cheap,
    /// but a card can hold thousands of files, so we sample.
    public static func summarize(root: URL, photos: [MediaFile], sampleSize: Int = 16) -> CameraSummary {
        var summary = CameraSummary()
        guard !photos.isEmpty else { return summary }

        let step = max(1, photos.count / sampleSize)
        var sample = stride(from: 0, to: photos.count, by: step).map { photos[$0] }
        if let last = photos.last, sample.last != last { sample.append(last) }

        var cameras: [String: Int] = [:], lenses: [String: Int] = [:]
        var artists: [String: Int] = [:], copyrights: [String: Int] = [:]
        var dates: [Date] = []

        for file in sample {
            let url = root.appendingPathComponent(file.relativePath)
            guard let props = properties(of: url) else { continue }
            let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
            let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
            let aux = props[kCGImagePropertyExifAuxDictionary as String] as? [String: Any] ?? [:]
            let iptc = props[kCGImagePropertyIPTCDictionary as String] as? [String: Any] ?? [:]

            if let camera = cameraName(make: tiff[kCGImagePropertyTIFFMake as String] as? String,
                                       model: tiff[kCGImagePropertyTIFFModel as String] as? String) {
                cameras[camera, default: 0] += 1
            }
            if let lens = clean(exif[kCGImagePropertyExifLensModel as String] as? String
                                ?? aux[kCGImagePropertyExifAuxLensModel as String] as? String) {
                lenses[lens, default: 0] += 1
            }
            for a in [tiff[kCGImagePropertyTIFFArtist as String] as? String,
                      (iptc[kCGImagePropertyIPTCByline as String] as? [String])?.first] {
                if let a = clean(a) { artists[a, default: 0] += 1 }
            }
            for c in [tiff[kCGImagePropertyTIFFCopyright as String] as? String,
                      iptc[kCGImagePropertyIPTCCopyrightNotice as String] as? String] {
                if let c = clean(c) { copyrights[c, default: 0] += 1 }
            }
            if let raw = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String,
               let d = exifDate(raw) { dates.append(d) }
        }

        func ranked(_ d: [String: Int]) -> [String] { d.sorted { $0.value > $1.value }.map(\.key) }
        summary.cameras = ranked(cameras)
        summary.lenses = ranked(lenses)
        summary.artists = ranked(artists)
        summary.copyrights = ranked(copyrights)
        summary.firstCapture = dates.min()
        summary.lastCapture = dates.max()
        return summary
    }

    static func properties(of url: URL) -> [String: Any]? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts),
              CGImageSourceGetCount(src) > 0 else { return nil }
        return CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [String: Any]
    }

    /// "SONY" + "ILCE-7M4" -> "Sony ILCE-7M4"; "Canon" + "Canon EOS R5" -> "Canon EOS R5".
    public static func cameraName(make: String?, model: String?) -> String? {
        let make = clean(make), model = clean(model)
        guard let model else { return make.map(prettyMake) }
        guard let make else { return model }
        let pm = prettyMake(make)
        if model.lowercased().hasPrefix(make.lowercased().split(separator: " ").first.map(String.init) ?? make.lowercased()) {
            // Model already contains the brand.
            let rest = model.dropFirst(model.split(separator: " ").first?.count ?? 0)
            return (pm + rest).trimmingCharacters(in: .whitespaces)
        }
        return "\(pm) \(model)"
    }

    static func prettyMake(_ make: String) -> String {
        let known: [String: String] = [
            "nikon corporation": "Nikon", "olympus imaging corp.": "Olympus", "om digital solutions": "OM System",
            "fujifilm": "Fujifilm", "sony": "Sony", "canon": "Canon", "panasonic": "Panasonic",
            "leica camera ag": "Leica", "ricoh imaging company, ltd.": "Ricoh", "pentax": "Pentax",
            "hasselblad": "Hasselblad", "dji": "DJI", "gopro": "GoPro", "apple": "Apple", "sigma": "Sigma"
        ]
        if let k = known[make.lowercased()] { return k }
        let first = make.split(separator: " ").first.map(String.init) ?? make
        return first.count <= 3 ? first.uppercased() : first.capitalized
    }

    static func clean(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
              !t.isEmpty else { return nil }
        return t
    }

    static func exifDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: s)
    }
}
