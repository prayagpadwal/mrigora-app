import Foundation
import Testing
import UniformTypeIdentifiers
@testable import MrigoraCore

@Suite struct FileCategoryTests {
    @Test(arguments: [
        ("public.png", FileCategory.images),
        ("public.heic", .images),
        ("com.apple.quicktime-movie", .videos),
        ("public.mpeg-4", .videos),
        ("public.mp3", .music),
        ("com.adobe.pdf", .documents),
        ("org.openxmlformats.wordprocessingml.document", .documents),
        ("public.plain-text", .documents),
        ("public.zip-archive", .archives),
        ("com.apple.disk-image-udif", .archives),
        ("com.apple.application-bundle", .apps),
    ])
    func classifiesCommonTypes(identifier: String, expected: FileCategory) throws {
        let type = try #require(UTType(identifier))
        #expect(FileCategory(type: type) == expected)
    }

    @Test(arguments: ["com.apple.log", "public.patch-file", "public.swift-source"])
    func leavesMachineWrittenTextOutOfDocuments(identifier: String) throws {
        let type = try #require(UTType(identifier))
        #expect(FileCategory(type: type) == nil)
    }

    @Test func leavesUnrelatedTypesUncategorized() throws {
        let folder = try #require(UTType("public.folder"))
        #expect(FileCategory(type: folder) == nil)
    }

    @Test func everyCategoryHasASpotlightPredicateAndSymbol() {
        for category in FileCategory.allCases {
            #expect(!category.contentTypeTrees.isEmpty)
            #expect(!category.symbol.isEmpty)
        }
    }
}

@Suite struct LibraryFilterTests {
    private let home = "/Users/you"

    @Test(arguments: [
        "/Users/you/Desktop/photo.png",
        "/Users/you/Downloads/report.pdf",
        "/Users/you/Documents/Work/plan.docx",
        "/Applications/Notes.app",
        "/Users/you/Library/CloudStorage/OneDrive-Personal/Documents/plan.pdf",
        "/Users/you/Library/CloudStorage/GoogleDrive-you@example.com/My Drive/photo.png",
        "/Users/you/Library/Mobile Documents/com~apple~CloudDocs/Notes/todo.txt",
    ])
    func keepsUserFiles(path: String) {
        #expect(LibraryFilter.isUserVisible(path: path, home: home))
    }

    @Test(arguments: [
        "/Users/you/Library/Caches/thing.png",
        "/Users/you/Library/Application Support/App/icon.png",
        "/Users/you/Library/Mobile Documents/com~apple~Pages/Documents/x.pages",
        "/Users/you/Library/CloudStorage/OneDrive-Personal/code/app/node_modules/pkg/logo.png",
        "/Users/you/.config/icon.png",
        "/Users/you/code/app/node_modules/pkg/logo.png",
        "/Users/you/code/app/.git/objects/x",
        "/Users/you/Pictures/Photos Library.photoslibrary/originals/a.heic",
        "/Users/you/Downloads/Tool.app/Contents/Resources/icon.png",
        "/System/Library/Desktop Pictures/Sonoma.heic",
    ])
    func hidesSystemAndPackageInternals(path: String) {
        #expect(!LibraryFilter.isUserVisible(path: path, home: home))
    }
}

@Suite struct FileItemTests {
    @Test func buildsFromSpotlightAttributes() throws {
        let added = Date(timeIntervalSince1970: 1_700_000_000)
        let item = try #require(FileItem(attributes: [
            "kMDItemPath": "/Users/you/Downloads/invoice.pdf",
            "kMDItemFSSize": NSNumber(value: 52_000),
            "kMDItemContentType": "com.adobe.pdf",
            "kMDItemDateAdded": added,
            "kMDItemWhereFroms": ["https://mail.google.com/mail/u/0", "https://example.com"],
        ]))

        #expect(item.name == "invoice.pdf")
        #expect(item.bytes == 52_000)
        #expect(item.category == .documents)
        #expect(item.dateAdded == added)
        #expect(item.whereFroms.first == "https://mail.google.com/mail/u/0")
    }

    @Test func normalisesTheDataVolumePrefixSpotlightReports() throws {
        let item = try #require(FileItem(attributes: [
            "kMDItemPath": "/System/Volumes/Data/Users/you/Downloads/invoice.pdf",
        ]))

        #expect(item.url.path == "/Users/you/Downloads/invoice.pdf")
        #expect(LibraryFilter.isUserVisible(path: item.url.path, home: "/Users/you"))
    }

    @Test func rejectsAttributesWithoutAPath() {
        #expect(FileItem(attributes: ["kMDItemFSSize": NSNumber(value: 1)]) == nil)
    }

    @Test func toleratesMissingOptionalAttributes() throws {
        let item = try #require(FileItem(attributes: ["kMDItemPath": "/Users/you/notes"]))

        #expect(item.bytes == 0)
        #expect(item.category == nil)
        #expect(item.whereFroms.isEmpty)
    }

    @Test func ignoresTheSyncDateWhenTheFileHasARealModifiedDate() {
        let june = Date(timeIntervalSince1970: 1_781_000_000)
        let syncedToday = Date(timeIntervalSince1970: 1_792_843_200)
        let item = FileItem(url: URL(fileURLWithPath: "/a.pdf"), bytes: 0, contentType: nil,
                            dateAdded: syncedToday, lastUsed: nil, modified: june, whereFroms: [])

        #expect(item.relevantDate == june)
    }

    @Test func prefersTheLastOpenedDateWhenItIsNewer() {
        let item = FileItem(url: URL(fileURLWithPath: "/a.pdf"), bytes: 0, contentType: nil,
                            dateAdded: Date(timeIntervalSince1970: 300),
                            lastUsed: Date(timeIntervalSince1970: 200),
                            modified: Date(timeIntervalSince1970: 100), whereFroms: [])

        #expect(item.relevantDate == Date(timeIntervalSince1970: 200))
    }

    @Test func fallsBackToTheAddedDate() {
        let item = FileItem(url: URL(fileURLWithPath: "/a.pdf"), bytes: 0, contentType: nil,
                            dateAdded: Date(timeIntervalSince1970: 300), lastUsed: nil, modified: nil,
                            whereFroms: [])

        #expect(item.relevantDate == Date(timeIntervalSince1970: 300))
    }

    @Test func sortsNewestFirstByMostRelevantDate() {
        let old = FileItem(url: URL(fileURLWithPath: "/a"), bytes: 0, contentType: nil,
                              dateAdded: Date(timeIntervalSince1970: 1), lastUsed: nil, modified: nil,
                              whereFroms: [])
        let used = FileItem(url: URL(fileURLWithPath: "/b"), bytes: 0, contentType: nil,
                               dateAdded: Date(timeIntervalSince1970: 1),
                               lastUsed: Date(timeIntervalSince1970: 100), modified: nil, whereFroms: [])

        #expect([old, used].sorted(by: FileItem.newestFirst).map(\.name) == ["b", "a"])
    }
}
