import Foundation
import Testing
@testable import MrigoraCore

@Suite struct GridNavigationTests {
    // A 10-item grid with 4 columns:
    //  0 1 2 3
    //  4 5 6 7
    //  8 9
    private func move(_ from: Int?, _ direction: GridNavigation.Direction) -> Int? {
        GridNavigation.index(after: from, moving: direction, columns: 4, count: 10)
    }

    @Test func movesSidewaysWithinBounds() {
        #expect(move(5, .right) == 6)
        #expect(move(5, .left) == 4)
        #expect(move(0, .left) == 0)
        #expect(move(9, .right) == 9)
    }

    @Test func movesByAWholeRowUpAndDown() {
        #expect(move(5, .down) == 9)
        #expect(move(5, .up) == 1)
        #expect(move(1, .up) == 1)
    }

    @Test func downFromAShortColumnLandsOnTheLastItem() {
        #expect(move(6, .down) == 9)
    }

    @Test func startsAtTheFirstItemWhenNothingIsSelected() {
        #expect(move(nil, .right) == 0)
        #expect(move(nil, .down) == 0)
    }

    @Test func returnsNilForAnEmptyGrid() {
        #expect(GridNavigation.index(after: nil, moving: .right, columns: 4, count: 0) == nil)
    }

    @Test(arguments: [(100.0, 1), (400.0, 2), (1000.0, 4), (0.0, 1)])
    func fitsColumnsToTheWidth(width: Double, expected: Int) {
        #expect(GridNavigation.columns(fitting: width, minimumItemWidth: 190, spacing: 16) == expected)
    }
}

@Suite struct FileDetailsTests {
    @Test func formatsPixelSizeDurationAndCamera() {
        let details = FileDetails(attributes: [
            "kMDItemPixelWidth": NSNumber(value: 4032),
            "kMDItemPixelHeight": NSNumber(value: 3024),
            "kMDItemDurationSeconds": NSNumber(value: 205.4),
            "kMDItemAcquisitionMake": "Apple",
            "kMDItemAcquisitionModel": "iPhone 15 Pro",
            "kMDItemNumberOfPages": NSNumber(value: 12),
        ])

        #expect(details.rows.map(\.label) == ["Dimensions", "Duration", "Pages", "Camera"])
        #expect(details.rows.map(\.value) == ["4032 × 3024", "3:25", "12", "Apple iPhone 15 Pro"])
    }

    @Test func formatsLongDurationsWithHours() {
        let details = FileDetails(attributes: ["kMDItemDurationSeconds": NSNumber(value: 3_725)])
        #expect(details.rows.first?.value == "1:02:05")
    }

    @Test func avoidsRepeatingTheMakeInTheModel() {
        let details = FileDetails(attributes: [
            "kMDItemAcquisitionMake": "Canon", "kMDItemAcquisitionModel": "Canon EOS R6",
        ])
        #expect(details.rows.first?.value == "Canon EOS R6")
    }

    @Test func hasNoRowsWithoutMetadata() {
        #expect(FileDetails(attributes: [:]).rows.isEmpty)
    }
}

@Suite struct RangeSelectionTests {
    private let files = ["a", "b", "c", "d", "e"].map { URL(fileURLWithPath: "/x/\($0)") }

    @Test func selectsEverythingBetweenTheAnchorAndTheClickEitherWay() {
        #expect(GridNavigation.range(from: files[1], to: files[3], in: files) == Array(files[1...3]))
        #expect(GridNavigation.range(from: files[3], to: files[0], in: files) == Array(files[0...3]))
    }

    @Test func withoutAnAnchorOnlyTheClickedFileIsSelected() {
        #expect(GridNavigation.range(from: nil, to: files[2], in: files) == [files[2]])
        let gone = URL(fileURLWithPath: "/x/gone")
        #expect(GridNavigation.range(from: gone, to: files[2], in: files) == [files[2]])
    }
}

@Suite struct CardScaleTests {
    @Test func stepsUpAndDownAndStopsAtTheEnds() {
        #expect(CardScale.bigger(than: 1) == 1.25)
        #expect(CardScale.smaller(than: 1) == 0.75)
        #expect(CardScale.bigger(than: CardScale.largest) == CardScale.largest)
        #expect(CardScale.smaller(than: CardScale.smallest) == CardScale.smallest)
    }

    @Test func anOddSavedValueSnapsToTheNearestStep() {
        #expect(CardScale.bigger(than: 1.1) == 1.25)
        #expect(CardScale.clamped(9) == CardScale.largest)
        #expect(CardScale.clamped(0) == CardScale.smallest)
    }
}
