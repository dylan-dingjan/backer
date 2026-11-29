import AppKit
import BackerCore
import CryptoKit
import Foundation
import Observation

/// What Backer thinks a mounted volume is.
enum Recognition: Hashable {
    case card(KnownCard)
    case drive(KnownDrive)
    /// Label is gone, but capacity and name match a known card. Probably formatted in camera.
    case formattedCard(KnownCard)
    case formattedDrive(KnownDrive)
    /// Unregistered volume with camera folders on it.
    case newCard
    /// Some other external volume.
    case other
}

struct MountedVolume: Identifiable, Hashable {
    var info: VolumeInfo
    var recognition: Recognition
    var id: String { info.id }

    var card: KnownCard? { if case .card(let c) = recognition { return c }; return nil }
    var drive: KnownDrive? { if case .drive(let d) = recognition { return d }; return nil }
}

/// Emptying a card without copying it first.
struct WipeRequest: Equatable {
    enum Phase: Equatable {
        case confirm
        case wiping
        case done(deleted: Int, skipped: Int, ejected: Bool, database: CameraDatabase.Result)
    }

    var volumeID: String
    var cardURL: URL
    var cardName: String
    var files: [MediaFile]
    var photos: Int
    var videos: Int
    var bytes: Int64
    var phase: Phase = .confirm
}

enum ScanState {
    case scanning
    case done(ScanResult, CameraSummary)
    case failed(String)
}

/// A copy that's running or has just finished.
@Observable
final class CopySession: Identifiable {
    enum Phase: Equatable {
        case running
        case paused
        case interrupted
        case verified
        case issues
        case confirmClean
        case cleaning
        case cleaned(deleted: Int, skipped: Int, ejected: Bool, database: CameraDatabase.Result)
    }

    let id = UUID()
    var job: CopyJob
    var phase: Phase = .running
    var progress: CopyProgress?
    var cardURL: URL
    var driveURL: URL
    var errorMessage: String?
    @ObservationIgnored var engine: CopyEngine?

    init(job: CopyJob, cardURL: URL, driveURL: URL) {
        self.job = job
        self.cardURL = cardURL
        self.driveURL = driveURL
    }

    var fraction: Double { progress?.fraction ?? job.fractionDone }
    var destinationURL: URL { driveURL.appendingPathComponent(job.destinationFolder) }
}

@MainActor
@Observable
final class AppModel {
    var prefs: Preferences {
        didSet {
            if oldValue.language != prefs.language { languageChanged() }
            PreferencesStore.save(prefs)
        }
    }
    private(set) var volumes: [MountedVolume] = []
    private(set) var scans: [String: ScanState] = [:]
    var selectedCardID: String?
    var selectedDriveID: UUID?
    var shootName = ""
    var session: CopySession?
    var wipe: WipeRequest?
    private(set) var resumable: [CopyJob] = []
    var statusMessage: String?
    /// While the onboarding is open, media is linked there: no popover, no notifications.
    var isOnboarding = false

    @ObservationIgnored let jobs = JobStore(directory: AppPaths.jobs)
    @ObservationIgnored let notifier = Notifier()
    @ObservationIgnored private let monitor = VolumeMonitor()
    @ObservationIgnored private var announced = Set<String>()
    @ObservationIgnored private var autoOpenedFor = Set<String>()

    /// Hooks for the status bar controller.
    @ObservationIgnored var onBothReady: (() -> Void)?
    @ObservationIgnored var isPopoverShown: () -> Bool = { false }
    @ObservationIgnored var onIconChange: (() -> Void)?
    /// Opens the onboarding window.
    @ObservationIgnored var onShowOnboarding: (() -> Void)?

    init() {
        prefs = PreferencesStore.load()
        Localization.shared.language = prefs.language
        selectedDriveID = prefs.lastDriveID
    }

    func start() {
        notifier.isEnabled = prefs.notifications
        notifier.setUp()
        jobs.prune(olderThan: 60 * 60 * 24 * 30)
        // Anything still "running" was cut off by a quit or crash.
        for var job in jobs.all() where job.state == .running {
            job.state = .interrupted
            jobs.save(job)
        }
        monitor.onChange = { [weak self] in self?.refreshVolumes() }
        monitor.start()
        refreshVolumes()
    }

    // MARK: - Derived

    var cards: [MountedVolume] { volumes.filter { $0.card != nil } }
    var drives: [MountedVolume] { volumes.filter { $0.drive != nil } }
    var pendingVolumes: [MountedVolume] {
        volumes.filter {
            switch $0.recognition {
            case .newCard, .formattedCard, .formattedDrive: return true
            default: return false
            }
        }
    }

    var activeCard: MountedVolume? {
        cards.first { $0.id == selectedCardID } ?? cards.first
    }

    var activeDrive: MountedVolume? {
        drives.first { $0.drive?.id == selectedDriveID } ?? drives.first
    }

    var activeScan: ScanState? { activeCard.flatMap { scans[$0.id] } }

    var activeScanResult: (ScanResult, CameraSummary)? {
        if case .done(let r, let c) = activeScan { return (r, c) }
        return nil
    }

    /// Resumable jobs whose card and drive are both connected right now.
    var resumableNow: [CopyJob] {
        resumable.filter { job in
            cards.contains { $0.card?.id == job.cardID } && drives.contains { $0.drive?.id == job.driveID }
        }
    }

    var hasEnoughSpace: Bool {
        guard let drive = activeDrive, let (scan, _) = activeScanResult else { return true }
        return drive.info.refreshed().available > scan.totalBytes
    }

    var canStart: Bool {
        session == nil && activeDrive != nil && !(activeScanResult?.0.isEmpty ?? true)
            && !shootName.trimmingCharacters(in: .whitespaces).isEmpty && hasEnoughSpace
    }

    /// The shoot folder relative to the drive root, for preview and for copying.
    func destinationFolder(shoot: String? = nil) -> String {
        guard let drive = activeDrive?.drive else { return "" }
        let scan = activeScanResult
        let date: Date
        switch prefs.dateSource {
        case .today: date = Date()
        case .capture: date = scan?.1.firstCapture ?? scan?.0.dateRange?.lowerBound ?? Date()
        }
        let name = shoot ?? shootName
        let ctx = PathTemplate.Context(
            date: date,
            shoot: name.trimmingCharacters(in: .whitespaces).isEmpty ? L("Shootnaam", "Shoot name") : name,
            card: activeCard?.card?.name ?? "",
            camera: scan?.1.primaryModel ?? "",
            locale: Localization.shared.locale
        )
        let rendered = prefs.template.relativePath(for: ctx)
        return [drive.baseFolder, rendered].filter { !$0.isEmpty }.joined(separator: "/")
    }

    // MARK: - Volumes

    func refreshVolumes() {
        let infos = VolumeMonitor.mounted()
        let key = LabelKey.key
        var result: [MountedVolume] = []

        for info in infos {
            result.append(MountedVolume(info: info, recognition: recognize(info, key: key)))
        }

        let previous = Set(volumes.map(\.id))
        volumes = result.sorted { $0.info.name < $1.info.name }

        // Forget scans of volumes that left.
        let current = Set(volumes.map(\.id))
        for id in scans.keys where !current.contains(id) { scans[id] = nil }
        announced = announced.intersection(current)
        autoOpenedFor = autoOpenedFor.intersection(current)

        for v in volumes where !previous.contains(v.id) {
            switch v.recognition {
            case .card: scan(v)
            case .drive(let d):
                announce(v.id, L("SSD \"\(d.name)\" herkend", "SSD \"\(d.name)\" recognised"),
                         L("\(Format.bytes(v.info.available)) vrij", "\(Format.bytes(v.info.available)) free"))
            case .newCard:
                announce(v.id, L("Nieuwe kaart gevonden", "New card found"),
                         L("\"\(v.info.name)\" · \(Format.bytes(v.info.capacity)). Open Backer om hem te onthouden.",
                           "\"\(v.info.name)\" · \(Format.bytes(v.info.capacity)). Open Backer to remember it."))
            case .formattedCard(let c):
                announce(v.id, L("Kaart \"\(c.name)\"?", "Card \"\(c.name)\"?"),
                         L("Deze kaart lijkt geformatteerd. Open Backer om hem opnieuw te koppelen.",
                           "This card looks formatted. Open Backer to link it again."))
            case .formattedDrive(let d):
                announce(v.id, L("SSD \"\(d.name)\"?", "SSD \"\(d.name)\"?"),
                         L("Het label ontbreekt. Open Backer om hem opnieuw te koppelen.", "Its label is missing. Open Backer to link it again."))
            case .other: break
            }
        }

        if selectedCardID.map({ id in !cards.contains { $0.id == id } }) ?? true { selectedCardID = cards.first?.id }
        // The card went away while we were asking to empty it.
        if let w = wipe, w.phase == .confirm, !current.contains(w.volumeID) { wipe = nil }
        reloadResumable()
        offerResumeIfMediaReturned(previous: previous)
        checkBothReady()
        onIconChange?()
    }

    private func recognize(_ info: VolumeInfo, key: SymmetricKey) -> Recognition {
        if let label = try? MediaLabel.read(volume: info.url, capacity: info.capacity, key: key) {
            switch label.kind {
            case .card:
                if var card = prefs.cards.first(where: { $0.id == label.id }) {
                    if card.lastVolumeName != info.name {
                        card.lastVolumeName = info.name
                        update(card)
                    }
                    return .card(card)
                }
            case .drive:
                if let drive = prefs.drives.first(where: { $0.id == label.id }) { return .drive(drive) }
            }
        }
        // No (valid) label. Maybe a known card that was formatted in camera.
        if let card = prefs.cards.first(where: { MediaLabel.capacityMatches($0.capacity, info.capacity) && $0.lastVolumeName == info.name }) {
            return .formattedCard(card)
        }
        if let drive = prefs.drives.first(where: { MediaLabel.capacityMatches($0.capacity, info.capacity) && $0.lastVolumeName == info.name }) {
            return .formattedDrive(drive)
        }
        return info.looksLikeCameraCard ? .newCard : .other
    }

    /// Card and SSD of an interrupted copy are both back: say so and open the window.
    private func offerResumeIfMediaReturned(previous: Set<String>) {
        let newlyMounted = volumes.filter { !previous.contains($0.id) }
        guard !newlyMounted.isEmpty else { return }
        let candidates = (session.map { [$0.job] } ?? []).filter { _ in session?.phase == .interrupted } + resumableNow
        guard let job = candidates.first(where: { job in
            cards.contains { $0.card?.id == job.cardID } && drives.contains { $0.drive?.id == job.driveID }
        }) else { return }
        let done = job.verifiedCount + job.entries.filter { $0.status == .copied }.count
        notifier.post(L("Kaart en SSD zijn terug", "Card and SSD are back"),
                      L("Klik om \"\(job.shoot)\" te hervatten bij \(done) / \(job.totalFiles).",
                        "Click to resume \"\(job.shoot)\" at \(done) / \(job.totalFiles)."),
                      id: "resume-\(job.id)")
        if session == nil, let card = cards.first(where: { $0.card?.id == job.cardID }) { autoOpenedFor.insert(card.id) }
        onBothReady?()
    }

    private func scan(_ volume: MountedVolume) {
        guard let card = volume.card else { return }
        scans[volume.id] = .scanning
        let root = volume.info.url
        let options = card.scanOptions
        let id = volume.id
        Task.detached(priority: .userInitiated) {
            let state: ScanState
            do {
                let result = try MediaScanner.scan(root: root, options: options)
                let camera = CameraInfoReader.summarize(root: root, photos: result.photos)
                state = .done(result, camera)
            } catch {
                state = .failed(error.localizedDescription)
            }
            await MainActor.run {
                guard self.volumes.contains(where: { $0.id == id }) else { return }
                self.scans[id] = state
                if case .done(let r, let cam) = state {
                    var parts = [Format.count(r.photos.count, L("foto", "photo"), L("foto's", "photos")),
                                 Format.count(r.videos.count, "video", L("video's", "videos")), Format.bytes(r.totalBytes)]
                    if r.isEmpty { parts = [L("Geen foto's of video's gevonden", "No photos or videos found")] }
                    if let c = cam.cameras.first { parts.append(c) }
                    self.announce(id, L("Kaart \"\(card.name)\" herkend", "Card \"\(card.name)\" recognised"), parts.joined(separator: " · "))
                }
                self.checkBothReady()
            }
        }
    }

    func rescanActiveCard() {
        if let card = activeCard { scan(card) }
    }

    private func announce(_ volumeID: String, _ title: String, _ body: String) {
        guard !announced.contains(volumeID) else { return }
        if isOnboarding { announced.insert(volumeID); return }
        announced.insert(volumeID)
        notifier.post(title, body, id: "volume-\(volumeID)")
    }

    /// Card scanned and a drive present: pop open, once per card insertion.
    private func checkBothReady() {
        guard prefs.autoOpen, !isOnboarding, session == nil, wipe == nil, let card = activeCard, activeDrive != nil,
              case .done = scans[card.id] ?? .scanning, !autoOpenedFor.contains(card.id) else { return }
        autoOpenedFor.insert(card.id)
        onBothReady?()
    }

    // MARK: - Registering media

    func rememberCard(_ volume: MountedVolume, name: String) {
        let card = KnownCard(name: name.isEmpty ? volume.info.name : name, capacity: volume.info.capacity,
                             lastVolumeName: volume.info.name)
        do {
            try MediaLabel(kind: .card, id: card.id, capacity: card.capacity).write(to: volume.info.url, key: LabelKey.key)
            prefs.cards.append(card)
            statusMessage = nil
        } catch {
            statusMessage = Self.lockedCardMessage
        }
        announced.remove(volume.id)
        refreshVolumes()
    }

    static var lockedCardMessage: String {
        L("Kon geen label op de kaart schrijven. Staat het schuifje op 'lock'?",
          "Couldn't write a label to the card. Is its lock switch on?")
    }

    /// The card was formatted: put a new label on it with the same identity.
    func relabelCard(_ volume: MountedVolume, as card: KnownCard) {
        do {
            try MediaLabel(kind: .card, id: card.id, capacity: volume.info.capacity).write(to: volume.info.url, key: LabelKey.key)
            statusMessage = nil
        } catch {
            statusMessage = Self.lockedCardMessage
        }
        announced.remove(volume.id)
        refreshVolumes()
    }

    func relabelDrive(_ volume: MountedVolume, as drive: KnownDrive) {
        try? MediaLabel(kind: .drive, id: drive.id, capacity: volume.info.capacity).write(to: volume.info.url, key: LabelKey.key)
        refreshVolumes()
    }

    /// Registers a drive from a folder the user picked on it.
    func rememberDrive(folder: URL, name: String) throws {
        guard let volumeURL = try folder.resourceValues(forKeys: [.volumeURLKey]).volume,
              let info = VolumeInfo.load(volumeURL) else {
            throw NSError(domain: "Backer", code: 1, userInfo: [NSLocalizedDescriptionKey: L("Kies een map op een externe schijf.", "Choose a folder on an external drive.")])
        }
        var drive = prefs.drives.first { MediaLabel.capacityMatches($0.capacity, info.capacity) && $0.lastVolumeName == info.name }
            ?? KnownDrive(name: name.isEmpty ? info.name : name, capacity: info.capacity, lastVolumeName: info.name)
        drive.baseFolder = MediaScanner.relativePath(of: folder, in: volumeURL)
        try MediaLabel(kind: .drive, id: drive.id, capacity: info.capacity).write(to: volumeURL, key: LabelKey.key)
        if let i = prefs.drives.firstIndex(where: { $0.id == drive.id }) { prefs.drives[i] = drive } else { prefs.drives.append(drive) }
        selectedDriveID = drive.id
        refreshVolumes()
    }

    /// Registers a whole connected volume as a drive, with shoots going to its root.
    func rememberDrive(_ volume: MountedVolume, name: String = "") {
        let drive = KnownDrive(name: name.isEmpty ? volume.info.name : name, capacity: volume.info.capacity,
                               lastVolumeName: volume.info.name)
        do {
            try MediaLabel(kind: .drive, id: drive.id, capacity: drive.capacity).write(to: volume.info.url, key: LabelKey.key)
            prefs.drives.append(drive)
            selectedDriveID = drive.id
            statusMessage = nil
        } catch {
            statusMessage = L("Kon geen label op de SSD schrijven: ", "Couldn't write a label to the SSD: ") + error.localizedDescription
        }
        refreshVolumes()
    }

    func update(_ card: KnownCard) {
        if let i = prefs.cards.firstIndex(where: { $0.id == card.id }) { prefs.cards[i] = card }
    }

    func update(_ drive: KnownDrive) {
        if let i = prefs.drives.firstIndex(where: { $0.id == drive.id }) { prefs.drives[i] = drive }
    }

    func forget(card: KnownCard) {
        if let v = volumes.first(where: { $0.card?.id == card.id }) { MediaLabel.remove(from: v.info.url) }
        prefs.cards.removeAll { $0.id == card.id }
        refreshVolumes()
    }

    func forget(drive: KnownDrive) {
        if let v = volumes.first(where: { $0.drive?.id == drive.id }) { MediaLabel.remove(from: v.info.url) }
        prefs.drives.removeAll { $0.id == drive.id }
        refreshVolumes()
    }

    // MARK: - Copying

    func startCopy() {
        guard canStart, let cardVol = activeCard, let card = cardVol.card,
              let driveVol = activeDrive, let drive = driveVol.drive,
              let (scan, camera) = activeScanResult else { return }

        let shoot = shootName.trimmingCharacters(in: .whitespaces)
        let job = CopyPlanner.plan(scan: scan, shoot: shoot, cardID: card.id, cardName: card.name,
                                   driveID: drive.id, driveName: drive.name,
                                   destinationFolder: destinationFolder(shoot: shoot),
                                   layout: prefs.layout, camera: camera)
        jobs.save(job)
        prefs.lastDriveID = drive.id
        prefs.recentShootNames = ([shoot] + prefs.recentShootNames.filter { $0 != shoot }).prefix(8).map { $0 }
        run(job, cardURL: cardVol.info.url, driveURL: driveVol.info.url)
    }

    func resume(_ job: CopyJob) {
        guard session == nil || session?.phase == .paused || session?.phase == .interrupted || session?.phase == .issues,
              let cardVol = cards.first(where: { $0.card?.id == job.cardID }),
              let driveVol = drives.first(where: { $0.drive?.id == job.driveID }) else { return }
        let latest = jobs.load(job.id) ?? job
        run(latest, cardURL: cardVol.info.url, driveURL: driveVol.info.url)
    }

    func resumeCurrent() {
        guard let s = session else { return }
        resume(s.job)
    }

    private func run(_ job: CopyJob, cardURL: URL, driveURL: URL) {
        let session = CopySession(job: job, cardURL: cardURL, driveURL: driveURL)
        let engine = CopyEngine(job: job, sourceRoot: cardURL, destinationRoot: driveURL, store: jobs)
        session.engine = engine
        self.session = session
        onIconChange?()

        let model = self
        Task.detached(priority: .userInitiated) {
            let result = engine.run { progress in
                Task { @MainActor in
                    session.progress = progress
                    model.onIconChange?()
                }
            }
            await MainActor.run { model.finish(session, with: result) }
        }
    }

    private func finish(_ session: CopySession, with job: CopyJob) {
        session.job = job
        session.engine = nil
        switch job.state {
        case .verified: session.phase = .verified
        case .paused: session.phase = .paused
        case .interrupted: session.phase = .interrupted
        default: session.phase = .issues
        }
        reloadResumable()
        onIconChange?()

        let shown = isPopoverShown()
        switch session.phase {
        case .verified:
            if !shown {
                notifier.post(L("Alles geverifieerd ✓", "Everything verified ✓"),
                              L("\"\(job.shoot)\": \(Format.files(job.totalFiles)), \(Format.bytes(job.totalBytes)). De kaart kan worden opgeruimd.",
                                "\"\(job.shoot)\": \(Format.files(job.totalFiles)), \(Format.bytes(job.totalBytes)). The card can be cleaned up."),
                              sound: true)
            }
        case .issues:
            notifier.post(L("\(Format.files(job.problems.count)) niet in orde", "\(Format.files(job.problems.count)) not OK"),
                          L("\"\(job.shoot)\": de kaart wordt niet leeggemaakt. Open Backer voor details.",
                            "\"\(job.shoot)\": the card won't be cleaned. Open Backer for details."), sound: true)
        case .interrupted:
            let done = job.verifiedCount + job.entries.filter { $0.status == .copied }.count
            notifier.post(L("Kopie onderbroken", "Copy interrupted"),
                          L("\"\(job.shoot)\" bij \(done) / \(job.totalFiles). Sluit kaart en SSD opnieuw aan om verder te gaan.",
                            "\"\(job.shoot)\" at \(done) / \(job.totalFiles). Reconnect the card and SSD to continue."), sound: true)
        default: break
        }
    }

    func stop() { session?.engine?.cancel() }

    /// Throws the job away. Files already on the SSD stay there.
    func discard() {
        if let s = session, s.engine == nil {
            var job = s.job
            job.state = .discarded
            jobs.save(job)
            session = nil
        }
        reloadResumable()
        onIconChange?()
    }

    func discard(_ job: CopyJob) {
        var job = jobs.load(job.id) ?? job
        job.state = .discarded
        jobs.save(job)
        reloadResumable()
    }

    func closeSession() {
        guard session?.engine == nil else { return }
        if let s = session, s.phase == .paused || s.phase == .interrupted {
            // Keep it resumable.
        }
        session = nil
        shootName = ""
        reloadResumable()
        onIconChange?()
    }

    // MARK: - Emptying without copying

    var canWipe: Bool {
        session == nil && wipe == nil && !(activeScanResult?.0.files.isEmpty ?? true)
    }

    func requestWipe() {
        guard canWipe, let card = activeCard, let (scan, _) = activeScanResult else { return }
        wipe = WipeRequest(volumeID: card.id, cardURL: card.info.url, cardName: card.card?.name ?? card.info.name,
                           files: scan.files, photos: scan.photos.count, videos: scan.videos.count, bytes: scan.totalBytes)
        onIconChange?()
    }

    func cancelWipe() {
        guard wipe?.phase != .wiping else { return }
        wipe = nil
        onIconChange?()
    }

    func performWipe() {
        guard var request = wipe, request.phase == .confirm else { return }
        request.phase = .wiping
        wipe = request
        onIconChange?()
        let files = request.files, cardURL = request.cardURL
        let model = self
        Task.detached(priority: .userInitiated) {
            let result = CardCleaner.deleteScannedFiles(files, cardRoot: cardURL)
            let database = CameraDatabase.repair(cardRoot: cardURL)
            await MainActor.run {
                let ejected = (try? VolumeMonitor.eject(cardURL)) != nil
                model.wipe?.phase = .done(deleted: result.deleted, skipped: result.skipped.count, ejected: ejected, database: database)
                if !model.isPopoverShown() {
                    model.notifier.post(L("Kaart leeggemaakt", "Card emptied"),
                                        L("\(Format.files(result.deleted)) verwijderd\(ejected ? " en kaart uitgeworpen" : "").",
                                          "\(Format.files(result.deleted)) removed\(ejected ? " and card ejected" : "")."))
                }
                model.refreshVolumes()
            }
        }
    }

    func closeWipe() {
        guard wipe?.phase != .wiping else { return }
        wipe = nil
        onIconChange?()
    }

    func askClean() { session?.phase = .confirmClean }
    func cancelClean() { session?.phase = .verified }

    func cleanAndEject() {
        guard let s = session, s.job.allVerified else { return }
        s.phase = .cleaning
        let job = s.job, cardURL = s.cardURL
        let model = self
        Task.detached(priority: .userInitiated) {
            let result = CardCleaner.deleteVerifiedFiles(of: job, cardRoot: cardURL)
            // Keep the camera's own index files in line with what's left on the card.
            let database = CameraDatabase.repair(cardRoot: cardURL)
            await MainActor.run {
                let ejected = (try? VolumeMonitor.eject(cardURL)) != nil
                var done = job
                done.state = .cleaned
                model.jobs.save(done)
                s.job = done
                s.phase = .cleaned(deleted: result.deleted, skipped: result.skipped.count, ejected: ejected, database: database)
                if !model.isPopoverShown() {
                    model.notifier.post(L("Kaart opgeruimd", "Card cleaned up"),
                                        L("\(Format.files(result.deleted)) verwijderd\(ejected ? " en kaart uitgeworpen" : ""). Back to shooting.",
                                          "\(Format.files(result.deleted)) removed\(ejected ? " and card ejected" : ""). Back to shooting."))
                }
                model.refreshVolumes()
            }
        }
    }

    func ejectCard() {
        guard let url = session?.cardURL ?? activeCard?.info.url else { return }
        do {
            try VolumeMonitor.eject(url)
            if session?.engine == nil { session = nil }
        } catch {
            statusMessage = L("Uitwerpen lukte niet: ", "Couldn't eject: ") + error.localizedDescription
        }
        refreshVolumes()
    }

    func revealDestination() {
        guard let s = session else { return }
        NSWorkspace.shared.activateFileViewerSelecting([s.destinationURL])
    }

    private func reloadResumable() {
        let activeID = session?.job.id
        resumable = jobs.resumable().filter { $0.id != activeID }
    }

    // MARK: - Language

    /// Switches the UI language and renames the photo/video folders along if they're still the defaults.
    private func languageChanged() {
        Localization.shared.language = prefs.language
        let defaults: Set<String> = ["Foto's", "Photos", "Video's", "Videos"]
        if defaults.contains(prefs.layout.photoFolderName) { prefs.layout.photoFolderName = L("Foto's", "Photos") }
        if defaults.contains(prefs.layout.videoFolderName) { prefs.layout.videoFolderName = L("Video's", "Videos") }
    }

    // MARK: - Onboarding

    /// Starts the onboarding again. From scratch forgets every card, SSD, setting and copy
    /// history, and removes labels from media that's connected right now.
    func restartOnboarding(fromScratch: Bool) {
        if fromScratch {
            guard session?.engine == nil else { return }
            for v in volumes where v.card != nil || v.drive != nil { MediaLabel.remove(from: v.info.url) }
            for job in jobs.all() { jobs.delete(job.id) }
            var fresh = Preferences()
            fresh.didFirstLaunch = true
            fresh.language = prefs.language
            prefs = fresh
            session = nil
            shootName = ""
            selectedDriveID = nil
            statusMessage = nil
            notifier.isEnabled = prefs.notifications
            refreshVolumes()
        }
        prefs.onboardingDone = false
        onShowOnboarding?()
    }

    func finishOnboarding() {
        prefs.onboardingDone = true
        isOnboarding = false
        // Don't pop open for media that was linked during onboarding.
        for card in cards { autoOpenedFor.insert(card.id) }
        refreshVolumes()
    }

    // MARK: - Menu bar icon state

    enum IconState { case idle, ready, busy(Double), done, attention }

    var iconState: IconState {
        if let w = wipe {
            switch w.phase {
            case .confirm: return .attention
            case .wiping: return .busy(0.5)
            case .done: return .done
            }
        }
        if let s = session {
            switch s.phase {
            case .running, .cleaning: return .busy(s.fraction)
            case .verified, .confirmClean, .cleaned: return .done
            case .issues, .interrupted, .paused: return .attention
            }
        }
        if !resumableNow.isEmpty || !pendingVolumes.isEmpty { return .attention }
        return cards.isEmpty ? .idle : .ready
    }
}
