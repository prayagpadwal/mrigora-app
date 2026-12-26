import Foundation

/// Where a downloaded file came from, read from the "where from" addresses
/// macOS records on every download.
public struct DownloadSource: Hashable, Sendable, Identifiable {
    public let name: String
    /// True for a recognised service such as Gmail, false for a plain website.
    public let isKnownService: Bool

    public var id: String { name }

    private static let services: [(name: String, domains: [String])] = [
        ("Gmail", ["mail.google.com", "mail-attachment.googleusercontent.com"]),
        ("Google Drive", ["drive.google.com", "docs.google.com", "drive.usercontent.google.com"]),
        ("ChatGPT", ["chatgpt.com", "chat.openai.com", "oaiusercontent.com"]),
        ("Claude", ["claude.ai"]),
        ("Slack", ["slack.com", "slack-edge.com", "slack-files.com"]),
        ("WhatsApp", ["whatsapp.com", "whatsapp.net"]),
        ("Telegram", ["telegram.org", "t.me"]),
        ("Discord", ["discord.com", "discordapp.com", "discordapp.net"]),
        ("X", ["x.com", "twitter.com", "twimg.com"]),
        ("GitHub", ["github.com", "githubusercontent.com"]),
        ("Canva", ["canva.com"]),
        ("Figma", ["figma.com"]),
        ("Notion", ["notion.so", "notion.site"]),
        ("Dropbox", ["dropbox.com", "dropboxusercontent.com"]),
    ]

    public static var knownServiceNames: [String] { services.map(\.name) }

    public init(name: String, isKnownService: Bool) {
        self.name = name
        self.isKnownService = isKnownService
    }

    /// Recognises a known service in any of the addresses; otherwise names
    /// the page the file was downloaded from (the last address).
    public init?(whereFroms: [String]) {
        let hosts = whereFroms.compactMap { URL(string: $0) }
            .filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
            .compactMap { $0.host?.lowercased() }
        guard let page = hosts.last else { return nil }

        for host in hosts {
            if let service = Self.services.first(where: { $0.domains.contains { Self.host(host, isIn: $0) } }) {
                self.init(name: service.name, isKnownService: true)
                return
            }
        }
        self.init(name: page.hasPrefix("www.") ? String(page.dropFirst(4)) : page, isKnownService: false)
    }

    private static func host(_ host: String, isIn domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
}
