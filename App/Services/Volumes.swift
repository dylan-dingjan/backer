import AppKit
import Foundation

/// Facts about a mounted volume.
struct VolumeInfo: Hashable, Identifiable {
    var url: URL
    var name: String
    var capacity: Int64
    var available: Int64
    var isRemovable: Bool
    var isEjectable: Bool
    var isInternal: Bool
    var format: String

    var id: String { url.path }

    /// Cards, card readers and external drives. Not the startup disk or network shares.
    var isExternalMedia: Bool { isRemovable || isEjectable || !isInternal }

    /// Quick check for camera folders, so we don't treat every USB stick as a card.
    var looksLikeCameraCard: Bool {
        let fm = FileManager.default
        return ["DCIM", "PRIVATE", "AVCHD", "CLIP", "XDROOT", "CONTENTS", "M4ROOT", "DJI", "100GOPRO"]
            .contains { fm.fileExists(atPath: url.appendingPathComponent($0).path) }
    }

    static let keys: [URLResourceKey] = [
        .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsRemovableKey,
        .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsRootFileSystemKey, .volumeIsLocalKey,
        .volumeIsBrowsableKey, .volumeLocalizedFormatDescriptionKey
    ]

    static func load(_ url: URL) -> VolumeInfo? {
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
        if v.volumeIsRootFileSystem == true || v.volumeIsLocal == false || v.volumeIsBrowsable == false { return nil }
        let info = VolumeInfo(
            url: url,
            name: v.volumeName ?? url.lastPathComponent,
            capacity: Int64(v.volumeTotalCapacity ?? 0),
            available: Int64(v.volumeAvailableCapacity ?? 0),
            isRemovable: v.volumeIsRemovable ?? false,
            isEjectable: v.volumeIsEjectable ?? false,
            isInternal: v.volumeIsInternal ?? true,
            format: v.volumeLocalizedFormatDescription ?? ""
        )
        return info.isExternalMedia ? info : nil
    }

    func refreshed() -> VolumeInfo { VolumeInfo.load(url) ?? self }
}

/// Watches for volumes appearing and disappearing.
@MainActor
final class VolumeMonitor {
    var onChange: (() -> Void)?

    private var observers: [NSObjectProtocol] = []

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            })
        }
    }

    static func mounted() -> [VolumeInfo] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: VolumeInfo.keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap(VolumeInfo.load)
    }

    static func eject(_ url: URL) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
    }
}
