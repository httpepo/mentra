import Foundation

struct StagedUpdate: Equatable {
    let release: MentraRelease
    let app: URL
    let installedApp: URL
    let trust: UpdateTrust

    @concurrent
    func install() async throws(UpdateError) {
        defer { discard() }
        try trust.checkApp(app, version: release.version)
        let opener = Process()
        opener.executableURL = URL(filePath: "/bin/sh")
        opener.arguments = [
            "-c", #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done; exec /usr/bin/open "$2""#, "sh",
            String(ProcessInfo.processInfo.processIdentifier), installedApp.path,
        ]
        do {
            try opener.run()
            _ = try FileManager.default.replaceItemAt(installedApp, withItemAt: app, options: .usingNewMetadataOnly)
        } catch {
            if opener.isRunning { opener.terminate() }
            throw .install(error.localizedDescription)
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: app.deletingLastPathComponent())
    }
}
