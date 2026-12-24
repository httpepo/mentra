import Foundation

struct MentraRelease: Equatable {
    let version: AppVersion
    let page: URL
    let image: URL
}

enum ReleaseAPI {
    static func latest() -> URLRequest {
        var request = URLRequest(url: feed)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }

    static func parseLatest(_ data: Data, status: Int) throws -> MentraRelease {
        guard status == 200 else { throw ReleaseError("GitHub answered with status \(status).") }
        let answer = try JSONDecoder().decode(ReleaseAnswer.self, from: data)
        guard let version = AppVersion(answer.tag_name) else {
            throw ReleaseError("The tag of the latest release, \(answer.tag_name), is not a version.")
        }
        guard let image = answer.assets.first(where: { $0.name == "Mentra-\(version).dmg" }) else {
            throw ReleaseError("Release \(version) has no disk image.")
        }
        return MentraRelease(version: version, page: answer.html_url, image: image.browser_download_url)
    }

    private static var feed: URL {
        #if DEBUG
        if let feed = URL(string: Prefs.get(Prefs.updateFeed)) { return feed }
        #endif
        return URL(string: "https://api.github.com/repos/httpepo/mentra/releases/latest")!
    }
}

struct ReleaseError: LocalizedError {
    let message: String

    init(_ message: String) { self.message = message }

    var errorDescription: String? { message }
}

private struct ReleaseAnswer: Decodable {
    let tag_name: String
    let html_url: URL
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
    }
}

#if DEBUG
extension Prefs {
    static let updateFeed = PrefKey("update.feed", "")
}
#endif
