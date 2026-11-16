import AppKit
import BackerCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var tab = Tab.media

    enum Tab: String, CaseIterable, Identifiable {
        case media = "Media", structure = "Structuur", general = "Algemeen", about = "Over"
        var id: String { rawValue }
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
                    Label(t.rawValue, systemImage: t.symbol)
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
        SectionTitle(title: "Kaarten", subtitle: "Backer zet een verborgen, versleuteld label op elke kaart die je onthoudt.")
        if model.prefs.cards.isEmpty {
            Text("Nog geen kaarten. Steek een kaart met foto's in, dan vraagt Backer of hij hem moet onthouden.")
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        ForEach($model.prefs.cards) { $card in
            CardRow(model: model, card: $card)
        }
        let unregistered = model.volumes.filter { $0.recognition == .newCard || $0.recognition == .other }
        if !unregistered.isEmpty {
            Text("Aangesloten, nog niet gekoppeld").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
            ForEach(unregistered) { v in
                HStack {
                    Image(systemName: v.recognition == .newCard ? "sdcard" : "externaldrive")
                    Text(v.info.name)
                    Text(Format.bytes(v.info.capacity)).font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Onthoud als kaart") { model.rememberCard(v, name: v.info.name) }
                    if v.recognition == .other {
                        Button("Gebruik als SSD") { model.rememberDrive(v) }
                    }
                }
                .padding(10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            }
        }

        Divider().overlay(Theme.line).padding(.vertical, 4)

        SectionTitle(title: "SSD's", subtitle: "Waar je shoots naartoe gaan. Kies een map op de schijf als basis.")
        ForEach($model.prefs.drives) { $drive in
            DriveRow(model: model, drive: $drive)
        }
        Button { addDrive() } label: { Label("SSD toevoegen…", systemImage: "plus") }
        if let error { Text(error).font(.system(size: 12)).foregroundStyle(Theme.fault) }
    }

    private func addDrive() {
        let panel = NSOpenPanel()
        panel.message = "Kies de map op je SSD waar Backer de shoots neerzet"
        panel.prompt = "Kies map"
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
                TextField("Naam", text: $card.name).textFieldStyle(.plain).font(BrandFont.display(14, .bold))
                Pill(text: Format.bytes(card.capacity), color: Theme.muted)
                if mounted != nil { Pill(text: "Aangesloten", color: Theme.verified) }
                Button { withAnimation { expanded.toggle() } } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
            }
            if expanded {
                FolderList(title: "Foto-mappen", folders: $card.photoFolders, volume: mounted?.info.url)
                FolderList(title: "Video-mappen", folders: $card.videoFolders, volume: mounted?.info.url)
                HStack {
                    Spacer()
                    Button("Vergeet deze kaart", role: .destructive) { model.forget(card: card) }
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
                Button("Kies…") { choose() }.disabled(volume == nil)
                    .help(volume == nil ? "Steek de kaart in om een map te kiezen" : "")
            }
            if folders.isEmpty {
                Text("Automatisch: Backer zoekt de hele kaart af.").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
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
                TextField("Naam", text: $drive.name).textFieldStyle(.plain).font(BrandFont.display(14, .bold))
                Pill(text: Format.bytes(drive.capacity), color: Theme.muted)
                if let m = mounted { Pill(text: "\(Format.bytes(m.info.available)) vrij", color: Theme.verified) }
            }
            HStack {
                Text("Basismap").font(.system(size: 12)).foregroundStyle(Theme.muted)
                TextField("bijv. Photos", text: $drive.baseFolder).textFieldStyle(.roundedBorder).font(BrandFont.mono(11.5))
            }
            HStack {
                Spacer()
                Button("Vergeet deze SSD", role: .destructive) { model.forget(drive: drive) }
            }
        }
    }
}

// MARK: - Structure

struct StructureSettings: View {
    @Bindable var model: AppModel

    private var preview: String {
        let ctx = PathTemplate.Context(date: Date(), shoot: "Bruiloft Anna & Tom", card: "A7IV-01", camera: "ILCE-7M4")
        var parts = [model.prefs.drives.first?.baseFolder ?? "Photos"].filter { !$0.isEmpty }
        parts.append(model.prefs.template.relativePath(for: ctx))
        if model.prefs.layout.splitByKind { parts.append(model.prefs.layout.photoFolderName) }
        if model.prefs.layout.keepCardFolders { parts.append("100MSDCF") }
        parts.append("DSC00001.ARW")
        return parts.joined(separator: " / ")
    }

    var body: some View {
        SectionTitle(title: "Mappenstructuur", subtitle: "Bepaal hoe elke shoot op je SSD terechtkomt. Gebruik / voor submappen.")
        Panel {
            TextField("Patroon", text: $model.prefs.template.pattern)
                .textFieldStyle(.plain).font(BrandFont.mono(14))
                .padding(8)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 8))
            FlowTokens { token in model.prefs.template.pattern += token }
            Divider().overlay(Theme.line)
            Text("Voorbeeld").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(preview).font(BrandFont.mono(11.5)).textSelection(.enabled)
            HStack {
                Spacer()
                Button("Standaard") { model.prefs.template.pattern = PathTemplate.defaultPattern }
            }
        }

        Panel {
            Toggle("Foto's en video's in aparte mappen", isOn: $model.prefs.layout.splitByKind)
            if model.prefs.layout.splitByKind {
                HStack {
                    TextField("Foto's", text: $model.prefs.layout.photoFolderName).textFieldStyle(.roundedBorder)
                    TextField("Video's", text: $model.prefs.layout.videoFolderName).textFieldStyle(.roundedBorder)
                }
            }
            Toggle("Mappen van de kaart behouden (bijv. 100MSDCF)", isOn: $model.prefs.layout.keepCardFolders)
            Picker("Datum in de mapnaam", selection: $model.prefs.dateSource) {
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
                        .help(t.label)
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

    var body: some View {
        SectionTitle(title: "Algemeen")
        Panel {
            Toggle("Open Backer bij inloggen", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { LoginItem.set(launchAtLogin) }
            Toggle("Meldingen tonen", isOn: $model.prefs.notifications)
                .onChange(of: model.prefs.notifications) { model.notifier.isEnabled = model.prefs.notifications }
            Toggle("Venster automatisch openen als kaart en SSD klaarstaan", isOn: $model.prefs.autoOpen)
            Stepper("Automatisch sluiten na \(model.prefs.autoCloseSeconds) seconden zonder interactie",
                    value: $model.prefs.autoCloseSeconds, in: 3...30)
                .disabled(!model.prefs.autoOpen)
        }
        Panel {
            Text("Onderbroken kopieën").font(.system(size: 12, weight: .semibold))
            let jobs = model.resumable
            if jobs.isEmpty {
                Text("Geen.").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            ForEach(jobs) { job in
                HStack {
                    Text(job.shoot)
                    Text("\(job.verifiedCount)/\(job.totalFiles)").font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Weggooien") { model.discard(job) }
                }
            }
            Button("Toon logboek in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([AppPaths.jobs])
            }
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
            Text("Versie \(version)").font(BrandFont.mono(12)).foregroundStyle(Theme.muted)
            Text("Backer kopieert je kaarten naar je SSD, controleert elk bestand met SHA-256 en ruimt de kaart pas op als alles klopt. Alles draait lokaal op je Mac.")
                .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Link("GitHub", destination: URL(string: "https://github.com/dylan-dingjan/backer")!)
                Text("·").foregroundStyle(Theme.muted)
                Link("Licentie (PolyForm Shield 1.0.0)", destination: URL(string: "https://polyformproject.org/licenses/shield/1.0.0")!)
            }
            .font(.system(size: 12))
        }
    }
}
