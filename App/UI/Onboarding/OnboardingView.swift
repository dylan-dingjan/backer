import AppKit
import BackerCore
import SwiftUI

/// First-run introduction: language, how Backer works, linking an SSD and a card,
/// choosing a folder structure, and the last few preferences.
struct OnboardingView: View {
    @Bindable var model: AppModel
    var onFinish: () -> Void

    enum Step: Int, CaseIterable {
        case welcome, howItWorks, drive, card, structure, done
    }

    @State private var step: Step = .welcome
    @State private var forward = true

    var body: some View {
        ZStack {
            AmbientBackground(step: step.rawValue)

            VStack(spacing: 0) {
                StepBar(current: step.rawValue, total: Step.allCases.count)
                    .padding(.top, 38)
                    .padding(.horizontal, 48)
                    .opacity(step == .welcome ? 0 : 1)

                ZStack {
                    page(step)
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                        ))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                footer
                    .padding(.horizontal, 48)
                    .padding(.bottom, 32)
            }
        }
        .frame(width: 760, height: 580)
        .foregroundStyle(Theme.text)
    }


    // MARK: Pages

    @ViewBuilder
    private func page(_ step: Step) -> some View {
        switch step {
        case .welcome: WelcomePage(model: model)
        case .howItWorks: HowItWorksPage()
        case .drive: DrivePage(model: model)
        case .card: CardPage(model: model)
        case .structure: StructurePage(model: model)
        case .done: DonePage(model: model)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 14) {
            if step != .welcome {
                Button { go(-1) } label: {
                    Label(L("Terug", "Back"), systemImage: "chevron.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            Spacer()
            if step == .drive || step == .card, !skipLabel.isEmpty {
                Button(skipLabel) { go(1) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .transition(.opacity)
            }
            Button {
                step == .done ? finish() : go(1)
            } label: {
                HStack(spacing: 8) {
                    Text(primaryLabel)
                    Image(systemName: step == .done ? "arrow.down.to.line" : "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .contentTransition(.opacity)
            }
            .buttonStyle(BrandButtonStyle())
            .frame(width: step == .welcome ? 220 : 180)
            .keyboardShortcut(.defaultAction)
        }
        .animation(.snappy, value: step)
    }

    private var primaryLabel: String {
        switch step {
        case .welcome: L("Laten we beginnen", "Let's get started")
        case .done: L("Open Backer", "Open Backer")
        case .drive where model.prefs.drives.isEmpty: L("Verder", "Continue")
        case .card where model.prefs.cards.isEmpty: L("Verder", "Continue")
        default: L("Volgende", "Next")
        }
    }

    private var skipLabel: String {
        let done = step == .drive ? !model.prefs.drives.isEmpty : !model.prefs.cards.isEmpty
        return done ? "" : L("Later doen", "Do this later")
    }

    private func go(_ delta: Int) {
        guard let next = Step(rawValue: step.rawValue + delta) else { return }
        forward = delta > 0
        withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) { step = next }
    }

    private func finish() {
        onFinish()
    }
}

// MARK: - Shared pieces

/// Soft lime glow that drifts as you move through the steps.
private struct AmbientBackground: View {
    var step: Int
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.background
                Circle()
                    .fill(Theme.highlight.opacity(0.22))
                    .frame(width: 520, height: 520)
                    .blur(radius: 110)
                    .offset(x: CGFloat(step) * 70 - 220 + (drift ? 30 : -30),
                            y: -geo.size.height * 0.32 + (drift ? 20 : -10))
                Circle()
                    .fill(Theme.verified.opacity(0.12))
                    .frame(width: 420, height: 420)
                    .blur(radius: 120)
                    .offset(x: geo.size.width * 0.35 - CGFloat(step) * 40, y: geo.size.height * 0.38 + (drift ? -25 : 15))
            }
            .animation(.spring(response: 1.2, dampingFraction: 0.9), value: step)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

private struct StepBar: View {
    var current: Int
    var total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? Theme.accent : Theme.line)
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        if i == current {
                            Capsule().fill(Theme.highlight).frame(width: 14).transition(.scale)
                        }
                    }
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: current)
            }
        }
    }
}

/// Page layout: big title, subtitle, content.
private struct PageScaffold<Content: View>: View {
    var symbol: String?
    var title: String
    var subtitle: String
    @ViewBuilder var content: Content
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 46, height: 46)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .scaleEffect(shown ? 1 : 0.6)
                        .rotationEffect(.degrees(shown ? 0 : -12))
                }
                Text(title)
                    .font(BrandFont.display(34, .heavy))
                    .tracking(-1.2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560, alignment: .leading)
            }
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)

            content
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 48)
        .padding(.top, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.75).delay(0.05)) { shown = true }
        }
    }
}

/// Fades and lifts its content in after a delay, for staggered lists.
private struct Stagger: ViewModifier {
    var index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.8).delay(0.12 + Double(index) * 0.08)) { shown = true }
            }
    }
}

private extension View {
    func stagger(_ index: Int) -> some View { modifier(Stagger(index: index)) }
}

/// A row for a volume in the drive and card steps.
private struct VolumeRow<Trailing: View>: View {
    var symbol: String
    var title: String
    var detail: String
    var linked: Bool
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(linked ? Theme.verified.opacity(0.18) : Theme.background)
                Image(systemName: linked ? "checkmark" : symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(linked ? Theme.verified : Theme.muted)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(BrandFont.display(15, .bold))
                Text(detail).font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
            }
            Spacer()
            trailing
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(linked ? Theme.verified.opacity(0.6) : Theme.line, lineWidth: linked ? 1.5 : 1))
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: linked)
    }
}

/// "Waiting for…" with a breathing icon.
private struct WaitingView: View {
    var symbol: String
    var text: String
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Theme.highlight.opacity(0.6), lineWidth: 2)
                    .scaleEffect(pulse ? 1.5 : 0.9)
                    .opacity(pulse ? 0 : 0.9)
                Circle().fill(Theme.highlight.opacity(0.25))
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
            }
            .frame(width: 42, height: 42)
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
            Spacer()
            ProgressView().controlSize(.small)
        }
        .padding(12)
        .background(Theme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(Theme.line))
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

// MARK: - Animated logo

/// The mark, assembled live: the chevrons drop in one after another and land on the block.
struct AnimatedMark: View {
    var size: CGFloat
    var loop = true
    var landed: Color = Theme.accent

    @State private var stage = 0

    var body: some View {
        let s = size / 124
        ZStack(alignment: .topLeading) {
            chevron(y: 14, s: s)
                .opacity(stage >= 1 ? 0.4 : 0)
                .offset(y: stage >= 1 ? 0 : -40 * s)
            chevron(y: 44, s: s)
                .opacity(stage >= 2 ? 0.72 : 0)
                .offset(y: stage >= 2 ? 0 : -40 * s)
            RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                .fill(stage >= 3 ? landed : Theme.accent)
                .frame(width: 84 * s, height: 36 * s)
                .offset(x: 8 * s, y: 78 * s)
                .scaleEffect(x: stage == 3 ? 1.06 : 1, y: stage == 3 ? 0.88 : 1, anchor: .bottom)
        }
        .frame(width: 100 * s, height: 124 * s)
        .task {
            repeat {
                stage = 0
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) { stage = 1 }
                try? await Task.sleep(for: .milliseconds(240))
                withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) { stage = 2 }
                try? await Task.sleep(for: .milliseconds(260))
                withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { stage = 3 }
                try? await Task.sleep(for: .milliseconds(200))
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { stage = 4 }
                guard loop else { return }
                try? await Task.sleep(for: .seconds(3.2))
                withAnimation(.easeIn(duration: 0.25)) { stage = 0 }
                try? await Task.sleep(for: .milliseconds(250))
            } while !Task.isCancelled
        }
    }

    private func chevron(y: CGFloat, s: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 14 * s, y: y * s))
            p.addLine(to: CGPoint(x: 50 * s, y: (y + 26) * s))
            p.addLine(to: CGPoint(x: 86 * s, y: y * s))
        }
        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 15 * s, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - 1. Welcome

private struct WelcomePage: View {
    @Bindable var model: AppModel
    @State private var shown = false
    @Namespace private var lang

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            AnimatedMark(size: 96)
                .scaleEffect(shown ? 1 : 0.7)
            Text("backer")
                .font(BrandFont.display(64, .heavy))
                .tracking(-2.6)
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 16)
            Text(L("Kaart erin. Geverifieerd eruit.", "Card in. Verified out."))
                .font(BrandFont.display(19, .semibold))
                .foregroundStyle(Theme.muted)
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 10)
                .contentTransition(.opacity)

            HStack(spacing: 4) {
                ForEach(AppLanguage.allCases) { language in
                    let selected = model.prefs.language == language
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { choose(language) }
                    } label: {
                        Text(language.displayName)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                            .padding(.horizontal, 16).padding(.vertical, 7)
                            .background {
                                if selected {
                                    Capsule().fill(Theme.accent).matchedGeometryEffect(id: "lang", in: lang)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line))
            .padding(.top, 14)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7).delay(0.15)) { shown = true }
        }
    }

    private func choose(_ language: AppLanguage) {
        model.prefs.language = language
    }
}

// MARK: - 2. How it works

private struct HowItWorksPage: View {
    private var steps: [(String, String, String)] {
        [
            ("sdcard.fill", L("Kaart erin", "Insert a card"),
             L("Backer herkent je kaart en vindt foto's, video's en camera-info vanzelf.",
               "Backer recognises your card and finds photos, videos and camera info by itself.")),
            ("character.cursor.ibeam", L("Geef de shoot een naam", "Name the shoot"),
             L("Dat is het enige wat je typt. De mappen maakt Backer.", "That's all you type. Backer makes the folders.")),
            ("checkmark.shield.fill", L("Kopiëren en controleren", "Copy and verify"),
             L("Elk bestand wordt teruggelezen en vergeleken met SHA-256. Onderbroken? Je gaat gewoon verder.",
               "Every file is read back and compared with SHA-256. Interrupted? Just pick up where you left off.")),
            ("eject.fill", L("Opruimen", "Clean up"),
             L("Pas als alles klopt mag de kaart leeg en eruit. Ook de camera-database wordt bijgewerkt.",
               "Only when everything matches can the card be emptied and ejected. The camera database is updated too.")),
        ]
    }

    var body: some View {
        PageScaffold(symbol: nil,
                     title: L("Zo werkt Backer", "How Backer works"),
                     subtitle: L("Vier stappen, waarvan je er drie niet hoeft te doen.", "Four steps, three of which you don't have to do.")) {
            VStack(spacing: 10) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 16) {
                        ZStack {
                            Circle().fill(Theme.highlight)
                            Image(systemName: step.0).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.forest)
                        }
                        .frame(width: 38, height: 38)
                        .overlay(alignment: .topTrailing) {
                            Text("\(i + 1)")
                                .font(BrandFont.mono(10, .medium))
                                .foregroundStyle(Theme.onAccent)
                                .frame(width: 16, height: 16)
                                .background(Theme.accent, in: Circle())
                                .offset(x: 4, y: -4)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(step.1).font(BrandFont.display(16, .bold))
                            Text(step.2).font(.system(size: 13)).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(Theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .stagger(i)
                }
            }
        }
    }
}

// MARK: - 3. SSD

private struct DrivePage: View {
    @Bindable var model: AppModel
    @State private var error: String?

    private var candidates: [MountedVolume] {
        model.volumes.filter { $0.recognition == .other || $0.drive != nil }
    }

    var body: some View {
        PageScaffold(symbol: "externaldrive.fill",
                     title: L("Waar gaan je shoots naartoe?", "Where do your shoots go?"),
                     subtitle: L("Koppel je SSD. Backer geeft hem een onzichtbaar label, zodat hij hem altijd herkent.",
                                 "Link your SSD. Backer gives it an invisible label so it always recognises it.")) {
            VStack(spacing: 10) {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { i, volume in
                    let linked = volume.drive != nil
                    VolumeRow(symbol: "externaldrive", title: volume.drive?.name ?? volume.info.name,
                              detail: L("\(Format.bytes(volume.info.available)) vrij van \(Format.bytes(volume.info.capacity))",
                                        "\(Format.bytes(volume.info.available)) free of \(Format.bytes(volume.info.capacity))"),
                              linked: linked) {
                        if linked {
                            Text(L("Gekoppeld", "Linked")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.verified)
                        } else {
                            Button(L("Gebruik deze", "Use this one")) { withAnimation { model.rememberDrive(volume) } }
                                .buttonStyle(BrandButtonStyle()).frame(width: 130)
                        }
                    }
                    .stagger(i)
                }
                ForEach(model.prefs.drives.filter { d in !candidates.contains { $0.drive?.id == d.id } }) { drive in
                    VolumeRow(symbol: "externaldrive", title: drive.name,
                              detail: L("Gekoppeld · nu niet aangesloten", "Linked · not connected now"), linked: true) { EmptyView() }
                }
                if candidates.isEmpty {
                    WaitingView(symbol: "externaldrive", text: L("Sluit je SSD aan…", "Connect your SSD…"))
                }
                HStack {
                    Button { pickFolder() } label: {
                        Label(L("Of kies een specifieke map op je SSD…", "Or choose a specific folder on your SSD…"), systemImage: "folder")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.muted)
                    Spacer()
                }
                .padding(.top, 4)
                if let error { Text(error).font(.system(size: 12)).foregroundStyle(Theme.fault) }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: candidates.map(\.id))
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.message = L("Kies de map op je SSD waar Backer de shoots neerzet", "Choose the folder on your SSD where Backer puts your shoots")
        panel.prompt = L("Kies map", "Choose folder")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.rememberDrive(folder: url, name: "")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 4. Card

private struct CardPage: View {
    @Bindable var model: AppModel
    @State private var names: [String: String] = [:]

    private var candidates: [MountedVolume] {
        model.volumes.filter {
            switch $0.recognition {
            case .card, .newCard, .formattedCard: return true
            default: return false
            }
        }
    }

    var body: some View {
        PageScaffold(symbol: "sdcard.fill",
                     title: L("Stel je kaarten voor", "Introduce your cards"),
                     subtitle: L("Steek een kaart in en geef hem een naam. Backer herkent hem daarna, ook na formatteren in de camera.",
                                 "Insert a card and give it a name. Backer recognises it from then on, even after formatting in camera.")) {
            VStack(spacing: 10) {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { i, volume in
                    row(volume).stagger(i)
                }
                ForEach(model.prefs.cards.filter { c in !candidates.contains { $0.card?.id == c.id } }) { card in
                    VolumeRow(symbol: "sdcard", title: card.name,
                              detail: L("Gekoppeld · nu niet aangesloten", "Linked · not connected now"), linked: true) { EmptyView() }
                }
                WaitingView(symbol: "sdcard",
                            text: candidates.isEmpty
                                ? L("Steek een kaart in…", "Insert a card…")
                                : L("Nog een kaart? Steek hem er gewoon bij in.", "Another card? Just insert it too."))
                if let message = model.statusMessage {
                    Text(message).font(.system(size: 12)).foregroundStyle(Theme.caution)
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: candidates.map(\.id))
        }
    }

    @ViewBuilder
    private func row(_ volume: MountedVolume) -> some View {
        switch volume.recognition {
        case .card(let card):
            VolumeRow(symbol: "sdcard", title: card.name,
                      detail: "\(Format.bytes(volume.info.capacity)) · \(volume.info.format)", linked: true) {
                Text(L("Gekoppeld", "Linked")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.verified)
            }
        case .formattedCard(let card):
            VolumeRow(symbol: "sdcard", title: L("Is dit \"\(card.name)\"?", "Is this \"\(card.name)\"?"),
                      detail: L("Lijkt geformatteerd in de camera", "Looks formatted in camera"), linked: false) {
                Button(L("Ja, koppel", "Yes, link")) { withAnimation { model.relabelCard(volume, as: card) } }
                    .buttonStyle(BrandButtonStyle()).frame(width: 110)
            }
        default:
            VolumeRow(symbol: "sdcard", title: volume.info.name,
                      detail: "\(Format.bytes(volume.info.capacity)) · \(volume.info.format)", linked: false) {
                HStack(spacing: 8) {
                    TextField(L("Naam, bijv. A7IV-01", "Name, e.g. A7IV-01"), text: binding(for: volume))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 170)
                        .onSubmit { remember(volume) }
                    Button(L("Onthoud", "Remember")) { remember(volume) }
                        .buttonStyle(BrandButtonStyle()).frame(width: 100)
                }
            }
        }
    }

    private func binding(for volume: MountedVolume) -> Binding<String> {
        Binding(get: { names[volume.id] ?? "" }, set: { names[volume.id] = $0 })
    }

    private func remember(_ volume: MountedVolume) {
        withAnimation { model.rememberCard(volume, name: names[volume.id] ?? "") }
    }
}

// MARK: - 5. Structure

private struct StructurePage: View {
    @Bindable var model: AppModel
    @Namespace private var choice

    private let presets = ["{YYYY}/{MM}/{DD} {shoot}", "{YYYY}/{YYYY}-{MM}-{DD} {shoot}", "{YYYY}/{MMMM}/{DD} {shoot}"]

    private var crumbs: [String] {
        let ctx = PathTemplate.Context(date: Date(), shoot: L("Bruiloft Anna & Tom", "Wedding Anna & Tom"),
                                       card: "A7IV-01", camera: "ILCE-7M4", locale: Localization.shared.locale)
        var parts: [String] = []
        let base = model.prefs.drives.first?.baseFolder ?? ""
        parts.append(model.prefs.drives.first?.name ?? "SSD")
        if !base.isEmpty { parts += base.split(separator: "/").map(String.init) }
        parts += model.prefs.template.components(for: ctx)
        if model.prefs.layout.splitByKind { parts.append(model.prefs.layout.photoFolderName) }
        return parts
    }

    var body: some View {
        PageScaffold(symbol: "folder.fill",
                     title: L("Jouw mappenstructuur", "Your folder structure"),
                     subtitle: L("Kies hoe elke shoot op je SSD landt. Je kunt dit later altijd tot in detail aanpassen.",
                                 "Choose how each shoot lands on your SSD. You can fine-tune it any time later.")) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    ForEach(Array(presets.enumerated()), id: \.offset) { i, preset in
                        presetCard(preset).stagger(i)
                    }
                }

                // Live preview as breadcrumbs.
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Zo ziet dat eruit", "This is what it looks like"))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                    FlowCrumbs(items: crumbs)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                .stagger(3)

                Toggle(L("Foto's en video's in aparte mappen", "Photos and videos in separate folders"),
                       isOn: $model.prefs.layout.splitByKind.animation(.spring))
                    .toggleStyle(.switch)
                    .stagger(4)
            }
        }
    }

    private func presetCard(_ preset: String) -> some View {
        let selected = model.prefs.template.pattern == preset
        let example = PathTemplate(pattern: preset).components(for: .init(date: Date(), shoot: "Shoot", locale: Localization.shared.locale))
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { model.prefs.template.pattern = preset }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(example.enumerated()), id: \.offset) { depth, part in
                    HStack(spacing: 5) {
                        Image(systemName: depth == example.count - 1 ? "folder.fill" : "folder")
                            .font(.system(size: 10))
                            .foregroundStyle(depth == example.count - 1 ? Theme.text : Theme.muted)
                        Text(part).font(BrandFont.mono(11)).lineLimit(1)
                    }
                    .padding(.leading, CGFloat(depth) * 10)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 2)
                        .matchedGeometryEffect(id: "preset", in: choice)
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line)
                }
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.accent)
                        .padding(8)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Folder path as chips that animate in and out as the template changes.
private struct FlowCrumbs: View {
    var items: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.element) { i, item in
                if i > 0 {
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.muted)
                }
                HStack(spacing: 4) {
                    Image(systemName: i == 0 ? "externaldrive.fill" : "folder.fill").font(.system(size: 10))
                    Text(item).font(BrandFont.mono(11)).lineLimit(1)
                }
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(i == items.count - 1 ? Theme.highlight.opacity(0.5) : Theme.background,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: items)
    }
}

// MARK: - 6. Done

private struct DonePage: View {
    @Bindable var model: AppModel
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var shown = false

    var body: some View {
        HStack(alignment: .center, spacing: 40) {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Klaar voor je\neerste shoot.", "Ready for your\nfirst shoot."))
                    .font(BrandFont.display(40, .heavy))
                    .tracking(-1.6)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("Backer woont in je menubalk. Steek een kaart in en hij meldt zich vanzelf.",
                       "Backer lives in your menu bar. Insert a card and it shows up by itself."))
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 10) {
                    Toggle(L("Open Backer bij inloggen", "Open Backer at login"), isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { LoginItem.set(launchAtLogin) }
                    Toggle(L("Meldingen tonen", "Show notifications"), isOn: $model.prefs.notifications)
                        .onChange(of: model.prefs.notifications) { model.notifier.isEnabled = model.prefs.notifications }
                    Toggle(L("Venster openen als kaart en SSD klaarstaan", "Open the window when card and SSD are ready"),
                           isOn: $model.prefs.autoOpen)
                }
                .toggleStyle(.switch)
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                .padding(.top, 6)

                HStack(spacing: 14) {
                    summary("sdcard.fill", model.prefs.cards.count, L("kaarten", "cards"))
                    summary("externaldrive.fill", model.prefs.drives.count, "SSDs")
                }
                .padding(.top, 4)
            }
            .opacity(shown ? 1 : 0)
            .offset(x: shown ? 0 : -20)

            ZStack {
                ForEach(0..<3) { ring in
                    Circle()
                        .stroke(Theme.highlight.opacity(0.5 - Double(ring) * 0.15), lineWidth: 1.5)
                        .frame(width: 150 + CGFloat(ring) * 50, height: 150 + CGFloat(ring) * 50)
                        .scaleEffect(shown ? 1 : 0.4)
                        .opacity(shown ? 1 : 0)
                        .animation(.spring(response: 0.9, dampingFraction: 0.6).delay(0.25 + Double(ring) * 0.12), value: shown)
                }
                Circle().fill(Theme.highlight.opacity(0.25)).frame(width: 150, height: 150)
                AnimatedMark(size: 86, loop: false, landed: Theme.verified)
            }
            .frame(width: 260, height: 260)
        }
        .padding(.horizontal, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(0.05)) { shown = true }
        }
    }

    private func summary(_ symbol: String, _ count: Int, _ label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(count > 0 ? Theme.verified : Theme.muted)
            Text("\(count)").font(BrandFont.mono(13, .medium))
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
    }
}
