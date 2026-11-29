import AppKit
import BackerCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var tab = Tab.media

    enum Tab: String, CaseIterable, Identifiable {
        case media, structure, general, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .media: "Media"
            case .structure: L("Structuur", "Structure")
            case .general: L("Algemeen", "General")
            case .about: L("Over", "About")
            }
        }
        var symbol: String {
            switch self {
            case .media: "sdcard"
            case .structure: "folder"
            case .general: "gearshape"
            case .about: "info.circle"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().overlay(Theme.line)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch tab {
                    case .media: MediaSettings(model: model)
                    case .structure: StructureSettings(model: model)
                    case .general: GeneralSettings(model: model)
                    case .about: AboutView()
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 720, height: 540)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Wordmark(size: 20).padding(.bottom, 18).padding(.leading, 6)
            ForEach(Tab.allCases) { t in
                Button { tab = t } label: {
                    Label(t.title, systemImage: t.symbol)
                        .font(.system(size: 13, weight: tab == t ? .semibold : .regular))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .foregroundStyle(tab == t ? Theme.onAccent : Theme.text)
                        .background(tab == t ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("Offload with certainty.").font(BrandFont.display(11, .semibold)).foregroundStyle(Theme.muted)
                .padding(.leading, 6)
        }
        .padding(16)
        .frame(width: 190)
        .background(Theme.surface.opacity(0.5))
    }
}

struct SectionTitle: View {
    var title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(BrandFont.display(20, .heavy)).tracking(-0.5)
            if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted) }
        }
    }
}

// MARK: - Media

struct MediaSettings: View {
    @Bindable var model: AppModel
    @State private var error: String?

    var body: some View {
        SectionTitle(title: L("Kaarten", "Cards"), subtitle: L("Backer zet een verborgen, versleuteld label op elke kaart die je onthoudt.", "Backer puts a hidden, encrypted label on every card you remember."))
        if model.prefs.cards.isEmpty {
            Text(L("Nog geen kaarten. Steek een kaart met foto's in, dan vraagt Backer of hij hem moet onthouden.", "No cards yet. Insert a card with photos and Backer asks whether to remember it."))
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        ForEach($model.prefs.cards) { $card in
            CardRow(model: model, card: $card)
        }
        let unregistered = model.volumes.filter { $0.recognition == .newCard || $0.recognition == .other }
        if !unregistered.isEmpty {
            Text(L("Aangesloten, nog niet gekoppeld", "Connected, not linked yet")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
            ForEach(unregistered) { v in
                HStack {
                    Image(systemName: v.recognition == .newCard ? "sdcard" : "externaldrive")
                    Text(v.info.name)
                    Text(Format.bytes(v.info.capacity)).font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    Spacer()
                    Button(L("Onthoud als kaart", "Remember as card")) { model.rememberCard(v, name: v.info.name) }
                    if v.recognition == .other {
                        Button(L("Gebruik als SSD", "Use as SSD")) { model.rememberDrive(v) }
                    }
                }
                .padding(10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            }
        }

        Divider().overlay(Theme.line).padding(.vertical, 4)

        SectionTitle(title: "SSDs", subtitle: L("Waar je shoots naartoe gaan. Kies een map op de schijf als basis.", "Where your shoots go. Pick a folder on the drive as the base."))
        ForEach($model.prefs.drives) { $drive in
            DriveRow(model: model, drive: $drive)
        }
        Button { addDrive() } label: { Label(L("SSD toevoegen…", "Add SSD…"), systemImage: "plus") }
        if let error { Text(error).font(.system(size: 12)).foregroundStyle(Theme.fault) }
    }

    private func addDrive() {
        let panel = NSOpenPanel()
        panel.message = L("Kies de map op je SSD waar Backer de shoots neerzet", "Choose the folder on your SSD where Backer puts your shoots")
        panel.prompt = L("Kies map", "Choose folder")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.rememberDrive(folder: url, name: "")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct CardRow: View {
    var model: AppModel
    @Binding var card: KnownCard
    @State private var expanded = false

    private var mounted: MountedVolume? { model.volumes.first { $0.card?.id == card.id } }

    var body: some View {
        Panel {
            HStack {
                Image(systemName: "sdcard.fill").foregroundStyle(Theme.muted)
                TextField(L("Naam", "Name"), text: $card.name).textFieldStyle(.plain).font(BrandFont.display(14, .bold))
                Pill(text: Format.bytes(card.capacity), color: Theme.muted)
                if mounted != nil { Pill(text: L("Aangesloten", "Connected"), color: Theme.verified) }
                Button { withAnimation { expanded.toggle() } } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
            }
            if expanded {
                FolderList(title: L("Foto-mappen", "Photo folders"), folders: $card.photoFolders, volume: mounted?.info.url)
                FolderList(title: L("Video-mappen", "Video folders"), folders: $card.videoFolders, volume: mounted?.info.url)
                HStack {
                    Spacer()
                    Button(L("Vergeet deze kaart", "Forget this card"), role: .destructive) { model.forget(card: card) }
                }
            }
        }
        .onChange(of: card) { model.rescanActiveCard() }
    }
}

/// Folders on a card, relative to its root. Empty means Backer looks everywhere.
struct FolderList: View {
    var title: String
    @Binding var folders: [String]
    var volume: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(L("Kies…", "Choose…")) { choose() }.disabled(volume == nil)
                    .help(volume == nil ? L("Steek de kaart in om een map te kiezen", "Insert the card to choose a folder") : "")
            }
            if folders.isEmpty {
                Text(L("Automatisch: Backer zoekt de hele kaart af.", "Automatic: Backer searches the whole card.")).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            }
            ForEach(folders, id: \.self) { f in
                HStack {
                    Text(f).font(BrandFont.mono(11.5))
                    Spacer()
                    Button { folders.removeAll { $0 == f } } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func choose() {
        guard let volume else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = volume
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let rel = MediaScanner.relativePath(of: url, in: volume)
            if !rel.isEmpty, !folders.contains(rel) { folders.append(rel) }
        }
    }
}

struct DriveRow: View {
    var model: AppModel
    @Binding var drive: KnownDrive
    private var mounted: MountedVolume? { model.volumes.first { $0.drive?.id == drive.id } }

    var body: some View {
        Panel {
            HStack {
                Image(systemName: "externaldrive.fill").foregroundStyle(Theme.muted)
                TextField(L("Naam", "Name"), text: $drive.name).textFieldStyle(.plain).font(BrandFont.display(14, .bold))
                Pill(text: Format.bytes(drive.capacity), color: Theme.muted)
                if let m = mounted { Pill(text: L("\(Format.bytes(m.info.available)) vrij", "\(Format.bytes(m.info.available)) free"), color: Theme.verified) }
            }
            HStack {
                Text(L("Basismap", "Base folder")).font(.system(size: 12)).foregroundStyle(Theme.muted)
                TextField(L("bijv. Photos", "e.g. Photos"), text: $drive.baseFolder).textFieldStyle(.roundedBorder).font(BrandFont.mono(11.5))
            }
            HStack {
                Spacer()
                Button(L("Vergeet deze SSD", "Forget this SSD"), role: .destructive) { model.forget(drive: drive) }
            }
        }
    }
}

// MARK: - Structure

struct StructureSettings: View {
    @Bindable var model: AppModel

    private var preview: String {
        let ctx = PathTemplate.Context(date: Date(), shoot: L("Bruiloft Anna & Tom", "Wedding Anna & Tom"), card: "A7IV-01",
                                      camera: "ILCE-7M4", locale: Localization.shared.locale)
        var parts = [model.prefs.drives.first?.baseFolder ?? "Photos"].filter { !$0.isEmpty }
        parts.append(model.prefs.template.relativePath(for: ctx))
        if model.prefs.layout.splitByKind { parts.append(model.prefs.layout.photoFolderName) }
        if model.prefs.layout.keepCardFolders { parts.append("100MSDCF") }
        parts.append("DSC00001.ARW")
        return parts.joined(separator: " / ")
    }

    var body: some View {
        SectionTitle(title: L("Mappenstructuur", "Folder structure"), subtitle: L("Bepaal hoe elke shoot op je SSD terechtkomt. Gebruik / voor submappen.", "Decide how each shoot lands on your SSD. Use / for subfolders."))
        Panel {
            TextField(L("Patroon", "Pattern"), text: $model.prefs.template.pattern)
                .textFieldStyle(.plain).font(BrandFont.mono(14))
                .padding(8)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 8))
            FlowTokens { token in model.prefs.template.pattern += token }
            Divider().overlay(Theme.line)
            Text(L("Voorbeeld", "Preview")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(preview).font(BrandFont.mono(11.5)).textSelection(.enabled)
            HStack {
                Spacer()
                Button(L("Standaard", "Default")) { model.prefs.template.pattern = PathTemplate.defaultPattern }
            }
        }

        Panel {
            Toggle(L("Foto's en video's in aparte mappen", "Photos and videos in separate folders"), isOn: $model.prefs.layout.splitByKind)
            if model.prefs.layout.splitByKind {
                HStack {
                    TextField(L("Foto's", "Photos"), text: $model.prefs.layout.photoFolderName).textFieldStyle(.roundedBorder)
                    TextField(L("Video's", "Videos"), text: $model.prefs.layout.videoFolderName).textFieldStyle(.roundedBorder)
                }
            }
            Toggle(L("Mappen van de kaart behouden (bijv. 100MSDCF)", "Keep the card's folders (e.g. 100MSDCF)"), isOn: $model.prefs.layout.keepCardFolders)
            Picker(L("Datum in de mapnaam", "Date in the folder name"), selection: $model.prefs.dateSource) {
                ForEach(DateSource.allCases) { Text($0.label).tag($0) }
            }
        }
    }
}

struct FlowTokens: View {
    var insert: (String) -> Void
    var body: some View {
        let rows = stride(from: 0, to: PathTemplate.tokens.count, by: 5).map {
            Array(PathTemplate.tokens[$0..<min($0 + 5, PathTemplate.tokens.count)])
        }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    ForEach(rows[i], id: \.token) { t in
                        Button { insert(t.token) } label: {
                            Text(t.token).font(BrandFont.mono(11))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Theme.highlight.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(Theme.text)
                        }
                        .buttonStyle(.plain)
                        .help(TokenLabel.text(t.token))
                    }
                }
            }
        }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @Bindable var model: AppModel
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var askRestart = false

    var body: some View {
        SectionTitle(title: L("Algemeen", "General"))
        Panel {
            HStack {
                Text(L("Taal", "Language")).font(.system(size: 13))
                Spacer()
                Picker("", selection: $model.prefs.language) {
                    ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        Panel {
            Toggle(L("Open Backer bij inloggen", "Open Backer at login"), isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { LoginItem.set(launchAtLogin) }
            Toggle(L("Meldingen tonen", "Show notifications"), isOn: $model.prefs.notifications)
                .onChange(of: model.prefs.notifications) { model.notifier.isEnabled = model.prefs.notifications }
            Toggle(L("Venster automatisch openen als kaart en SSD klaarstaan", "Open the window automatically when card and SSD are ready"),
                   isOn: $model.prefs.autoOpen)
            Stepper(L("Automatisch sluiten na \(model.prefs.autoCloseSeconds) seconden zonder interactie",
                      "Close automatically after \(model.prefs.autoCloseSeconds) seconds without interaction"),
                    value: $model.prefs.autoCloseSeconds, in: 3...30)
                .disabled(!model.prefs.autoOpen)
        }
        Panel {
            Text(L("Onderbroken kopieën", "Interrupted copies")).font(.system(size: 12, weight: .semibold))
            let jobs = model.resumable
            if jobs.isEmpty {
                Text(L("Geen.", "None.")).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            ForEach(jobs) { job in
                HStack {
                    Text(job.shoot)
                    Text("\(job.verifiedCount)/\(job.totalFiles)").font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    Spacer()
                    Button(L("Weggooien", "Discard")) { model.discard(job) }
                }
            }
            Button(L("Toon logboek in Finder", "Show log in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([AppPaths.jobs])
            }
        }
        Panel {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Onboarding", "Onboarding")).font(.system(size: 13, weight: .semibold))
                    Text(L("Loop de introductie opnieuw door, met of zonder je gekoppelde kaarten en SSD's.",
                           "Walk through the introduction again, with or without your linked cards and SSDs."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(L("Opnieuw starten…", "Restart…")) { askRestart = true }
            }
        }
        .confirmationDialog(L("Onboarding opnieuw starten", "Restart onboarding"), isPresented: $askRestart) {
            Button(L("Behoud mijn gegevens", "Keep my data")) { model.restartOnboarding(fromScratch: false) }
            Button(L("Begin vanaf nul", "Start from scratch"), role: .destructive) { model.restartOnboarding(fromScratch: true) }
            Button(L("Annuleer", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Vanaf nul vergeet Backer alle kaarten, SSD's, instellingen en de kopieergeschiedenis. Je foto's op je SSD blijven gewoon staan.",
                   "From scratch, Backer forgets every card, SSD, setting and the copy history. The photos on your SSD stay where they are."))
        }
    }
}

/// Names for the template tokens, shown as tooltips.
enum TokenLabel {
    static func text(_ token: String) -> String {
        switch token {
        case "{YYYY}": L("Jaar", "Year")
        case "{YY}": L("Jaar (kort)", "Year (short)")
        case "{MM}": L("Maand", "Month")
        case "{MMM}": L("Maand (kort)", "Month (short)")
        case "{MMMM}": L("Maandnaam", "Month name")
        case "{DD}": L("Dag", "Day")
        case "{shoot}": L("Shootnaam", "Shoot name")
        case "{card}": L("Kaart", "Card")
        case "{camera}": "Camera"
        default: token
        }
    }
}

struct AboutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BackerMark(size: 64)
            Text("backer").font(BrandFont.display(40, .heavy)).tracking(-1.6)
            Text("Offload with certainty.").font(BrandFont.display(16, .semibold)).foregroundStyle(Theme.muted)
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
            Text(L("Versie ", "Version ") + version).font(BrandFont.mono(12)).foregroundStyle(Theme.muted)
            Text(L("Backer kopieert je kaarten naar je SSD, controleert elk bestand met SHA-256 en ruimt de kaart pas op als alles klopt. Alles draait lokaal op je Mac.", "Backer copies your cards to your SSD, checks every file with SHA-256 and only cleans the card when everything matches. It all runs locally on your Mac."))
                .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Link("GitHub", destination: URL(string: "https://github.com/dylan-dingjan/backer")!)
                Text("·").foregroundStyle(Theme.muted)
                Link(L("Licentie (PolyForm Shield 1.0.0)", "License (PolyForm Shield 1.0.0)"), destination: URL(string: "https://polyformproject.org/licenses/shield/1.0.0")!)
            }
            .font(.system(size: 12))
        }
    }
}
