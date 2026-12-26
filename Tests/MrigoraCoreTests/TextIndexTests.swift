import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MrigoraCore

private let monday = Date(timeIntervalSince1970: 1_800_000_000)

private func image(_ path: String, modified: Date = monday, bytes: Int64 = 5_000,
                   type: String = "public.png") -> FileItem {
    FileItem(url: URL(fileURLWithPath: path), bytes: bytes, contentType: type,
             dateAdded: nil, lastUsed: nil, modified: modified, whereFroms: [])
}

@Suite struct TextIndexTests {
    @Test func returnsTextOnlyWhileTheFileIsUnchanged() {
        let shot = image("/Users/you/Desktop/Screenshot 1.png")
        let index = TextIndex().updating(shot, text: "Wi-Fi password: hunter2")

        #expect(index.text(for: shot) == "Wi-Fi password: hunter2")
        #expect(index.text(for: image(shot.url.path, modified: monday.addingTimeInterval(60))) == nil)
        #expect(index.text(for: image(shot.url.path, bytes: 9_999)) == nil)
    }

    @Test func scansImagesItHasNotReadYet() {
        let read = image("/a/read.png")
        let new = image("/a/new.png")
        let pdf = image("/a/doc.pdf", type: "com.adobe.pdf")
        let index = TextIndex().updating(read, text: "")

        #expect(index.needingScan([read, new, pdf]) == [new])
    }

    @Test func remembersImagesWithNoTextSoTheyAreNotReadAgain() {
        let photo = image("/a/beach.jpg", type: "public.jpeg")
        let index = TextIndex().updating(photo, text: "")

        #expect(index.needingScan([photo]).isEmpty)
        #expect(index.text(for: photo) == nil)
    }

    @Test func forgetsFilesThatAreGone() {
        let kept = image("/a/kept.png")
        let gone = image("/a/gone.png")
        let index = TextIndex().updating(kept, text: "a").updating(gone, text: "b").keeping([kept])

        #expect(index.count == 1)
        #expect(index.text(for: gone) == nil)
    }

    @Test func savesAndLoads() throws {
        let box = try Sandbox()
        let file = box.root.appendingPathComponent("text-index.json")
        let shot = image("/a/s.png")

        try TextIndex().updating(shot, text: "invoice 4821").save(to: file)

        #expect(TextIndex.load(from: file).text(for: shot) == "invoice 4821")
        #expect(TextIndex.load(from: box.root.appendingPathComponent("missing.json")).count == 0)
    }
}

@Suite struct TextSearchTests {
    @Test func findsImagesByTheTextInThem() {
        let shot = image("/a/Screenshot 2026-10-01.png")
        let query = SearchQuery(parsing: "invoice")

        #expect(query.matches(shot, text: "INVOICE #4821 due Friday"))
        #expect(!query.matches(shot, text: "boarding pass"))
        #expect(!query.matches(shot))
    }

    @Test func eachWordCanMatchTheNameOrTheText() {
        let shot = image("/a/wifi.png")
        #expect(SearchQuery(parsing: "wifi hunter2").matches(shot, text: "password hunter2"))
        #expect(!SearchQuery(parsing: "wifi router").matches(shot, text: "password hunter2"))
    }
}

/// Real Vision text recognition on a generated picture of text.
@Suite struct TextRecognizerTests {
    @Test func readsTextInAnImage() throws {
        let box = try Sandbox()
        let url = box.root.appendingPathComponent("Screenshot.png")
        try writeText("Invoice 4821 Wifi password", to: url)

        let text = try #require(TextRecognizer.text(in: url))
        #expect(text.lowercased().contains("invoice"))
        #expect(text.contains("4821"))
    }

    @Test func returnsNothingForFilesThatAreNotImages() throws {
        let box = try Sandbox()
        #expect(TextRecognizer.text(in: try box.file("notes.txt", text: "hello")) == nil)
    }

    private func writeText(_ string: String, to url: URL) throws {
        let width = 1_200, height = 300
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 64, nil)
        let attributed = NSAttributedString(string: string, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ])
        context.textPosition = CGPoint(x: 40, y: 120)
        CTLineDraw(CTLineCreateWithAttributedString(attributed), context)

        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

@Suite struct TextLanguageTests {
    private let supported = ["en-US", "fr-FR", "de-DE", "ja-JP", "zh-Hans"]

    @Test func readsInTheMacsLanguagesThatVisionKnowsWithEnglishAlways() {
        #expect(TextRecognizer.languages(preferred: ["fr-CA", "cy-GB", "ja"], supported: supported)
                == ["fr-FR", "ja-JP", "en-US"])
        #expect(TextRecognizer.languages(preferred: ["en-GB"], supported: supported) == ["en-US"])
        #expect(TextRecognizer.languages(preferred: [], supported: supported) == ["en-US"])
    }

    @Test func chineseScriptsAreMatchedByScriptNotJustLanguage() {
        #expect(TextRecognizer.languages(preferred: ["zh-Hans-CN"], supported: supported) == ["zh-Hans", "en-US"])
    }

    @Test func imagesReadBeforeLanguagesWereAddedAreReadAgainOnce() throws {
        let shot = image("/Users/you/Desktop/a.png")
        let old = #"{"entries":{"/Users/you/Desktop/a.png":{"bytes":5000,"modified":\#(monday.timeIntervalSinceReferenceDate),"text":"hello"}}}"#
        let loaded = try JSONDecoder().decode(TextIndex.self, from: Data(old.utf8))
        #expect(loaded.needingScan([shot]) == [shot])
        #expect(loaded.updating(shot, text: "bonjour").needingScan([shot]).isEmpty)
    }
}
