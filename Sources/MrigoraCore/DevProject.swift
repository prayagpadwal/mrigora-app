import Foundation

/// A kind of developer project, recognised by a marker file at its root.
public enum ProjectKind: String, CaseIterable, Sendable {
    case node, rust, python, gradle, xcode

    /// Files whose presence at a folder's top level identify the project.
    var markerFiles: [String] {
        switch self {
        case .node: ["package.json"]
        case .rust: ["Cargo.toml"]
        case .python: ["pyproject.toml", "requirements.txt", "setup.py"]
        case .gradle: ["build.gradle", "build.gradle.kts"]
        case .xcode: []
        }
    }

    /// Folder extensions that identify the project (Xcode has no marker file).
    var markerExtensions: [String] {
        self == .xcode ? ["xcodeproj", "xcworkspace"] : []
    }

    /// Subfolders that are regenerable and safe to move to the Trash.
    var junkFolders: [String] {
        switch self {
        case .node: ["node_modules", ".next", ".turbo", ".parcel-cache"]
        case .rust: ["target"]
        case .python: [".venv", "venv", "__pycache__", ".pytest_cache", ".mypy_cache"]
        case .gradle: ["build", ".gradle"]
        case .xcode: ["build", "DerivedData"]
        }
    }

    public var displayName: String {
        switch self {
        case .node: "Node.js"
        case .rust: "Rust"
        case .python: "Python"
        case .gradle: "Gradle"
        case .xcode: "Xcode"
        }
    }
}

/// One regenerable folder inside a project.
public struct JunkItem: Hashable, Sendable {
    public let url: URL
    public let bytes: Int64

    public init(url: URL, bytes: Int64) {
        self.url = url
        self.bytes = bytes
    }
}

/// A project folder that holds regenerable junk.
public struct DevProject: Hashable, Sendable, Identifiable {
    public let url: URL
    public let kind: ProjectKind
    public let lastModified: Date?
    public let junk: [JunkItem]

    public init(url: URL, kind: ProjectKind, lastModified: Date?, junk: [JunkItem]) {
        self.url = url
        self.kind = kind
        self.lastModified = lastModified
        self.junk = junk
    }

    public var id: URL { url }
    public var name: String { url.lastPathComponent }
    public var reclaimableBytes: Int64 { junk.reduce(0) { $0 + $1.bytes } }
}
