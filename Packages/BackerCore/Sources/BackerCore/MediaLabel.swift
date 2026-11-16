import CryptoKit
import Foundation

/// A hidden, encrypted marker on a card or drive that tells Backer "this is one of yours".
///
/// The file is sealed with AES-GCM. Without the key it can't be read or edited, and the
/// sealed payload includes the volume's capacity so a label copied to another volume
/// is rejected.
public struct MediaLabel: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case card, drive }

    public var kind: Kind
    public var id: UUID
    public var capacity: Int64
    public var createdAt: Date

    public init(kind: Kind, id: UUID, capacity: Int64, createdAt: Date = Date()) {
        self.kind = kind
        self.id = id
        self.capacity = capacity
        self.createdAt = createdAt
    }

    public static let fileName = ".backer"
    static let magic = Data("BKR1".utf8)

    public enum LabelError: Error, Equatable {
        case notFound
        case unreadable
        case wrongVolume
    }

    // MARK: - Sealing

    public func sealed(with key: SymmetricKey) throws -> Data {
        let payload = try JSONEncoder().encode(self)
        let box = try AES.GCM.seal(payload, using: key, authenticating: Self.magic)
        guard let combined = box.combined else { throw LabelError.unreadable }
        return Self.magic + combined
    }

    public static func open(_ data: Data, with key: SymmetricKey) throws -> MediaLabel {
        guard data.count > magic.count, data.prefix(magic.count) == magic else { throw LabelError.unreadable }
        do {
            let box = try AES.GCM.SealedBox(combined: data.dropFirst(magic.count))
            let payload = try AES.GCM.open(box, using: key, authenticating: magic)
            return try JSONDecoder().decode(MediaLabel.self, from: payload)
        } catch {
            throw LabelError.unreadable
        }
    }

    // MARK: - Volumes

    /// Reads and validates the label on a mounted volume.
    public static func read(volume: URL, capacity: Int64, key: SymmetricKey) throws -> MediaLabel {
        let url = volume.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { throw LabelError.notFound }
        let label = try open(data, with: key)
        guard capacityMatches(label.capacity, capacity) else { throw LabelError.wrongVolume }
        return label
    }

    /// Writes the label to the root of a volume and hides it.
    public func write(to volume: URL, key: SymmetricKey) throws {
        let url = volume.appendingPathComponent(Self.fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            // Make sure a previously locked label can be replaced.
            chflags(url.path, 0)
        }
        try sealed(with: key).write(to: url, options: .atomic)
        chflags(url.path, UInt32(UF_HIDDEN))
    }

    public static func remove(from volume: URL) {
        try? FileManager.default.removeItem(at: volume.appendingPathComponent(fileName))
    }

    /// Capacities reported by different readers can differ by a few MB.
    public static func capacityMatches(_ a: Int64, _ b: Int64) -> Bool {
        guard a > 0, b > 0 else { return false }
        return abs(Double(a - b)) / Double(max(a, b)) < 0.01
    }
}
