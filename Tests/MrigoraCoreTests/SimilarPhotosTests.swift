import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MrigoraCore

private func photo(_ path: String, bytes: Int64 = 1_000, type: String = "public.jpeg") -> FileItem {
    FileItem(url: URL(fileURLWithPath: path), bytes: bytes, contentType: type,
             dateAdded: nil, lastUsed: nil, modified: nil, whereFroms: [])
}

/// Groups with fake one-number "feature prints", so distances are obvious.
private func groups(_ prints: [String: Float], items: [FileItem], exact: [DuplicateGroup] = []) -> [DuplicateGroup] {
    SimilarPhotos.groups(in: items, excluding: exact, print: { prints[$0.lastPathComponent] },
                         distance: { abs($0 - $1) })
}

@Suite struct SimilarPhotosTests {
    @Test func groupsPhotosThatLookAlike() {
        let items = [photo("/p/beach.jpg"), photo("/p/beach-edit.jpg"), photo("/p/cat.jpg")]
        let found = groups(["beach.jpg": 0, "beach-edit.jpg": 0.1, "cat.jpg": 0.9], items: items)

        #expect(found.count == 1)
        #expect(Set(found[0].files.map(\.name)) == ["beach.jpg", "beach-edit.jpg"])
    }

    @Test func chainsBurstShotsIntoOneGroup() {
        let items = (1...3).map { photo("/p/burst\($0).jpg") }
        let found = groups(["burst1.jpg": 0, "burst2.jpg": 0.2, "burst3.jpg": 0.4], items: items)

        #expect(found.count == 1)
        #expect(found[0].files.count == 3)
    }

    @Test func keepsTheLargestFileBecauseItHasTheMostDetail() {
        let items = [photo("/p/small.jpg", bytes: 200), photo("/p/full.jpg", bytes: 4_000)]
        let found = groups(["small.jpg": 0, "full.jpg": 0.1], items: items)

        #expect(found.first?.keeper.name == "full.jpg")
    }

    @Test func onlyLooksAtImages() {
        let items = [photo("/p/a.jpg"), photo("/p/a.pdf", type: "com.adobe.pdf")]
        #expect(groups(["a.jpg": 0, "a.pdf": 0], items: items).isEmpty)
    }

    @Test func leavesExactCopiesToTheExactDuplicatesList() {
        let original = photo("/p/a.jpg")
        let copy = photo("/p/a copy.jpg")
        let exact = [DuplicateGroup(id: "h", files: [original, copy])]

        #expect(groups(["a.jpg": 0, "a copy.jpg": 0], items: [original, copy], exact: exact).isEmpty)
    }

    @Test func skipsPhotosItCannotRead() {
        let items = [photo("/p/a.jpg"), photo("/p/b.jpg")]
        #expect(groups(["a.jpg": 0], items: items).isEmpty)
    }
}

/// Real Vision feature prints on generated pictures.
@Suite struct FeaturePrintTests {
    @Test func recognisesAReSavedCopyButNotADifferentPicture() throws {
        let box = try Sandbox()
        let original = box.root.appendingPathComponent("original.png")
        let copy = box.root.appendingPathComponent("resaved.jpg")
        let other = box.root.appendingPathComponent("other.png")
        try write(picture(seed: 1, size: 800), to: original, type: .png)
        // The same picture saved again as JPEG, like a HEIC/JPEG pair.
        try write(picture(seed: 1, size: 800), to: copy, type: .jpeg)
        try write(picture(seed: 2, size: 800), to: other, type: .png)

        let a = try #require(SimilarPhotos.featurePrint(of: original))
        let b = try #require(SimilarPhotos.featurePrint(of: copy))
        let c = try #require(SimilarPhotos.featurePrint(of: other))

        #expect(try #require(SimilarPhotos.distance(a, b)) < SimilarPhotos.maxDistance)
        #expect(try #require(SimilarPhotos.distance(a, c)) > SimilarPhotos.maxDistance)
    }

    @Test func returnsNilForFilesThatAreNotImages() throws {
        let box = try Sandbox()
        #expect(SimilarPhotos.featurePrint(of: try box.file("notes.txt", text: "hello")) == nil)
    }

    /// Coloured shapes laid out from a seed; the same seed at any size is the same picture.
    private func picture(seed: Int, size: Int) -> CGImage {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var state = UInt64(seed)
        func next() -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(state >> 33) / CGFloat(UInt32.max >> 1)
        }
        let scale = CGFloat(size) / 800
        context.setFillColor(CGColor(red: next(), green: next(), blue: next(), alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        for _ in 0..<12 {
            context.setFillColor(CGColor(red: next(), green: next(), blue: next(), alpha: 1))
            let rect = CGRect(x: next() * 800 * scale, y: next() * 800 * scale,
                              width: (next() * 300 + 50) * scale, height: (next() * 300 + 50) * scale)
            if seed.isMultiple(of: 2) { context.fillEllipse(in: rect) } else { context.fill(rect) }
        }
        return context.makeImage()!
    }

    private func write(_ image: CGImage, to url: URL, type: UTType) throws {
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }
}
