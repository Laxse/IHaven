import CoreGraphics
import Foundation
import XCTest
@testable import IHavenApp

final class NewFeaturesTests: XCTestCase {
    func testWallpaperEffectClampingAndIdentity() {
        XCTAssertTrue(WallpaperEffect.none.isIdentity)

        let clamped = WallpaperEffect(menuBarScrim: true, dimAmount: 1.5, blurRadius: 99)
        XCTAssertFalse(clamped.isIdentity)
        XCTAssertEqual(clamped.dimAmount, 0.6, accuracy: 0.0001)
        XCTAssertEqual(clamped.blurRadius, 24, accuracy: 0.0001)
        XCTAssertEqual(clamped.cacheSignature, "s1-d60-b240")
    }

    func testAppearanceWallpaperPairCompleteness() {
        var pair = AppearanceWallpaperPair()
        XCTAssertFalse(pair.isComplete)
        pair.lightPath = "/tmp/light.jpg"
        XCTAssertFalse(pair.isComplete)
        pair.darkPath = "/tmp/dark.jpg"
        XCTAssertTrue(pair.isComplete)
    }

    func testVisionSubjectAlignmentClampsWithinBounds() {
        let base = WallpaperCropRect.centered(in: CGSize(width: 1000, height: 2000), aspect: 1.6)
        let topAligned = VisionWallpaperAnalyzer.align(base, aroundX: 0.5, focusY: 0.05)
        XCTAssertEqual(topAligned.y, 0, accuracy: 0.0001)
        XCTAssertEqual(topAligned.width, base.width, accuracy: 0.0001)
        XCTAssertEqual(topAligned.height, base.height, accuracy: 0.0001)

        let bottomAligned = VisionWallpaperAnalyzer.align(base, aroundX: 0.5, focusY: 0.95)
        XCTAssertEqual(bottomAligned.y + bottomAligned.height, 1.0, accuracy: 0.0001)
    }

    func testWatchFolderScanFiltersSupportedImagesOnly() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ihaven-watch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        try Data([0x01]).write(to: dir.appendingPathComponent("b.png"))
        try Data([0x01]).write(to: dir.appendingPathComponent("a.jpg"))
        try Data([0x01]).write(to: dir.appendingPathComponent("note.txt"))
        try Data([0x01]).write(to: dir.appendingPathComponent("clip.mp4"))

        let service = WatchFolderService()
        let snapshot = service.scanOnce(folder: dir)
        XCTAssertEqual(snapshot.imageFiles.map(\.lastPathComponent), ["a.jpg", "b.png"])
    }
}
