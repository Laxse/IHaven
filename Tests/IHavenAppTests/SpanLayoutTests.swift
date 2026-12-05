import CoreGraphics
import XCTest
@testable import IHavenApp

final class SpanLayoutTests: XCTestCase {
    func testSideBySideIdenticalDPIScreensHaveZeroSeamError() {
        let left = SpanScreen(id: 1, origin: .zero, size: CGSize(width: 1920, height: 1080), scale: 2)
        let right = SpanScreen(id: 2, origin: CGPoint(x: 1920, y: 0), size: CGSize(width: 1920, height: 1080), scale: 2)
        let layout = SpanLayout(sourceSize: CGSize(width: 7680, height: 2160), screens: [left, right])

        XCTAssertEqual(layout.slices.count, 2)
        XCTAssertEqual(layout.seamErrorPixels, 0, accuracy: 0.001)
        XCTAssertEqual(layout.slices[0].sourceRect.maxX, layout.slices[1].sourceRect.minX, accuracy: 1)
        XCTAssertEqual(layout.slices[0].sourceRect.width, 3840, accuracy: 1)
        XCTAssertEqual(layout.slices[1].sourceRect.width, 3840, accuracy: 1)
    }

    func testMixedDPIScreensReportPositiveSeamError() {
        let retina = SpanScreen(id: 1, origin: .zero, size: CGSize(width: 1440, height: 900), scale: 2)
        let standard = SpanScreen(id: 2, origin: CGPoint(x: 1440, y: 0), size: CGSize(width: 1920, height: 1080), scale: 1)
        let layout = SpanLayout(sourceSize: CGSize(width: 5120, height: 2880), screens: [retina, standard])

        XCTAssertEqual(layout.slices.count, 2)
        XCTAssertGreaterThan(layout.seamErrorPixels, 0)
    }

    func testSingleScreenHasZeroSeamError() {
        let screen = SpanScreen(id: 1, origin: .zero, size: CGSize(width: 2560, height: 1440), scale: 2)
        let layout = SpanLayout(sourceSize: CGSize(width: 3840, height: 2160), screens: [screen])

        XCTAssertEqual(layout.slices.count, 1)
        XCTAssertEqual(layout.seamErrorPixels, 0)
        XCTAssertEqual(layout.slices[0].sourceRect.width, 3840, accuracy: 1)
        XCTAssertEqual(layout.slices[0].sourceRect.height, 2160, accuracy: 1)
    }

    func testEmptyOrDegenerateInputsReturnEmptySlices() {
        let screen = SpanScreen(id: 1, origin: .zero, size: CGSize(width: 1920, height: 1080), scale: 1)
        XCTAssertTrue(SpanLayout(sourceSize: CGSize(width: 1920, height: 1080), screens: []).slices.isEmpty)
        XCTAssertTrue(SpanLayout(sourceSize: .zero, screens: [screen]).slices.isEmpty)
        XCTAssertEqual(SpanLayout.seamError(sourceSize: .zero, screens: [screen, screen]), 0)
    }

    func testVerticallyOffsetScreensFlipYAxisCorrectly() {
        let lower = SpanScreen(id: 1, origin: CGPoint(x: 0, y: 0), size: CGSize(width: 1000, height: 1000), scale: 1)
        let upper = SpanScreen(id: 2, origin: CGPoint(x: 1000, y: 500), size: CGSize(width: 1000, height: 1000), scale: 1)
        let layout = SpanLayout(sourceSize: CGSize(width: 2000, height: 1500), screens: [lower, upper])

        XCTAssertEqual(layout.slices.count, 2)
        // AppKit 坐标 y 向上，图片像素 y 向下：upper 屏在图片坐标系中应位于更小 y（更靠上）。
        XCTAssertLessThan(layout.slices[1].sourceRect.minY, layout.slices[0].sourceRect.minY)
    }
}
