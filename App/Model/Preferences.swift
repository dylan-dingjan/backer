import BackerCore
import Foundation

/// A card the user registered.
struct KnownCard: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var capacity: Int64
    var lastVolumeName: String
    /// Relative to the card root. Empty = find automatically.
    var photoFolders: [String] = []
    var videoFolders: [String] = []
    var addedAt: Date = Date()

    var scanOptions: ScanOptions { ScanOptions(photoFolders: photoFolders, videoFolders: videoFolders) }
}

/// An SSD or other drive the user copies to.
struct KnownDrive: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var capacity: Int64
    var lastVolumeName: String
    /// Folder on the drive where shoots go, relative to its root. Empty = drive root.
    var baseFolder: String = ""
    var addedAt: Date = Date()
}

enum DateSource: String, Codable, CaseIterable, Identifiable {
    case capture, today
    var id: String { rawValue }
    var label: String {
        self == .capture ? L("Opnamedatum (eerste foto)", "Capture date (first photo)") : L("Datum van kopiëren", "Date of copying")
    }
}

struct Preferences: Codable {
    var cards: [KnownCard] = []
    var drives: [KnownDrive] = []
    var template = PathTemplate()
    var layout = LayoutOptions()
    var dateSource: DateSource = .capture
    var autoOpen = true
    var autoCloseSeconds = 5
    var notifications = true
    var lastDriveID: UUID?
    var recentShootNames: [String] = []
    var didFirstLaunch = false
    var onboardingDone = false
    var language: AppLanguage = .system

    init() {}

    // Tolerant decoding so new settings never wipe existing ones.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        cards = (try? c.decode([KnownCard].self, forKey: .cards)) ?? d.cards
        drives = (try? c.decode([KnownDrive].self, forKey: .drives)) ?? d.drives
        template = (try? c.decode(PathTemplate.self, forKey: .template)) ?? d.template
        layout = (try? c.decode(LayoutOptions.self, forKey: .layout)) ?? d.layout
        dateSource = (try? c.decode(DateSource.self, forKey: .dateSource)) ?? d.dateSource
        autoOpen = (try? c.decode(Bool.self, forKey: .autoOpen)) ?? d.autoOpen
        autoCloseSeconds = (try? c.decode(Int.self, forKey: .autoCloseSeconds)) ?? d.autoCloseSeconds
        notifications = (try? c.decode(Bool.self, forKey: .notifications)) ?? d.notifications
        lastDriveID = try? c.decode(UUID.self, forKey: .lastDriveID)
        recentShootNames = (try? c.decode([String].self, forKey: .recentShootNames)) ?? []
        didFirstLaunch = (try? c.decode(Bool.self, forKey: .didFirstLaunch)) ?? false
        onboardingDone = (try? c.decode(Bool.self, forKey: .onboardingDone)) ?? false
        // Settings from before the language choice existed were made in Dutch: keep it that way.
        language = (try? c.decode(AppLanguage.self, forKey: .language)) ?? (didFirstLaunch ? .nl : .system)
    }
}

enum AppPaths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Backer", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    static var settings: URL { support.appendingPathComponent("settings.json") }
    static var jobs: URL { support.appendingPathComponent("Jobs", isDirectory: true) }
}

enum PreferencesStore {
    static func load() -> Preferences {
        guard let data = try? Data(contentsOf: AppPaths.settings),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return prefs
    }

    static func save(_ prefs: Preferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(prefs) {
            try? data.write(to: AppPaths.settings, options: .atomic)
        }
    }
}
