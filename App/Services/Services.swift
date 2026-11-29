import AppKit
import CryptoKit
import Foundation
import Security
import ServiceManagement
import UserNotifications

/// The secret key that seals media labels. Lives in the user's Keychain.
enum LabelKey {
    private static let service = "io.github.dylan-dingjan.backer"
    private static let account = "media-label-key"
    private static var cached: SymmetricKey?

    static var key: SymmetricKey {
        if let cached { return cached }
        let key = loadFromKeychain() ?? loadFromFile() ?? create()
        cached = key
        return key
    }

    private static func loadFromKeychain() -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    private static var fallbackURL: URL { AppPaths.support.appendingPathComponent(".label-key") }

    private static func loadFromFile() -> SymmetricKey? {
        guard let data = try? Data(contentsOf: fallbackURL), data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    private static func create() -> SymmetricKey {
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "Backer media label key",
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data
        ]
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            // No Keychain access: keep it in a private file instead.
            try? data.write(to: fallbackURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fallbackURL.path)
        }
        return key
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Backer: login item change failed: \(error.localizedDescription)")
        }
    }
}

/// System notifications. Clicking one opens the popover.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: (() -> Void)?
    var isEnabled = true

    func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(_ title: String, _ body: String, sound: Bool = false, id: String = UUID().uuidString) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if sound { content.sound = .default }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in self.onOpen?() }
        completionHandler()
    }
}

enum Format {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    static func speed(_ bps: Double) -> String {
        bps > 0 ? ByteCountFormatter.string(fromByteCount: Int64(bps), countStyle: .file) + "/s" : "–"
    }

    static func duration(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s > 0 else { return L("berekenen…", "calculating…") }
        if s < 60 { return L("\(Int(s)) s over", "\(Int(s)) s left") }
        if s < 3600 { return L("\(Int(s / 60)) min over", "\(Int(s / 60)) min left") }
        let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
        return L(String(format: "%d u %02d min over", h, m), String(format: "%d h %02d min left", h, m))
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    static func files(_ n: Int) -> String { count(n, L("bestand", "file"), L("bestanden", "files")) }

    static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Localization.shared.locale
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }

    static func dateRange(_ r: ClosedRange<Date>?) -> String? {
        guard let r else { return nil }
        let a = day(r.lowerBound), b = day(r.upperBound)
        return a == b ? a : "\(a) – \(b)"
    }
}
