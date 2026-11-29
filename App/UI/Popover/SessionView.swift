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
                    Text(verifying ? L("Verifiëren", "Verifying") : L("Kopiëren", "Copying"))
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
                 ? L("Elke kopie wordt teruggelezen van de SSD en vergeleken met de kaart (SHA-256).",
                     "Every copy is read back from the SSD and compared with the card (SHA-256).")
                 : L("Je kunt dit venster minimaliseren. Je krijgt een melding als het klaar is.",
                     "You can minimise this window. You'll get a notification when it's done."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("Minimaliseer", "Minimise"), action: onMinimise).buttonStyle(BrandButtonStyle(kind: .secondary))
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
                Label(interrupted ? L("Kopie onderbroken", "Copy interrupted") : L("Gepauzeerd", "Paused"),
                      systemImage: interrupted ? "bolt.horizontal.circle.fill" : "pause.circle.fill")
                    .font(BrandFont.display(15, .bold))
                    .foregroundStyle(Theme.caution)
                ProgressBar(value: job.fractionDone, color: Theme.caution, height: 6)
                let copied = job.entries.filter { $0.status == .copied }.count
                Text(L("\(job.verifiedCount + copied) van \(job.totalFiles) gekopieerd · \(job.verifiedCount) geverifieerd", "\(job.verifiedCount + copied) of \(job.totalFiles) copied · \(job.verifiedCount) verified"))
                    .font(BrandFont.mono(12))
                Text(L("Bij hervatten worden alleen de ontbrekende bestanden gekopieerd en daarna alles gecontroleerd.", "Resuming copies only the missing files, then checks everything."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                if interrupted && !canResume {
                    Text(L("Sluit kaart \"\(job.cardName)\" en SSD \"\(job.driveName)\" opnieuw aan om verder te gaan.", "Reconnect card \"\(job.cardName)\" and SSD \"\(job.driveName)\" to continue."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button(L("Hervatten", "Resume")) { model.resumeCurrent() }
                    .buttonStyle(BrandButtonStyle()).disabled(!canResume)
                Button(L("Weggooien", "Discard")) { model.discard() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
            Button(L("Later", "Later")) { model.closeSession() }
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
                        Text(L("Alles geverifieerd.", "Everything verified.")).font(BrandFont.display(17, .heavy))
                        Text("\(Format.files(job.totalFiles)) · \(Format.bytes(job.totalBytes)) · " + L("0 afwijkingen", "0 differences"))
                            .font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    }
                }
                ProgressBar(value: 1, color: Theme.verified, height: 4)
                let reused = job.entries.filter(\.wasAlreadyPresent).count
                if reused > 0 {
                    Text(L("\(reused) bestanden stonden er al en zijn identiek bevonden.", "\(reused) files were already there and found identical."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                if let camera = job.camera, let c = camera.cameras.first {
                    MetaRow(symbol: "camera", text: c)
                }
            }
            Button { model.askClean() } label: {
                Label(L("Kaart leegmaken en uitwerpen", "Clean up and eject card"), systemImage: "eject.fill")
            }
            .buttonStyle(BrandButtonStyle(kind: .verified))
            HStack {
                Button(L("Toon in Finder", "Show in Finder")) { model.revealDestination() }.buttonStyle(BrandButtonStyle(kind: .secondary))
                Button(L("Alleen uitwerpen", "Eject only")) { model.ejectCard() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
            Button(L("Klaar", "Done")) { model.closeSession() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
        }
    }

    private var confirmClean: some View {
        VStack(alignment: .leading, spacing: 12) {
            Panel {
                Label(L("Weet je het zeker?", "Are you sure?"), systemImage: "exclamationmark.triangle.fill")
                    .font(BrandFont.display(15, .bold)).foregroundStyle(Theme.fault)
                Text(L("\(job.verifiedCount) bestanden worden van kaart \"\(job.cardName)\" verwijderd. Dit kan niet ongedaan worden gemaakt. Ze staan geverifieerd op \"\(job.driveName)\".", "\(job.verifiedCount) files will be removed from card \"\(job.cardName)\". This can't be undone. They're verified on \"\(job.driveName)\"."))
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(L("Annuleer", "Cancel")) { model.cancelClean() }.buttonStyle(BrandButtonStyle(kind: .secondary))
                Button(L("Verwijder en werp uit", "Remove and eject")) { model.cleanAndEject() }.buttonStyle(BrandButtonStyle(kind: .danger))
            }
        }
    }

    private var cleaning: some View {
        Panel {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L("Kaart opruimen…", "Cleaning up card…")).font(.system(size: 13))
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
                        Text(L("\(Format.files(deleted)) verwijderd\(ejected ? " · kaart uitgeworpen" : "")", "\(Format.files(deleted)) removed\(ejected ? " · card ejected" : "")"))
                            .font(BrandFont.mono(11)).foregroundStyle(Theme.muted)
                    }
                }
                if skipped > 0 {
                    Text(L("\(skipped) bestanden zijn niet verwijderd omdat ze niet geverifieerd of gewijzigd waren.", "\(skipped) files weren't removed because they weren't verified or had changed."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
                }
                if !ejected {
                    Text(L("Uitwerpen lukte niet. Misschien gebruikt een andere app de kaart.", "Couldn't eject. Another app may be using the card."))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true)
                }
                if database.changedAnything {
                    MetaRow(symbol: "checklist", text: databaseSummary(database))
                }
                Text(database.needsInCameraRecovery
                     ? L("Er staan nog bestanden op de kaart. Vraagt je camera om de beelddatabase te herstellen, kies dan OK.",
                         "Files are left on the card. If your camera asks to recover its image database, choose OK.")
                     : database.imageDatabaseReset
                        ? L("Je camera bouwt de beelddatabase opnieuw op bij het insteken. Kies OK als hij daarom vraagt.",
                            "Your camera rebuilds its image database when the card goes in. Choose OK if it asks.")
                        : L("Tip: formatteer de kaart in je camera voor de volgende shoot.",
                            "Tip: format the card in your camera before the next shoot."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Button(L("Klaar", "Done")) { model.closeSession() }.buttonStyle(BrandButtonStyle())
        }
    }

    private func databaseSummary(_ d: CameraDatabase.Result) -> String {
        var parts: [String] = []
        if d.clipEntriesRemoved > 0 { parts.append(L("\(d.clipEntriesRemoved) clips uit camera-index", "\(d.clipEntriesRemoved) clips removed from camera index")) }
        if d.imageDatabaseReset { parts.append(L("beelddatabase gereset", "image database reset")) }
        return L("Camera-database bijgewerkt: ", "Camera database updated: ") + parts.joined(separator: " · ")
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
                             ? L("\(Format.count(problems.count, "bestand wijkt", "bestanden wijken")) af.", "\(Format.files(problems.count)) differ.")
                             : L("\(Format.files(problems.count)) niet in orde.", "\(Format.files(problems.count)) not OK."))
                            .font(BrandFont.display(17, .heavy))
                        Text(L("\(job.verifiedCount) van \(job.totalFiles) geverifieerd. De kaart wordt niet leeggemaakt.", "\(job.verifiedCount) of \(job.totalFiles) verified. The card won't be cleaned."))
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
                            Text(describe(entry))
                                .font(.system(size: 11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.leading, 12)
                        }
                    }
                    if problems.count > 8 {
                        Button(L("+\(problems.count - 8) meer · toon logboek", "+\(problems.count - 8) more · show log")) {
                            NSWorkspace.shared.activateFileViewerSelecting(
                                [AppPaths.jobs.appendingPathComponent("\(job.id.uuidString).json")])
                        }
                        .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.fault)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button(L("Opnieuw proberen", "Try again")) { model.resumeCurrent() }.buttonStyle(BrandButtonStyle())
                    .disabled(!isMediaPresent)
                Button(L("Toon in Finder", "Show in Finder")) { model.revealDestination() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
            HStack {
                Button(L("Alleen uitwerpen", "Eject only")) { model.ejectCard() }.buttonStyle(BrandButtonStyle(kind: .secondary))
                Button(L("Sluiten", "Close")) { model.closeSession() }.buttonStyle(BrandButtonStyle(kind: .secondary))
            }
        }
    }

    private func describe(_ e: CopyJob.Entry) -> String {
        switch e.problem {
        case .sizeMismatch(let actual, let expected):
            return L("Verschil: grootte \(actual) i.p.v. \(expected) bytes", "Difference: size \(actual) instead of \(expected) bytes")
        case .checksumMismatch:
            return L("Verschil: checksum wijkt af", "Difference: checksum doesn't match")
        case .sourceMissing:
            return L("Ontbreekt: bestand staat niet meer op de kaart", "Missing: file is no longer on the card")
        case .readBackFailed(let detail):
            return L("Teruglezen mislukt: ", "Read-back failed: ") + detail
        case .ioError(let detail):
            return L("Mislukt: ", "Failed: ") + detail
        case nil:
            let status: String
            switch e.status {
            case .mismatch: status = L("Verschil", "Difference")
            case .sourceMissing: status = L("Ontbreekt", "Missing")
            default: status = L("Mislukt", "Failed")
            }
            return status + (e.message.map { ": " + $0 } ?? "")
        }
    }
}
