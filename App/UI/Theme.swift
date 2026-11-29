import AppKit
import SwiftUI

/// Brand tokens. Every color has a light and a dark value and follows the system appearance.
enum Theme {
    static let background = dynamic(0xF4F6F1, 0x0B1F18)
    static let surface = dynamic(0xFFFFFF, 0x12291F)
    static let line = dynamic(0xDCE3DC, 0x1F3B2F)
    static let text = dynamic(0x0E2A21, 0xEAF2EC)
    static let muted = dynamic(0x5E6F67, 0x7F968B)
    static let accent = dynamic(0x0E2A21, 0xD9FF43)
    static let onAccent = dynamic(0xD9FF43, 0x0B1F18)
    static let highlight = Color(hex: 0xD9FF43)
    static let forest = Color(hex: 0x0E2A21)
    static let verified = dynamic(0x1F9E62, 0x4BE38F)
    static let caution = dynamic(0xC77A00, 0xFFC24B)
    static let fault = dynamic(0xD7263D, 0xFF5D6E)
    /// Lime bar track / soft tints.
    static let track = dynamic(0xE6ECE4, 0x1A3529)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

enum BrandFont {
    /// Bricolage Grotesque: titles, wordmark, buttons.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .custom("Bricolage Grotesque", size: size).weight(weight)
    }

    /// Geist Mono: numbers, paths, checksums.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Geist Mono", size: size).weight(weight).monospacedDigit()
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

// MARK: - Logo

/// The "Landing" mark: two chevrons dropping into a block.
struct BackerMark: View {
    var chevron: Color = Theme.accent
    var block: Color = Theme.accent
    var size: CGFloat = 20

    var body: some View {
        Canvas { ctx, canvas in
            let s = canvas.height / 124
            let dx = (canvas.width - 100 * s) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: dx + x * s, y: y * s) }
            let style = StrokeStyle(lineWidth: 15 * s, lineCap: .round, lineJoin: .round)
            for (y, alpha) in [(CGFloat(14), 0.4), (44, 0.72)] {
                var path = Path()
                path.move(to: p(14, y)); path.addLine(to: p(50, y + 26)); path.addLine(to: p(86, y))
                ctx.stroke(path, with: .color(chevron.opacity(alpha)), style: style)
            }
            let rect = CGRect(origin: p(8, 78), size: CGSize(width: 84 * s, height: 36 * s))
            ctx.fill(Path(roundedRect: rect, cornerRadius: 8 * s), with: .color(block))
        }
        .frame(width: size * 100 / 124, height: size)
    }
}

struct Wordmark: View {
    var size: CGFloat = 18
    var body: some View {
        HStack(spacing: size * 0.3) {
            BackerMark(size: size * 1.05)
            Text("backer")
                .font(BrandFont.display(size, .heavy))
                .tracking(-size * 0.04)
                .foregroundStyle(Theme.text)
        }
    }
}

// MARK: - Components

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
    }
}

struct Pill: View {
    var text: String
    var color: Color = Theme.accent
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct BrandButtonStyle: ButtonStyle {
    enum Kind { case primary, verified, secondary, danger }
    var kind: Kind = .primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(BrandFont.display(13.5, .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .foregroundStyle(foreground)
            .background(background.opacity(configuration.isPressed ? 0.8 : 1),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                if kind == .secondary {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line)
                }
            }
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }

    private var background: Color {
        switch kind {
        case .primary: Theme.accent
        case .verified: Theme.verified
        case .secondary: Theme.surface
        case .danger: Theme.fault
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: Theme.onAccent
        case .verified: Color(hex: 0x06331F)
        case .secondary: Theme.text
        case .danger: .white
        }
    }
}

struct ProgressBar: View {
    var value: Double
    var color: Color = Theme.highlight
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(color).frame(width: max(height, geo.size.width * min(1, max(0, value))))
                    .animation(.easeOut(duration: 0.25), value: value)
            }
        }
        .frame(height: height)
    }
}

struct IconButton: View {
    var symbol: String
    var help: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct MetaRow: View {
    var symbol: String
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 14)
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
        }
    }
}

/// Destructive confirmation: the button only works after typing the confirm word
/// ("verwijderen" / "delete").
struct TypeToConfirm: View {
    var actionTitle: String
    var onConfirm: () -> Void
    var onCancel: () -> Void

    @State private var typed = ""
    @FocusState private var focused: Bool

    static var word: String { L("verwijderen", "delete") }
    private var matches: Bool { typed.trimmingCharacters(in: .whitespaces).lowercased() == Self.word }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            (Text(L("Typ ", "Type ")) + Text(Self.word).font(BrandFont.mono(12, .medium)).foregroundColor(Theme.fault)
                + Text(L(" om te bevestigen.", " to confirm.")))
                .font(.system(size: 12))
            TextField(Self.word, text: $typed)
                .textFieldStyle(.plain)
                .font(BrandFont.mono(13))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(matches ? Theme.fault : (focused ? Theme.accent.opacity(0.6) : Theme.line)))
                .focused($focused)
                .onSubmit { if matches { onConfirm() } }
            HStack {
                Button(L("Annuleer", "Cancel"), action: onCancel)
                    .buttonStyle(BrandButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, action: onConfirm)
                    .buttonStyle(BrandButtonStyle(kind: .danger))
                    .disabled(!matches)
            }
        }
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            focused = true
        }
    }
}
