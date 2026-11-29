import CryptoKit
import XCTest
@testable import BackerCore

final class PathTemplateTests: XCTestCase {
    let date: Date = {
        var c = DateComponents()
        c.year = 2026; c.month = 11; c.day = 6
        return Calendar(identifier: .gregorian).date(from: c)!
    }()

    func testDefaultPattern() {
        let t = PathTemplate()
        let ctx = PathTemplate.Context(date: date, shoot: "Wedding Anna & Tom")
        XCTAssertEqual(t.relativePath(for: ctx), "2026/11/06 Wedding Anna & Tom")
    }

    func testMonthNamesAndCamera() {
        let t = PathTemplate(pattern: "{YYYY}/{MMMM}/{DD}_{shoot} ({camera})")
        let ctx = PathTemplate.Context(date: date, shoot: "Shoot", camera: "ILCE-7M4", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(t.components(for: ctx), ["2026", "November", "06_Shoot (ILCE-7M4)"])
    }

    func testEmptyCameraLeavesNoBrackets() {
        let t = PathTemplate(pattern: "{YYYY}/{shoot} ({camera})")
        XCTAssertEqual(t.components(for: .init(date: date, shoot: "X")), ["2026", "X"])
    }

    func testSanitize() {
        XCTAssertEqual(PathTemplate.sanitize("a/b:c"), "a-b-c")
        XCTAssertEqual(PathTemplate.sanitize("  ..hidden "), "hidden")
    }
}

final class CameraNameTests: XCTestCase {
    func testNames() {
        XCTAssertEqual(CameraInfoReader.cameraName(make: "SONY", model: "ILCE-7M4"), "Sony ILCE-7M4")
        XCTAssertEqual(CameraInfoReader.cameraName(make: "Canon", model: "Canon EOS R5"), "Canon EOS R5")
        XCTAssertEqual(CameraInfoReader.cameraName(make: "NIKON CORPORATION", model: "NIKON Z 8"), "Nikon Z 8")
        XCTAssertEqual(CameraInfoReader.cameraName(make: "FUJIFILM", model: "X-T5"), "Fujifilm X-T5")
    }
}

final class LabelTests: XCTestCase {
    func testRoundTripAndTamper() throws {
        let key = SymmetricKey(size: .bits256)
        let label = MediaLabel(kind: .card, id: UUID(), capacity: 64_000_000_000)
        var data = try label.sealed(with: key)
        XCTAssertEqual(try MediaLabel.open(data, with: key), label)
        XCTAssertThrowsError(try MediaLabel.open(data, with: SymmetricKey(size: .bits256)))
        data[data.count - 1] ^= 0xFF
        XCTAssertThrowsError(try MediaLabel.open(data, with: key))
    }

    func testRejectsOtherVolume() throws {
        let key = SymmetricKey(size: .bits256)
        let dir = try TempDir()
        try MediaLabel(kind: .drive, id: UUID(), capacity: 2_000_000_000_000).write(to: dir.url, key: key)
        XCTAssertNoThrow(try MediaLabel.read(volume: dir.url, capacity: 2_000_000_000_000, key: key))
        XCTAssertThrowsError(try MediaLabel.read(volume: dir.url, capacity: 64_000_000_000, key: key)) {
            XCTAssertEqual($0 as? MediaLabel.LabelError, .wrongVolume)
        }
    }
}

final class ScanAndCopyTests: XCTestCase {
    /// Builds a fake Sony card with photos in two DCIM folders and video under PRIVATE.
    func makeCard() throws -> TempDir {
        let card = try TempDir()
        try card.write("DCIM/100MSDCF/DSC00001.ARW", bytes: 300_000)
        try card.write("DCIM/100MSDCF/DSC00001.JPG", bytes: 50_000)
        try card.write("DCIM/101MSDCF/DSC00001.ARW", bytes: 310_000) // same name, other folder
        try card.write("PRIVATE/M4ROOT/CLIP/C0001.MP4", bytes: 2_000_000)
        try card.write("PRIVATE/M4ROOT/CLIP/C0001M01.XML", bytes: 2_000)
        try card.write("PRIVATE/M4ROOT/MEDIAPRO.XML", bytes: 1_000) // camera database: ignore
        try card.write("MISC/readme.txt", bytes: 10)
        return card
    }

    func testScanFindsMediaAcrossFolders() throws {
        let card = try makeCard()
        let scan = try MediaScanner.scan(root: card.url)
        XCTAssertEqual(scan.photos.count, 3)
        XCTAssertEqual(scan.videos.count, 1)
        XCTAssertEqual(scan.sidecars.count, 1)
        XCTAssertEqual(scan.rawCount, 2)
        let photoLoc = scan.locations.first { $0.kind == .photo }
        XCTAssertEqual(photoLoc?.commonParent, "DCIM")
        XCTAssertEqual(photoLoc?.folderCount, 2)
    }

    func testScanRespectsConfiguredFolders() throws {
        let card = try makeCard()
        let scan = try MediaScanner.scan(root: card.url, options: ScanOptions(photoFolders: ["DCIM/100MSDCF"], videoFolders: ["PRIVATE"]))
        XCTAssertEqual(scan.photos.count, 2)
        XCTAssertEqual(scan.videos.count, 1)
    }

    func testPlanSplitsKindsAndAvoidsNameClashes() throws {
        let card = try makeCard()
        let scan = try MediaScanner.scan(root: card.url)
        let job = plan(scan, folder: "Shoots/2026/11/06 Test")
        let dests = Set(job.entries.map(\.destination))
        XCTAssertTrue(dests.contains("Shoots/2026/11/06 Test/Foto's/DSC00001.ARW"))
        XCTAssertTrue(dests.contains("Shoots/2026/11/06 Test/Foto's/DSC00001-2.ARW"))
        XCTAssertTrue(dests.contains("Shoots/2026/11/06 Test/Video's/C0001.MP4"))
        XCTAssertTrue(dests.contains("Shoots/2026/11/06 Test/Video's/C0001M01.XML"))
    }

    func testCopyVerifiesAndPreservesDates() throws {
        let card = try makeCard()
        let drive = try TempDir()
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: old],
                                              ofItemAtPath: card.url.appendingPathComponent("DCIM/100MSDCF/DSC00001.JPG").path)
        let job = plan(try MediaScanner.scan(root: card.url), folder: "Out")
        let result = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil).run { _ in }

        XCTAssertEqual(result.state, .verified)
        XCTAssertTrue(result.allVerified)
        let copied = drive.url.appendingPathComponent("Out/Foto's/DSC00001.JPG")
        let mtime = try FileManager.default.attributesOfItem(atPath: copied.path)[.modificationDate] as? Date
        XCTAssertEqual(mtime?.timeIntervalSince1970 ?? 0, old.timeIntervalSince1970, accuracy: 1)
    }

    func testResumeAfterInterruption() throws {
        let card = try makeCard()
        let drive = try TempDir()
        let store = JobStore(directory: try TempDir().url)
        let job = plan(try MediaScanner.scan(root: card.url), folder: "Out")

        // Pause after the first file.
        let engine = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: store)
        let first = engine.run { p in if p.filesDone >= 1 { engine.cancel() } }
        XCTAssertEqual(first.state, .paused)
        XCTAssertGreaterThan(first.remainingCount, 0)

        let saved = try XCTUnwrap(store.load(job.id))
        XCTAssertEqual(saved.state, .paused)
        let resumed = CopyEngine(job: saved, sourceRoot: card.url, destinationRoot: drive.url, store: store).run { _ in }
        XCTAssertEqual(resumed.state, .verified)

        // No partial files left behind.
        let leftovers = FileManager.default.enumerator(atPath: drive.url.path)?.compactMap { $0 as? String }
            .filter { $0.hasSuffix(CopyEngine.partialSuffix) } ?? []
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testDriveRemovedMarksInterrupted() throws {
        let card = try makeCard()
        let drive = try TempDir()
        let job = plan(try MediaScanner.scan(root: card.url), folder: "Out")
        let engine = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil)
        let result = engine.run { p in
            if p.filesDone >= 1 { try? FileManager.default.removeItem(at: drive.url) }
        }
        XCTAssertEqual(result.state, .interrupted)
    }

    func testExistingIdenticalFileIsReused() throws {
        let card = try makeCard()
        let drive = try TempDir()
        let job = plan(try MediaScanner.scan(root: card.url), folder: "Out")
        _ = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil).run { _ in }
        let again = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil).run { _ in }
        XCTAssertEqual(again.state, .verified)
        XCTAssertTrue(again.entries.allSatisfy(\.wasAlreadyPresent))
    }

    func testDifferentExistingFileGetsNewName() throws {
        let card = try makeCard()
        let drive = try TempDir()
        try drive.write("Out/Video's/C0001.MP4", bytes: 5)
        let job = plan(try MediaScanner.scan(root: card.url), folder: "Out")
        let result = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil).run { _ in }
        XCTAssertEqual(result.state, .verified)
        XCTAssertTrue(result.entries.contains { $0.destination == "Out/Video's/C0001-2.MP4" })
    }

    func testCleanerOnlyDeletesVerified() throws {
        let card = try makeCard()
        let drive = try TempDir()
        var job = plan(try MediaScanner.scan(root: card.url), folder: "Out")
        job = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil).run { _ in }
        job.entries[0].status = .mismatch
        let r = CardCleaner.deleteVerifiedFiles(of: job, cardRoot: card.url)
        XCTAssertEqual(r.deleted, job.entries.count - 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: card.url.appendingPathComponent(job.entries[0].source).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: card.url.appendingPathComponent("PRIVATE/M4ROOT/MEDIAPRO.XML").path))
    }

    private func plan(_ scan: ScanResult, folder: String) -> CopyJob {
        CopyPlanner.plan(scan: scan, shoot: "Test", cardID: UUID(), cardName: "Card", driveID: UUID(),
                         driveName: "Drive", destinationFolder: folder, layout: LayoutOptions())
    }
}

final class CameraDatabaseTests: XCTestCase {
    let profile = """
    <?xml version="1.0" encoding="UTF-8"?>
    <MediaProfile xmlns="http://xmlns.sony.net/pro/metadata/mediaprofile" createdAt="2026-11-28T22:42:38+01:00" version="2.10">
    \t<Properties>
    \t\t<System systemId="1" systemKind="ILCE-7M3" masterVersion="XAVC-M4@1.10.00"/>
    \t</Properties>
    \t<Contents>
    \t\t<Material uri="./CLIP/C0001.MP4" type="MP4" dur="204" umid="A">
    \t\t\t<RelevantInfo uri="./CLIP/C0001M01.XML" type="XML"/>
    \t\t\t<RelevantInfo uri="./THMBNL/C0001T01.JPG" type="JPG"/>
    \t\t</Material>
    \t\t<Material uri="./CLIP/C0002.MP4" type="MP4" dur="168" umid="B">
    \t\t\t<RelevantInfo uri="./CLIP/C0002M01.XML" type="XML"/>
    \t\t\t<RelevantInfo uri="./THMBNL/C0002T01.JPG" type="JPG"/>
    \t\t</Material>
    \t</Contents>
    </MediaProfile>

    """

    func makeSonyCard() throws -> TempDir {
        let card = try TempDir()
        try card.write("DCIM/100MSDCF/DSC00001.ARW", bytes: 1000)
        for n in 1...2 {
            try card.write("PRIVATE/M4ROOT/CLIP/C000\(n).MP4", bytes: 2000)
            try card.write("PRIVATE/M4ROOT/CLIP/C000\(n)M01.XML", bytes: 100)
            try card.write("PRIVATE/M4ROOT/THMBNL/C000\(n)T01.JPG", bytes: 100)
        }
        try profile.write(to: card.url.appendingPathComponent("PRIVATE/M4ROOT/MEDIAPRO.XML"), atomically: true, encoding: .utf8)
        try card.write("AVF_INFO/AVIN0001.INP", bytes: 64)
        try card.write("AVF_INFO/PRV00001.BIN", bytes: 64)
        return card
    }

    func testThumbnailsAreSidecars() throws {
        let card = try makeSonyCard()
        let scan = try MediaScanner.scan(root: card.url)
        XCTAssertEqual(scan.photos.count, 1)
        XCTAssertEqual(scan.videos.count, 2)
        XCTAssertEqual(scan.sidecars.count, 4)
    }

    func testRemovesEntriesOfDeletedClipsOnly() throws {
        let card = try makeSonyCard()
        let fm = FileManager.default
        try fm.removeItem(at: card.url.appendingPathComponent("PRIVATE/M4ROOT/CLIP/C0001.MP4"))

        let r = CameraDatabase.repair(cardRoot: card.url)
        XCTAssertEqual(r.clipEntriesRemoved, 1)
        XCTAssertEqual(r.orphansRemoved, 2) // its XML and thumbnail
        XCTAssertFalse(r.imageDatabaseReset)
        XCTAssertTrue(r.needsInCameraRecovery)

        let xml = try String(contentsOf: card.url.appendingPathComponent("PRIVATE/M4ROOT/MEDIAPRO.XML"), encoding: .utf8)
        XCTAssertFalse(xml.contains("C0001"))
        XCTAssertTrue(xml.contains("./CLIP/C0002.MP4"))
        XCTAssertTrue(xml.contains("<Contents>\n\t\t<Material uri=\"./CLIP/C0002.MP4\""))
        XCTAssertTrue(xml.hasSuffix("</MediaProfile>\n"))
        XCTAssertTrue(fm.fileExists(atPath: card.url.appendingPathComponent("PRIVATE/M4ROOT/THMBNL/C0002T01.JPG").path))
    }

    func testFullCleanResetsImageDatabase() throws {
        let card = try makeSonyCard()
        let drive = try TempDir()
        var job = CopyPlanner.plan(scan: try MediaScanner.scan(root: card.url), shoot: "T", cardID: UUID(), cardName: "C",
                                   driveID: UUID(), driveName: "D", destinationFolder: "Out", layout: LayoutOptions())
        job = CopyEngine(job: job, sourceRoot: card.url, destinationRoot: drive.url, store: nil).run { _ in }
        XCTAssertEqual(job.state, .verified)
        _ = CardCleaner.deleteVerifiedFiles(of: job, cardRoot: card.url)

        let r = CameraDatabase.repair(cardRoot: card.url)
        XCTAssertEqual(r.clipEntriesRemoved, 2)
        XCTAssertTrue(r.imageDatabaseReset)
        let xml = try String(contentsOf: card.url.appendingPathComponent("PRIVATE/M4ROOT/MEDIAPRO.XML"), encoding: .utf8)
        XCTAssertTrue(xml.contains("<Contents>\n\t</Contents>"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: card.url.appendingPathComponent("AVF_INFO").path), [])
    }

    func testWipeWithoutCopyEmptiesCardAndDatabase() throws {
        let card = try makeSonyCard()
        let scan = try MediaScanner.scan(root: card.url)
        let r = CardCleaner.deleteScannedFiles(scan.files, cardRoot: card.url)
        XCTAssertEqual(r.deleted, scan.files.count)
        XCTAssertTrue(r.skipped.isEmpty)
        XCTAssertTrue(try MediaScanner.scan(root: card.url).files.isEmpty)

        let db = CameraDatabase.repair(cardRoot: card.url)
        XCTAssertEqual(db.clipEntriesRemoved, 2)
        XCTAssertTrue(db.imageDatabaseReset)
        // Camera files stay.
        XCTAssertTrue(FileManager.default.fileExists(atPath: card.url.appendingPathComponent("PRIVATE/M4ROOT/MEDIAPRO.XML").path))
    }

    func testWipeSkipsFilesThatChanged() throws {
        let card = try makeSonyCard()
        let scan = try MediaScanner.scan(root: card.url)
        try card.write("DCIM/100MSDCF/DSC00001.ARW", bytes: 4321) // changed after the scan
        let r = CardCleaner.deleteScannedFiles(scan.files, cardRoot: card.url)
        XCTAssertEqual(r.skipped, ["DCIM/100MSDCF/DSC00001.ARW"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: card.url.appendingPathComponent("DCIM/100MSDCF/DSC00001.ARW").path))
    }

    func testNoSonyFilesIsANoOp() throws {
        let card = try TempDir()
        try card.write("DCIM/100CANON/IMG_0001.CR3", bytes: 100)
        XCTAssertFalse(CameraDatabase.repair(cardRoot: card.url).changedAnything)
    }
}

// MARK: - Helpers

final class TempDir {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("backer-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ rel: String, bytes: Int) throws {
        let file = url.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(count: bytes)
        data.withUnsafeMutableBytes { p in
            for i in 0..<bytes { p[i] = UInt8(truncatingIfNeeded: i &* 31 &+ rel.count) }
        }
        try data.write(to: file)
    }
}
