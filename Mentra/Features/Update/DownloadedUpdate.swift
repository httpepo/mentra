import Foundation

extension MentraRelease {
    private static let chunkSize = 256 * 1024

    @concurrent
    func download(progress: @MainActor (Double) -> Void) async throws(UpdateError) -> DownloadedUpdate {
        let folder = URL.temporaryDirectory.appending(path: "mentra-update-\(UUID().uuidString)")
        let update = DownloadedUpdate(release: self, image: folder.appending(path: "Mentra.dmg"), folder: folder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            try await write(to: update.image, progress: progress)
        } catch {
            update.discard()
            throw .download(error.localizedDescription)
        }
        return update
    }

    private func write(to file: URL, progress: @MainActor (Double) -> Void) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: image)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ReleaseError("GitHub answered with status \(status).") }

        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var chunk = Data(capacity: Self.chunkSize)
        var written = 0
        for try await byte in bytes {
            chunk.append(byte)
            guard chunk.count == Self.chunkSize else { continue }
            try handle.write(contentsOf: chunk)
            written += chunk.count
            chunk.removeAll(keepingCapacity: true)
            if response.expectedContentLength > 0 {
                await progress(Double(written) / Double(response.expectedContentLength))
            }
        }
        try handle.write(contentsOf: chunk)
    }
}

struct DownloadedUpdate {
    let release: MentraRelease
    let image: URL
    let folder: URL

    @concurrent
    func stage(replacing installedApp: URL, trust: UpdateTrust) async throws(UpdateError) -> StagedUpdate {
        defer { discard() }
        try trust.checkImage(image)
        let staging: URL
        do {
            staging = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                  appropriateFor: installedApp, create: true)
        } catch {
            throw .unpack(error.localizedDescription)
        }
        let staged = StagedUpdate(release: release, app: staging.appending(path: "Mentra.app"),
                                  installedApp: installedApp, trust: trust)
        do throws(UpdateError) {
            try copyApp(to: staged.app)
            try trust.checkApp(staged.app, version: release.version)
        } catch {
            staged.discard()
            throw error
        }
        return staged
    }

    func discard() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func copyApp(to destination: URL) throws(UpdateError) {
        let volume = folder.appending(path: "Volume")
        do {
            try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: false)
            try hdiutil("attach", "-readonly", "-nobrowse", "-mountpoint", volume.path, image.path)
            defer {
                if (try? hdiutil("detach", volume.path)) == nil {
                    try? hdiutil("detach", volume.path, "-force")
                }
            }
            try FileManager.default.copyItem(at: volume.appending(path: "Mentra.app"), to: destination)
        } catch {
            throw .unpack(error.localizedDescription)
        }
    }

    private func hdiutil(_ arguments: String...) throws {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ReleaseError(printed.split(whereSeparator: \.isNewline).last.map(String.init) ?? "hdiutil failed.")
        }
    }
}
