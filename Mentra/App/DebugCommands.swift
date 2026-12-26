#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: lets scripts drive the island and snapshot it without screen-recording access.
/// Post the distributed notification "app.mentra.debug" with a command string as its object
/// (Tools/mentra-debug.sh does this):
///
///     snapshot /path/out.png     render the first island as it is now
///     post volume|brightness|power|airPods|focus
///     expand | collapse | hover on|off | page nowPlaying|weather|agent|shelf | dismiss
///     state /path/log.txt         append the first island's state and the music player's
///     queue play|remove N | queue move N M   act on the Nth song in Up Next (1-based) as a click would;
///                                 move puts it at position M
///     key playPause|nextTrack|previousTrack|volumeUp|volumeDown|close   run a player shortcut's action on the
///                                 first island, as its key would
///     queueview on|off            show or hide the queue on the first island's Now Playing page, as its queue
///                                 button does; send it after expand, because opening the island hides the queue
///     upnext                      post the Up Next preview of the first song in Up Next now, as its timer does
///                                 10 s before the shown song hands over to it
///     transition on|off           make the shown song report an audible transition from 5 s before its position
///                                 to 5 s after it, or no transition, until the song changes
///     quality lossless|hires|atmos|none   make the shown song report that audio quality until the song changes
///     agent working|needsYou|done|end   drive a sample Claude Code session
///     drag shelf|airDrop|end      move a file drag over a drop zone of the first island, or end it
///     drop shelf|airDrop PATH[|PATH…]   drop files on a drop zone of the first island
///     shelf clear                 empty the shelf
///     lockcard on|off             show the lock-screen card as an ordinary window, where it would sit
///     artwork                     run the Apple Music access check, as opening Music settings does
///     lookup DIR|title|artist|album|seconds   look one song up for motion artwork; Apple's answers go in DIR
///     fetch FILE|/v1/...          fetch an Apple Music API path through Mentra's route into FILE
@MainActor
final class DebugCommands {
    private let hub: Hub
    private let islands: () -> [IslandWindowController]
    private var observer: NSObjectProtocol?
    private weak var followed: IslandModel?
    private var shown: Shown?
    private var changes = 0

    private struct Shown: Equatable {
        let presentation: IslandModel.Presentation
        let overlay: Overlay?
    }

    init(hub: Hub, islands: @escaping () -> [IslandWindowController]) {
        self.hub = hub
        self.islands = islands
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("app.mentra.debug"), object: nil, queue: .main
        ) { [weak self] note in
            guard let command = note.object as? String else { return }
            MainActor.assumeIsolated { self?.run(command) }
        }
        ForgottenCopy.quitInTime()
    }

    private func countChanges(of model: IslandModel) {
        followed = model
        let now = withObservationTracking {
            Shown(presentation: model.presentation, overlay: hub.overlays.current)
        } onChange: { [weak self, weak model] in
            Task { @MainActor in
                guard let self, let model, self.followed === model else { return }
                self.countChanges(of: model)
            }
        }
        if let shown, shown != now { changes += 1 }
        shown = now
    }

    private func run(_ command: String) {
        let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        let island = islands().first
        let model = island?.model
        switch parts.first {
        case "snapshot": if let model { snapshot(model, to: argument) }
        case "shot":
            let fields = argument.split(separator: " ", maxSplits: 1).map(String.init)
            let window = fields.first == "settings" ? SettingsWindowController.shared.visibleWindow : island?.window
            guard fields.count == 2, let window else { return NSLog("Mentra debug: shot needs island|settings PATH, with that window open") }
            WindowCapture.shot(of: window, to: fields[1])
        case "film":
            let fields = argument.split(separator: "|", maxSplits: 3).map(String.init)
            guard fields.count == 4, let seconds = Double(fields[1]), let framesPerSecond = Int32(fields[2]), let island else {
                return NSLog("Mentra debug: film needs FOLDER|SECONDS|FRAMES PER SECOND|COMMAND")
            }
            WindowCapture.film(island.window, into: fields[0], seconds: seconds, framesPerSecond: framesPerSecond) { [weak self] in
                self?.run(fields[3])
            }
        case "settings":
            if argument == "close" {
                SettingsWindowController.shared.visibleWindow?.performClose(nil)
            } else if let pane = SettingsPane(rawValue: argument) {
                SettingsWindowController.shared.show(pane: pane)
            } else {
                NSLog("Mentra debug: settings needs close|\(SettingsPane.allCases.map(\.rawValue).joined(separator: "|"))")
            }
        case "pref":
            let fields = argument.split(separator: " ", maxSplits: 1).map(String.init)
            guard fields.count == 2, Bundle.main.bundleIdentifier != "app.mentra.Mentra" else {
                return NSLog("Mentra debug: pref needs KEY VALUE, and never writes the user's own preferences")
            }
            UserDefaults.standard.set(Bool(fields[1]) ?? Double(fields[1]) ?? fields[1], forKey: fields[0])
        case "post":
            if let overlay = Overlay.samples.first(where: { $0.kind.rawValue == argument }) {
                hub.overlays.post(overlay, force: true)
            }
        case "dismiss": hub.overlays.dismiss()
        case "expand": model?.expand()
        case "collapse": model?.collapse()
        case "hover": model?.hoverChanged(argument == "on")
        case "page": if let page = IslandPage(rawValue: argument) { model?.page = page }
        case "agent": hub.agent.preview(Self.agentEvents(argument))
        case "drag":
            if argument == "end" {
                model?.fileDragEnded()
            } else if let zone = DropZone(rawValue: argument) {
                model?.fileDragMoved(over: zone)
            }
        case "drop":
            let fields = argument.split(separator: " ", maxSplits: 1).map(String.init)
            guard fields.count == 2, let zone = DropZone(rawValue: fields[0]) else {
                return NSLog("Mentra debug: drop needs shelf|airDrop PATH[|PATH…]")
            }
            model?.filesDropped(fields[1].split(separator: "|").map { URL(fileURLWithPath: String($0)) }, on: zone)
        case "shelf": if argument == "clear" { hub.shelf.removeAll() }
        case "lockcard": hub.lockScreen.previewCard(on: argument == "off" ? nil : NSScreen.screens.first)
        case "artwork": hub.nowPlaying.animatedArtwork.checkAccessIfNeeded()
        case "lookup":
            let fields = argument.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 5 else { return NSLog("Mentra debug: lookup needs DIR|title|artist|album|seconds") }
            hub.nowPlaying.animatedArtwork.debugLookUp(
                SongQuery(title: fields[1], artist: fields[2], album: fields[3], duration: TimeInterval(fields[4])),
                writingTo: URL(fileURLWithPath: fields[0]))
        case "fetch":
            let fields = argument.split(separator: "|", maxSplits: 1).map(String.init)
            guard fields.count == 2 else { return NSLog("Mentra debug: fetch needs FILE|PATH") }
            hub.nowPlaying.animatedArtwork.debugFetch(fields[1], writingTo: URL(fileURLWithPath: fields[0]))
        case "queue": queueCommand(argument)
        case "key":
            guard let action = PlayerAction(rawValue: argument) else {
                return NSLog("Mentra debug: key needs one of \(PlayerAction.allCases.map(\.rawValue).joined(separator: "|"))")
            }
            // Play, pause and skip go to whatever app holds Now Playing, so a scripted key never reaches the user's.
            let reachesPlayer: Set<PlayerAction> = [.playPause, .nextTrack, .previousTrack]
            guard !reachesPlayer.contains(action) || hub.nowPlaying.playback.track?.bundleID == "NowPlayingProbe" else {
                return NSLog("Mentra debug: key \(action.rawValue) acts only while NowPlayingProbe holds Now Playing")
            }
            if let model { action.perform(on: model) }
        case "shuffle", "repeat":
            guard hub.nowPlaying.playback.track?.bundleID == "NowPlayingProbe" else {
                return NSLog("Mentra debug: \(command) acts only while NowPlayingProbe holds Now Playing")
            }
            switch (parts.first, argument) {
            case ("shuffle", "press"): hub.nowPlaying.toggleShuffle()
            case ("shuffle", "on"), ("shuffle", "off"): hub.nowPlaying.perform(.shuffle(argument == "on"))
            case ("repeat", "press"): hub.nowPlaying.cycleRepeat()
            default:
                guard parts.first == "repeat", let mode = RepeatMode(rawValue: argument) else {
                    return NSLog("Mentra debug: needs shuffle press|on|off or repeat press|off|all|one")
                }
                hub.nowPlaying.perform(.repeatMode(mode))
            }
        case "calendar": if let island { CalendarDebug(service: hub.calendar, island: island).run(argument) }
        case "queueview": model?.isShowingQueue = argument == "on"
        case "upnext":
            guard let track = hub.nowPlaying.playback.track, let next = hub.nowPlaying.upNext?.items.first else {
                return NSLog("Mentra debug: upnext needs a song showing and a song after it in Up Next")
            }
            hub.overlays.post(.upNext(UpNextPreview(song: next, after: track, handover: .now + UpNextPreview.lead)),
                              force: true)
        case "transition":
            guard argument == "on" || argument == "off" else { return NSLog("Mentra debug: transition needs on|off") }
            let position = hub.nowPlaying.playback.position(at: .now)
            let mix = argument == "on" ? SongTransition(start: position - 5, end: position + 5, style: 1) : nil
            hub.nowPlaying.debugEditShownSong("transition") { track in
                track.transition = mix
                track.isInTransition = mix != nil
            }
        case "quality":
            let quality: AudioQuality?
            switch argument {
            case "lossless": quality = .lossless(bitDepth: 16, sampleRate: 44_100)
            case "hires": quality = .hiResLossless(bitDepth: 24, sampleRate: 96_000)
            case "atmos": quality = .dolbyAtmos
            case "none": quality = nil
            default: return NSLog("Mentra debug: quality needs lossless|hires|atmos|none")
            }
            hub.nowPlaying.debugEditShownSong("quality") { $0.quality = quality }
        case "update":
            switch argument {
            case "check": hub.updates.check()
            case "download": hub.updates.download()
            case "cancel": hub.updates.cancelDownload()
            case "restart": hub.updates.restart()
            default: NSLog("Mentra debug: update needs check|download|cancel|restart")
            }
        case "state":
            if let model, followed !== model { countChanges(of: model) }
            let line = (model.map { "presentation=\($0.presentation.contentID) expanded=\($0.isExpanded) hovering=\($0.isHovering) focus=\(hub.overlays.isFocusActive) shelf=\(hub.shelf.items.count) changes=\(changes) \(musicState) keyFocus=\(island?.hasKeyFocus ?? false) queueView=\($0.isShowingQueue)" } ?? "no island") + (island.map { " " + CalendarDebug(service: hub.calendar, island: $0).state } ?? "") + " update=\(updateState)\n"
            if let handle = FileHandle(forWritingAtPath: argument) ?? {
                FileManager.default.createFile(atPath: argument, contents: nil)
                return FileHandle(forWritingAtPath: argument)
            }() {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            }
        default: NSLog("Mentra debug: unknown command \(command)")
        }
    }

    /// The music player's fields of the `state` line.
    private var musicState: String {
        let nowPlaying = hub.nowPlaying
        let track = nowPlaying.playback.track
        let abilities = nowPlaying.upNext.map { upNext in
            QueueAbilities.names.filter { upNext.abilities.contains($0.ability) }.map(\.name)
        } ?? []
        let transition = track?.transition.map { String(format: "%.1f-%.1f/%d", $0.start, $0.end, $0.style) } ?? "none"
        return "playing=\(nowPlaying.playback.isPlaying) track=\"\(track?.title ?? "")\" queue=\(nowPlaying.upNext?.items.count ?? 0) "
            + "abilities=\(abilities.isEmpty ? "none" : abilities.joined(separator: ",")) "
            + "quality=\(track?.quality?.title ?? "none") transition=\(transition) "
            + "inTransition=\(track?.isInTransition ?? false) "
            + "shuffle=\(nowPlaying.modes.shuffle.map { $0 ? "on" : "off" } ?? "none") "
            + "repeat=\(nowPlaying.modes.repeatMode?.rawValue ?? "none")"
    }

    private var updateState: String {
        switch hub.updates.state {
        case .checking: "checking"
        case .checkFailed: "checkFailed"
        case .upToDate: "upToDate"
        case .available(let release): "available(\(release.version))"
        case .downloading(let release, let fraction): "downloading(\(release.version),\(Int(fraction * 100))%)"
        case .verifying(let release): "verifying(\(release.version))"
        case .ready(let staged): "ready(\(staged.release.version))"
        case .installing(let release): "installing(\(release.version))"
        case .failed(let release, let error): "failed(\(release.version),\("\(error)".prefix { $0 != "(" }))"
        }
    }

    /// `play N`, `remove N` or `move N M`, with N and M positions in Up Next counted from 1. Acts only on the queue
    /// that NowPlayingProbe publishes (items named "probe-…"): when the probe stops, the island shows the user's own
    /// player again, and a scripted command must never change the user's Up Next.
    private func queueCommand(_ argument: String) {
        let fields = argument.split(separator: " ").map(String.init)
        let items = hub.nowPlaying.upNext?.items ?? []
        guard items.allSatisfy({ $0.id.raw.hasPrefix("probe-") }) else {
            return NSLog("Mentra debug: queue acts only on NowPlayingProbe's queue, and the island shows another player's")
        }
        func song(at field: String) -> QueueItem? {
            guard let position = Int(field), items.indices.contains(position - 1) else { return nil }
            return items[position - 1]
        }
        switch fields.first {
        case "play" where fields.count == 2:
            if let song = song(at: fields[1]) { return hub.nowPlaying.perform(.play(song.id)) }
        case "remove" where fields.count == 2:
            if let song = song(at: fields[1]) { return hub.nowPlaying.perform(.remove(song.id)) }
        case "move" where fields.count == 3:
            if let song = song(at: fields[1]), let position = Int(fields[2]),
               let command = hub.nowPlaying.upNext?.move(song.id, to: position - 1) {
                return hub.nowPlaying.perform(command)
            }
        default:
            break
        }
        NSLog("Mentra debug: queue needs play|remove N or move N M, with positions among \(items.count) songs in Up Next")
    }

    /// One sample Claude Code session: `working`, `needsYou`, `done` or `end`.
    private static func agentEvents(_ step: String) -> [AgentEvent] {
        func event(_ kind: AgentEvent.Kind) -> AgentEvent {
            AgentEvent(sessionID: "debug-session", time: .now, cwd: NSHomeDirectory() + "/Developer/Mentra",
                       terminal: AgentTerminal(tty: "ttys001", bundleID: "com.apple.Terminal"), kind: kind)
        }
        switch step {
        case "working":
            return [event(.promptSubmitted),
                    event(.toolStarted(ToolUse(name: "Edit", filePath: "/tmp/IslandView.swift", command: nil, description: nil)))]
        case "needsYou": return [event(.notification(.request, message: "Claude needs your permission to use Bash"))]
        case "done": return [event(.stopped)]
        case "end": return [event(.sessionEnded)]
        default: return []
        }
    }

    private func snapshot(_ model: IslandModel, to path: String) {
        let canvas = model.metrics.canvas
        let view = ZStack(alignment: .top) {
            LinearGradient(colors: [Color(white: 0.82), Color(white: 0.62)], startPoint: .top, endPoint: .bottom)
            Color(white: 0.92).frame(height: model.metrics.notch.height)
            IslandView(model: model)
        }
        .environment(\.isDrawnByImageRenderer, true)
        .frame(width: canvas.width, height: canvas.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let url = URL(fileURLWithPath: path)
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            try? "ImageRenderer returned no image for \(model.presentation.contentID)"
                .write(to: url.appendingPathExtension("err"), atomically: true, encoding: .utf8)
            return
        }
        do { try png.write(to: url) } catch {
            try? "\(error)".write(to: url.appendingPathExtension("err"), atomically: true, encoding: .utf8)
        }
    }
}
#endif
