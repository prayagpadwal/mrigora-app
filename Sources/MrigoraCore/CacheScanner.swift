import Foundation

/// Measures the toolchain caches in `CacheLocation.catalog` that exist
/// under a home directory.
public struct CacheScanner: Sendable {
    public let home: URL
    private let catalog: [CacheLocation]
    private let sizer = DirectorySizer()

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        catalog: [CacheLocation] = CacheLocation.catalog
    ) {
        self.home = home
        self.catalog = catalog
    }

    /// Non-empty caches, largest first.
    public func scan() -> [CacheEntry] {
        catalog
            .map { location in
                let url = location.url(home: home)
                return CacheEntry(location: location, url: url, bytes: sizer.allocatedBytes(of: url))
            }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }
}
