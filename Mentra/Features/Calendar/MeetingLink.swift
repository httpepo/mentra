import Foundation

struct MeetingLink: Hashable {
    var url: URL
    var service: String

    private static let services: [(name: String, host: String, paths: [String])] = [
        ("Google Meet", "meet.google.com", ["-"]),
        ("Zoom", "zoom.us", ["/j/", "/my/", "/s/", "/w/"]),
        ("Zoom", "zoomgov.com", ["/j/", "/my/", "/s/", "/w/"]),
        ("Teams", "teams.microsoft.com", ["/l/meetup-join/", "/meet/"]),
        ("Teams", "teams.live.com", ["/meet/"]),
        ("Webex", "webex.com", ["/j.php", "/meet/", "/join/", "/meeting/"]),
        ("FaceTime", "facetime.apple.com", ["/join"]),
    ]
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func first(in texts: [String?]) -> MeetingLink? {
        for text in texts.compactMap(\.self) where services.contains(where: { text.range(of: $0.host, options: .caseInsensitive) != nil }) {
            for link in links(in: text) { if let meeting = MeetingLink(link) { return meeting } }
        }
        return nil
    }

    private init?(_ link: URL) {
        let url = Self.unwrapped(link)
        guard let host = url.host()?.lowercased(),
              let service = Self.services.first(where: { service in
                  (host == service.host || host.hasSuffix("." + service.host)) && service.paths.contains { url.path().contains($0) }
              }) else { return nil }
        self.url = url
        self.service = service.name
    }

    private static func links(in text: String) -> [URL] {
        detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
    }

    private static func unwrapped(_ link: URL) -> URL {
        guard link.host()?.hasSuffix("safelinks.protection.outlook.com") == true,
              let target = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value
        else { return link }
        return URL(string: target) ?? link
    }
}
