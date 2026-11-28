import AppKit
import BackerCore
import SwiftUI

/// The bigger view while a copy runs and after it finishes.
struct SessionView: View {
    var model: AppModel
    var session: CopySession
    var onMinimise: () -> Void

    private var job: CopyJob { session.job }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            route
            switch session.phase {
            case .running: running
            case .paused, .interrupted: halted
            case .verified: verified
            case .issues: issues
            case .confirmClean: confirmClean
            case .cleaning: cleaning
            case .cleaned(let deleted, let skipped, let ejected, let database): cleaned(deleted, skipped, ejected, database)
            }
        }
    }

    // MARK: Header

    private var route: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(job.shoot).font(BrandFont.display(20, .heavy)).tracking(-0.6).lineLimit(1)
            HStack(spacing: 6) {
                Label(job.cardName, systemImage: "sdcard")
                Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold))
                Label(job.driveName, systemImage: "externaldrive")
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Theme.muted)
            Text(job.destinationFolder).font(BrandFont.mono(10.5)).foregroundStyle(Theme.muted)
                .lineLimit(1).truncationMode(.head)
        }
    }

    // MARK: Running

    private var running: some View {
        let p = session.progress
        let verifying = p?.phase == .verifying
        return VStack(alignment: .leading, spacing: 12) {
            Panel {
                HStack(alignment: .firstTextBaseline) {
                    Text(verifying ? "Verifiëren" : "Kopiëren")
                        .font(BrandFont.display(15, .bold))
                    Spacer()
                    Text("\(Int((session.fraction * 100).rounded())) %").font(BrandFont.mono(15, .medium))
                }
                ProgressBar(value: session.fraction, color: verifying ? Theme.verified : Theme.highlight, height: 8)
                HStack {
                    Text("\(p?.filesDone ?? 0) / \(job.totalFiles)").font(BrandFont.mono(12))
                    Spacer()
                    Text(Format.speed(p?.bytesPerSecond ?? 0)).font(BrandFont.mono(12))
                    Text("·").foregroundStyle(Theme.muted)
                    Text(Format.duration(p?.secondsRemaining)).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.muted)
                if let file = p?.currentFile, !file.isEmpty {
                    Text(file).font(BrandFont.mono(10.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Text(verifying
                 ? "Elke kopie wordt teruggelezen van de SSD en vergeleken met de kaart (SHA-256)."
                 : "Je kunt dit venster minimaliseren. Je krijgt een melding als het klaar is.")
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Minimaliseer", action: onMinimise).buttonStyle(BrandButtonStyle(kind: .secondary))
                Button("Stop") { model.stop() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
        }
    }

    // MARK: Paused / interrupted

    private var halted: some View {
        let interrupted = session.phase == .interrupted
        let canResume = model.resumableNow.contains { $0.id == job.id } || isMediaPresent
        return VStack(alignment: .leading, spacing: 12) {
            Panel {
                Label(interrupted ? "Kopie onderbroken" : "Gepauzeerd",
                      systemImage: interrupted ? "bolt.horizontal.circle.fill" : "pause.circle.fill")
                    .font(BrandFont.display(15, .bold))
                    .foregroundStyle(Theme.caution)
                ProgressBar(value: job.fractionDone, color: Theme.caution, height: 6)
                let copied = job.entries.filter { $0.status == .copied }.count
                Text("\(job.verifiedCount + copied) van \(job.totalFiles) gekopieerd · \(job.verifiedCount) geverifieerd")
                    .font(BrandFont.mono(12))
                Text("Bij hervatten worden alleen de ontbrekende bestanden gekopieerd en daarna alles gecontroleerd.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                if interrupted && !canResume {
                    Text("Sluit kaart \"\(job.cardName)\" en SSD \"\(job.driveName)\" opnieuw aan om verder te gaan.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button("Hervatten") { model.resumeCurrent() }
                    .buttonStyle(BrandButtonStyle()).disabled(!canResume)
                Button("Weggooien") { model.discard() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
            Button("Later") { model.closeSession() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }

    private var isMediaPresent: Bool {
        model.cards.contains { $0.card?.id == job.cardID } && model.drives.contains { $0.drive?.id == job.driveID }
    }

    // MARK: Verified

    private var verified: some View {
        VStack(alignment: .leading, spacing: 12) {
            Panel {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 26)).foregroundStyle(Theme.verified)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Alles geverifieerd.").font(BrandFont.display(17, .heavy))
                        Text("\(job.totalFiles) bestanden · \(Format.bytes(job.totalBytes)) · 0 afwijkingen")
                            .font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    }
                }
                ProgressBar(value: 1, color: Theme.verified, height: 4)
                let reused = job.entries.filter(\.wasAlreadyPresent).count
                if reused > 0 {
                    Text("\(reused) bestanden stonden er al en zijn identiek bevonden.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                if let camera = job.camera, let c = camera.cameras.first {
                    MetaRow(symbol: "camera", text: c)
                }
            }
            Button { model.askClean() } label: {
                Label("Kaart leegmaken en uitwerpen", systemImage: "eject.fill")
            }
            .buttonStyle(BrandButtonStyle(kind: .verified))
            HStack {
                Button("Toon in Finder") { model.revealDestination() }.buttonStyle(BrandButtonStyle(kind: .secondary))
                Button("Alleen uitwerpen") { model.ejectCard() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
            Button("Klaar") { model.closeSession() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
        }
    }

    private var confirmClean: some View {
        VStack(alignment: .leading, spacing: 12) {
            Panel {
                Label("Weet je het zeker?", systemImage: "exclamationmark.triangle.fill")
                    .font(BrandFont.display(15, .bold)).foregroundStyle(Theme.fault)
                Text("\(job.verifiedCount) bestanden worden van kaart \"\(job.cardName)\" verwijderd. Dit kan niet ongedaan worden gemaakt. Ze staan geverifieerd op \"\(job.driveName)\".")
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Annuleer") { model.cancelClean() }.buttonStyle(BrandButtonStyle(kind: .secondary))
                Button("Verwijder en werp uit") { model.cleanAndEject() }.buttonStyle(BrandButtonStyle(kind: .danger))
            }
        }
    }

    private var cleaning: some View {
        Panel {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Kaart opruimen…").font(.system(size: 13))
            }
        }
    }

    private func cleaned(_ deleted: Int, _ skipped: Int, _ ejected: Bool, _ database: CameraDatabase.Result) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Panel {
                HStack(spacing: 10) {
                    Image(systemName: "eject.circle.fill").font(.system(size: 26)).foregroundStyle(Theme.verified)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Back to shooting.").font(BrandFont.display(17, .heavy))
                        Text("\(deleted) bestanden verwijderd\(ejected ? " · kaart uitgeworpen" : "")")
                            .font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    }
                }
                if skipped > 0 {
                    Text("\(skipped) bestanden zijn niet verwijderd omdat ze niet geverifieerd of gewijzigd waren.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
                }
                if !ejected {
                    Text("Uitwerpen lukte niet. Misschien gebruikt een andere app de kaart.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
                }
                if database.changedAnything {
                    MetaRow(symbol: "checklist", text: databaseSummary(database))
                }
                Text(database.needsInCameraRecovery
                     ? "Er staan nog bestanden op de kaart. Vraagt je camera om de beelddatabase te herstellen, kies dan OK."
                     : database.imageDatabaseReset
                        ? "Je camera bouwt de beelddatabase opnieuw op bij het insteken. Kies OK als hij daarom vraagt."
                        : "Tip: formatteer de kaart in je camera voor de volgende shoot.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Button("Klaar") { model.closeSession() }.buttonStyle(BrandButtonStyle())
        }
    }

    private func databaseSummary(_ d: CameraDatabase.Result) -> String {
        var parts: [String] = []
        if d.clipEntriesRemoved > 0 { parts.append("\(d.clipEntriesRemoved) clips uit camera-index") }
        if d.imageDatabaseReset { parts.append("beelddatabase gereset") }
        return "Camera-database bijgewerkt: " + parts.joined(separator: " · ")
    }

    // MARK: Issues

    private var issues: some View {
        let problems = job.problems
        return VStack(alignment: .leading, spacing: 12) {
            Panel {
                HStack(spacing: 10) {
                    Image(systemName: "xmark.octagon.fill").font(.system(size: 24)).foregroundStyle(Theme.fault)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(problems.allSatisfy { $0.status == .mismatch }
                             ? "\(Format.count(problems.count, "bestand wijkt", "bestanden wijken")) af."
                             : "\(Format.count(problems.count, "bestand", "bestanden")) niet in orde.")
                            .font(BrandFont.display(17, .heavy))
                        Text("\(job.verifiedCount) van \(job.totalFiles) geverifieerd. De kaart wordt niet leeggemaakt.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(problems.prefix(8)) { entry in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Circle().fill(Theme.fault).frame(width: 6, height: 6)
                                Text(entry.source).font(BrandFont.mono(11)).lineLimit(1).truncationMode(.middle)
                            }
                            Text("\(label(entry.status)): \(entry.message ?? "")")
                                .font(.system(size: 11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.leading, 12)
                        }
                    }
                    if problems.count > 8 {
                        Button("+\(problems.count - 8) meer · toon logboek") {
                            NSWorkspace.shared.activateFileViewerSelecting(
                                [AppPaths.jobs.appendingPathComponent("\(job.id.uuidString).json")])
                        }
                        .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.fault)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Opnieuw proberen") { model.resumeCurrent() }.buttonStyle(BrandButtonStyle())
                    .disabled(!isMediaPresent)
                Button("Toon in Finder") { model.revealDestination() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
            HStack {
                Button("Alleen uitwerpen") { model.ejectCard() }.buttonStyle(BrandButtonStyle(kind: .secondary))
                Button("Sluiten") { model.closeSession() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
        }
    }

    private func label(_ s: CopyJob.EntryStatus) -> String {
        switch s {
        case .mismatch: "Verschil"
        case .failed: "Mislukt"
        case .sourceMissing: "Ontbreekt"
        default: s.rawValue
        }
    }
}
