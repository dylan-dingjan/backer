import BackerCore
import SwiftUI

struct PopoverRoot: View {
    @Bindable var model: AppModel
    var onSettings: () -> Void
    var onMinimise: () -> Void
    var onInteraction: () -> Void
    var onHover: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let session = model.session {
                SessionView(model: model, session: session, onMinimise: onMinimise)
                    .transition(.opacity)
            } else if let wipe = model.wipe {
                WipeView(model: model, request: wipe)
                    .transition(.opacity)
            } else {
                CompactView(model: model, onInteraction: onInteraction)
                    .transition(.opacity)
            }
        }
        .padding(14)
        .frame(width: model.session == nil && model.wipe == nil ? 340 : 400)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .animation(.snappy(duration: 0.25), value: model.session?.id)
        .animation(.snappy(duration: 0.25), value: model.wipe?.volumeID)
        .onHover(perform: onHover)
        .simultaneousGesture(TapGesture().onEnded { onInteraction() })
    }

    private var header: some View {
        HStack(spacing: 6) {
            Wordmark(size: 17)
            Spacer()
            if model.session != nil {
                IconButton(symbol: "minus", help: L("Minimaliseer (de kopie loopt door)", "Minimise (the copy keeps running)"), action: onMinimise)
            }
            IconButton(symbol: "gearshape", help: L("Instellingen", "Settings"), action: onSettings)
        }
    }
}

// MARK: - Compact view: card + drive + shoot name

struct CompactView: View {
    @Bindable var model: AppModel
    var onInteraction: () -> Void
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.resumable) { job in
                ResumeBanner(model: model, job: job)
            }
            ForEach(model.pendingVolumes) { volume in
                PendingVolumeView(model: model, volume: volume)
            }
            if let msg = model.statusMessage {
                Text(msg).font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
            }

            if let card = model.activeCard {
                cardPanel(card)
                drivePanel
                if model.activeDrive != nil, let (scan, _) = model.activeScanResult, !scan.isEmpty {
                    shootField
                }
            } else if model.pendingVolumes.isEmpty {
                emptyState
            }
        }
    }

    // MARK: Card

    @ViewBuilder
    private func cardPanel(_ card: MountedVolume) -> some View {
        Panel {
            HStack(spacing: 8) {
                Image(systemName: "sdcard.fill").foregroundStyle(Theme.muted)
                if model.cards.count > 1 {
                    Picker("", selection: Binding(get: { model.selectedCardID ?? card.id }, set: { model.selectedCardID = $0 })) {
                        ForEach(model.cards) { Text($0.card?.name ?? $0.info.name).tag($0.id) }
                    }
                    .labelsHidden().fixedSize()
                } else {
                    Text(card.card?.name ?? card.info.name).font(BrandFont.display(15, .bold))
                }
                Spacer()
                Pill(text: Format.bytes(card.info.capacity), color: Theme.muted)
            }

            switch model.activeScan {
            case .scanning, .none:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Kaart scannen…", "Scanning card…")).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            case .failed(let msg):
                Text(L("Scannen mislukt: ", "Scan failed: ") + msg).font(.system(size: 12)).foregroundStyle(Theme.fault).fixedSize(horizontal: false, vertical: true)
            case .done(let scan, let camera):
                if scan.isEmpty {
                    Text(L("Geen foto's of video's gevonden.", "No photos or videos found.")).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    ScanSummary(scan: scan, camera: camera)
                }
                if model.canWipe {
                    Divider().overlay(Theme.line)
                    Button { model.requestWipe() } label: {
                        Label(L("Alleen leegmaken…", "Empty only…"), systemImage: "trash")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.fault)
                    }
                    .buttonStyle(.plain)
                    .help(L("Verwijder alle foto's en video's van deze kaart zonder ze te kopiëren",
                            "Remove all photos and videos from this card without copying them"))
                }
            }
        }
    }

    // MARK: Drive

    @ViewBuilder
    private var drivePanel: some View {
        if let drive = model.activeDrive {
            Panel {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.fill").foregroundStyle(Theme.muted)
                    if model.drives.count > 1 {
                        Picker("", selection: Binding(get: { model.activeDrive?.drive?.id }, set: { model.selectedDriveID = $0 })) {
                            ForEach(model.drives) { Text($0.drive?.name ?? $0.info.name).tag($0.drive?.id) }
                        }
                        .labelsHidden().fixedSize()
                    } else {
                        Text(drive.drive?.name ?? drive.info.name).font(BrandFont.display(15, .bold))
                    }
                    Spacer()
                    Pill(text: L("\(Format.bytes(drive.info.available)) vrij", "\(Format.bytes(drive.info.available)) free"), color: model.hasEnoughSpace ? Theme.muted : Theme.fault)
                }
                Text(model.destinationFolder())
                    .font(BrandFont.mono(10.5))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                    .truncationMode(.head)
                if !model.hasEnoughSpace {
                    Text(L("Niet genoeg ruimte op deze SSD.", "Not enough space on this SSD.")).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.fault)
                }
            }
        } else {
            Panel {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.questionmark").foregroundStyle(Theme.caution)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Geen SSD herkend", "No SSD recognised")).font(BrandFont.display(14, .bold))
                        Text(L("Sluit je SSD aan, of voeg er een toe in Instellingen.", "Connect your SSD, or add one in Settings."))
                            .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: Shoot name + start

    private var shootField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Hoe heet deze shoot?", "What's this shoot called?")).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            TextField(L("Bijv. Bruiloft Anna & Tom", "E.g. Wedding Anna & Tom"), text: $model.shootName)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(nameFocused ? Theme.accent.opacity(0.6) : Theme.line))
                .focused($nameFocused)
                .onSubmit { if model.canStart { model.startCopy() } }
                .onChange(of: model.shootName) { onInteraction() }

            if !model.prefs.recentShootNames.isEmpty && model.shootName.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.prefs.recentShootNames.prefix(4), id: \.self) { name in
                            Button { model.shootName = name } label: { Pill(text: name, color: Theme.muted) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }

            Button {
                model.startCopy()
            } label: {
                Label(L("Start kopiëren", "Start copying"), systemImage: "arrow.down.to.line")
            }
            .buttonStyle(BrandButtonStyle())
            .disabled(!model.canStart)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            BackerMark(chevron: Theme.muted, block: Theme.muted.opacity(0.6), size: 44)
                .opacity(0.6)
            Text(L("Steek een kaart in", "Insert a card")).font(BrandFont.display(16, .bold))
            Text(model.drives.isEmpty
                 ? L("Voeg eerst je SSD toe in Instellingen.", "Add your SSD in Settings first.")
                 : L("\(model.drives.first?.drive?.name ?? "Je SSD") staat klaar.", "\(model.drives.first?.drive?.name ?? "Your SSD") is ready."))
                .font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }
}

// MARK: - Scan summary with camera info

struct ScanSummary: View {
    var scan: ScanResult
    var camera: CameraSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 14) {
                stat("\(scan.photos.count)", L("foto's", "photos"))
                stat("\(scan.videos.count)", L("video's", "videos"))
                stat(Format.bytes(scan.totalBytes), L("totaal", "total"))
            }
            if !scan.formats.isEmpty {
                Text(scan.formats.prefix(4).map { "\($0.0) \($0.1)" }.joined(separator: " · "))
                    .font(BrandFont.mono(10.5)).foregroundStyle(Theme.muted)
            }
            Divider().overlay(Theme.line)
            if let c = camera.cameras.first {
                MetaRow(symbol: "camera", text: camera.cameras.count > 1 ? "\(c) +\(camera.cameras.count - 1)" : c)
            }
            if let lens = camera.lenses.first {
                MetaRow(symbol: "camera.aperture", text: camera.lenses.count > 1 ? "\(lens) +\(camera.lenses.count - 1)" : lens)
            }
            if let artist = camera.artists.first { MetaRow(symbol: "person", text: artist) }
            if let copyright = camera.copyrights.first { MetaRow(symbol: "c.circle", text: copyright) }
            if let range = Format.dateRange(captureRange) { MetaRow(symbol: "calendar", text: range) }
            ForEach(scan.locations, id: \.self) { loc in
                MetaRow(symbol: loc.kind == .video ? "film" : "photo",
                        text: "\(loc.commonParent.isEmpty ? "/" : loc.commonParent)\(loc.folderCount > 1 ? L(" · \(loc.folderCount) mappen", " · \(loc.folderCount) folders") : "")")
            }
        }
    }

    /// EXIF capture dates when available, file dates otherwise.
    private var captureRange: ClosedRange<Date>? {
        if let a = camera.firstCapture, let b = camera.lastCapture { return a...b }
        return scan.dateRange
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(BrandFont.mono(16, .medium)).foregroundStyle(Theme.text)
            Text(label).font(.system(size: 10.5)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - Unknown / formatted volumes

struct PendingVolumeView: View {
    var model: AppModel
    var volume: MountedVolume
    @State private var name = ""

    var body: some View {
        Panel {
            switch volume.recognition {
            case .newCard:
                Label(L("Nieuwe kaart: ", "New card: ") + volume.info.name, systemImage: "sdcard")
                    .font(BrandFont.display(14, .bold))
                Text("\(Format.bytes(volume.info.capacity)) · \(volume.info.format). " + L("Geef hem een naam zodat Backer hem herkent.", "Give it a name so Backer recognises it."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField(L("Naam, bijv. A7IV-01", "Name, e.g. A7IV-01"), text: $name).textFieldStyle(.roundedBorder)
                    Button(L("Onthoud", "Remember")) { model.rememberCard(volume, name: name) }
                        .buttonStyle(BrandButtonStyle()).frame(width: 90)
                }
            case .formattedCard(let card):
                Label(L("Is dit \"\(card.name)\"?", "Is this \"\(card.name)\"?"), systemImage: "sdcard")
                    .font(BrandFont.display(14, .bold))
                Text(L("Deze kaart lijkt in de camera geformatteerd. Daarbij is het Backer-label verdwenen.", "This card looks formatted in camera, which removed its Backer label."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(L("Ja, koppel opnieuw", "Yes, link again")) { model.relabelCard(volume, as: card) }.buttonStyle(BrandButtonStyle())
                    Button(L("Nee, nieuwe kaart", "No, new card")) { model.rememberCard(volume, name: volume.info.name) }
                        .buttonStyle(BrandButtonStyle(kind: .secondary))
                }
            case .formattedDrive(let drive):
                Label(L("Is dit SSD \"\(drive.name)\"?", "Is this SSD \"\(drive.name)\"?"), systemImage: "externaldrive")
                    .font(BrandFont.display(14, .bold))
                Text(L("Het Backer-label ontbreekt op deze schijf.", "This drive is missing its Backer label.")).font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Button(L("Ja, koppel opnieuw", "Yes, link again")) { model.relabelDrive(volume, as: drive) }.buttonStyle(BrandButtonStyle())
            default:
                EmptyView()
            }
        }
    }
}

struct ResumeBanner: View {
    var model: AppModel
    var job: CopyJob

    private var ready: Bool { model.resumableNow.contains { $0.id == job.id } }

    var body: some View {
        Panel {
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(Theme.caution)
                Text(L("Onderbroken: ", "Interrupted: ") + job.shoot).font(BrandFont.display(14, .bold)).lineLimit(1)
            }
            ProgressBar(value: job.fractionDone, color: Theme.caution, height: 4)
            Text(ready
                 ? L("\(job.verifiedCount) / \(job.totalFiles) geverifieerd. Kaart en SSD zijn aangesloten.",
                     "\(job.verifiedCount) / \(job.totalFiles) verified. Card and SSD are connected.")
                 : L("Wacht op kaart \"\(job.cardName)\" en SSD \"\(job.driveName)\".",
                     "Waiting for card \"\(job.cardName)\" and SSD \"\(job.driveName)\"."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("Hervatten", "Resume")) { model.resume(job) }
                    .buttonStyle(BrandButtonStyle()).disabled(!ready || model.session != nil)
                Button(L("Weggooien", "Discard")) { model.discard(job) }
                    .buttonStyle(BrandButtonStyle(kind: .secondary))
            }
        }
    }
}

// MARK: - Empty a card without copying

struct WipeView: View {
    var model: AppModel
    var request: WipeRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Kaart leegmaken", "Empty card")).font(BrandFont.display(20, .heavy)).tracking(-0.6)
                Label(request.cardName, systemImage: "sdcard")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.muted)
            }
            switch request.phase {
            case .confirm: confirm
            case .wiping:
                Panel {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(L("Kaart leegmaken…", "Emptying card…")).font(.system(size: 13))
                    }
                }
            case .done(let deleted, let skipped, let ejected, let database):
                done(deleted, skipped, ejected, database)
            }
        }
    }

    private var confirm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Panel {
                Label(L("Niet gekopieerd", "Not copied"), systemImage: "exclamationmark.triangle.fill")
                    .font(BrandFont.display(15, .bold)).foregroundStyle(Theme.fault)
                Text(L("Alle \(request.photos) foto's en \(request.videos) video's (\(Format.bytes(request.bytes))) worden van deze kaart verwijderd, zonder dat Backer ze eerst kopieert. Dit kan niet ongedaan worden gemaakt.",
                       "All \(request.photos) photos and \(request.videos) videos (\(Format.bytes(request.bytes))) will be removed from this card without Backer copying them first. This can't be undone."))
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                Text(L("De camera-database wordt bijgewerkt en de kaart daarna uitgeworpen.",
                       "The camera database is updated and the card is ejected afterwards."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            TypeToConfirm(actionTitle: L("Leegmaken en uitwerpen", "Empty and eject"),
                          onConfirm: { model.performWipe() },
                          onCancel: { model.cancelWipe() })
        }
    }

    private func done(_ deleted: Int, _ skipped: Int, _ ejected: Bool, _ database: CameraDatabase.Result) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Panel {
                HStack(spacing: 10) {
                    Image(systemName: "eject.circle.fill").font(.system(size: 26)).foregroundStyle(Theme.verified)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("Kaart is leeg.", "Card is empty.")).font(BrandFont.display(17, .heavy))
                        Text(L("\(Format.files(deleted)) verwijderd\(ejected ? " · kaart uitgeworpen" : "")",
                               "\(Format.files(deleted)) removed\(ejected ? " · card ejected" : "")"))
                            .font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    }
                }
                if skipped > 0 {
                    Text(L("\(skipped) bestanden zijn overgeslagen omdat ze sinds het scannen veranderd zijn of niet te verwijderen waren.",
                           "\(skipped) files were skipped because they changed since the scan or couldn't be removed."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
                }
                if !ejected {
                    Text(L("Uitwerpen lukte niet. Misschien gebruikt een andere app de kaart.", "Couldn't eject. Another app may be using the card."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
                }
                if database.imageDatabaseReset {
                    Text(L("Je camera bouwt de beelddatabase opnieuw op bij het insteken. Kies OK als hij daarom vraagt.",
                           "Your camera rebuilds its image database when the card goes in. Choose OK if it asks."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(L("Klaar", "Done")) { model.closeWipe() }.buttonStyle(BrandButtonStyle())
        }
    }
}
