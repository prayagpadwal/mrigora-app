import Foundation
import Testing
@testable import MrigoraCore

@Suite struct MenuBarReadingTests {
    @Test func theChoiceSavesAndLoadsInAFixedOrder() {
        let saved = MenuBarReading.save([.battery, .processor])
        #expect(saved == "processor,battery")
        #expect(MenuBarReading.load(saved) == [.processor, .battery])
    }

    @Test func nothingSavedMeansProcessorAndMemory() {
        #expect(MenuBarReading.load(nil) == [.processor, .memory])
        #expect(MenuBarReading.load("") == [.processor, .memory])
        #expect(MenuBarReading.load("bogus,memory") == [.memory])
    }

    @Test func valuesAreShortEnoughForTheMenuBar() {
        #expect(MenuBarReading.percent(0.123) == "12%")
        #expect(MenuBarReading.percent(1.7) == "100%")
        #expect(MenuBarReading.rate(512) == "0K")
        #expect(MenuBarReading.rate(4_200) == "4K")
        #expect(MenuBarReading.rate(1_250_000) == "1.3M")
        #expect(MenuBarReading.rate(42_000_000) == "42M")
    }
}
