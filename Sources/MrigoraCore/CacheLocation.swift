import Foundation

/// A well-known toolchain cache folder under the user's home directory.
public struct CacheLocation: Hashable, Sendable, Identifiable {
    /// How Mrigora may clean a cache.
    public enum Cleanup: Sendable {
        /// Regenerated automatically; safe to move to the Trash.
        case trash
        /// Holds things you may still need; only shown in Finder for review.
        case revealOnly
    }

    public let id: String
    public let name: String
    public let tool: String
    /// Path relative to the home directory.
    public let relativePath: String
    /// One line on what is inside and what happens after cleaning.
    public let explanation: String
    public let cleanup: Cleanup

    public func url(home: URL) -> URL {
        home.appendingPathComponent(relativePath, isDirectory: true)
    }
}

extension CacheLocation {
    public static let catalog: [CacheLocation] = [
        .init(id: "xcode-derived-data", name: "DerivedData", tool: "Xcode",
              relativePath: "Library/Developer/Xcode/DerivedData",
              explanation: "Build products and indexes. Xcode rebuilds them on the next build.",
              cleanup: .trash),
        .init(id: "xcode-device-support", name: "iOS DeviceSupport", tool: "Xcode",
              relativePath: "Library/Developer/Xcode/iOS DeviceSupport",
              explanation: "Debug symbols for devices you've connected. Re-copied when you plug one in.",
              cleanup: .trash),
        .init(id: "xcode-archives", name: "Archives", tool: "Xcode",
              relativePath: "Library/Developer/Xcode/Archives",
              explanation: "Release builds and their dSYMs, needed to read crash reports. Review before removing.",
              cleanup: .revealOnly),
        .init(id: "simulator-caches", name: "Simulator caches", tool: "Simulator",
              relativePath: "Library/Developer/CoreSimulator/Caches",
              explanation: "Simulator dyld and runtime caches. Rebuilt when a simulator boots.",
              cleanup: .trash),
        .init(id: "simulator-devices", name: "Simulator devices", tool: "Simulator",
              relativePath: "Library/Developer/CoreSimulator/Devices",
              explanation: "Every simulator and its app data. Delete unused ones from Xcode › Devices and Simulators.",
              cleanup: .revealOnly),
        .init(id: "npm", name: "npm cache", tool: "npm",
              relativePath: ".npm/_cacache",
              explanation: "Downloaded package tarballs. npm fetches them again when needed.",
              cleanup: .trash),
        .init(id: "pnpm", name: "pnpm store", tool: "pnpm",
              relativePath: "Library/pnpm/store",
              explanation: "Shared package store. Projects re-link packages on the next install.",
              cleanup: .trash),
        .init(id: "yarn", name: "Yarn cache", tool: "Yarn",
              relativePath: "Library/Caches/Yarn",
              explanation: "Downloaded packages. Yarn fetches them again when needed.",
              cleanup: .trash),
        .init(id: "pip", name: "pip cache", tool: "pip",
              relativePath: "Library/Caches/pip",
              explanation: "Downloaded wheels and HTTP responses. pip downloads again when needed.",
              cleanup: .trash),
        .init(id: "homebrew", name: "Homebrew downloads", tool: "Homebrew",
              relativePath: "Library/Caches/Homebrew",
              explanation: "Installer downloads for formulae already installed.",
              cleanup: .trash),
        .init(id: "cocoapods", name: "CocoaPods cache", tool: "CocoaPods",
              relativePath: "Library/Caches/CocoaPods",
              explanation: "Downloaded pod sources. Fetched again on the next pod install.",
              cleanup: .trash),
        .init(id: "gradle", name: "Gradle caches", tool: "Gradle",
              relativePath: ".gradle/caches",
              explanation: "Dependencies and build caches. Gradle downloads them again on the next build.",
              cleanup: .trash),
        .init(id: "cargo", name: "Cargo downloads", tool: "Cargo",
              relativePath: ".cargo/registry/cache",
              explanation: "Downloaded crate archives. Cargo fetches them again when needed.",
              cleanup: .trash),
    ]
}

/// A cache that exists on this Mac, with its measured size.
public struct CacheEntry: Hashable, Sendable, Identifiable {
    public let location: CacheLocation
    public let url: URL
    public let bytes: Int64

    public var id: String { location.id }

    public init(location: CacheLocation, url: URL, bytes: Int64) {
        self.location = location
        self.url = url
        self.bytes = bytes
    }
}
