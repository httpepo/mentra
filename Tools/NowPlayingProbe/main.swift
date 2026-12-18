import AppKit
import MediaPlayer

// Publishes a silent fake track as the system Now Playing item and prints every remote command it receives,
// so the Now Playing bridge and Mentra's commands can be checked without playing audio.
// Usage: NowPlayingProbe [seconds to stay up, default 25] [--artwork]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let center = MPNowPlayingInfoCenter.default()
let cc = MPRemoteCommandCenter.shared()
let arguments = CommandLine.arguments.dropFirst()
let lifetime = arguments.first.flatMap(Double.init) ?? 25

/// A 300 pt square in orange and magenta, so artwork and its song color can be checked too.
let artwork = arguments.contains("--artwork") ? MPMediaItemArtwork(boundsSize: CGSize(width: 300, height: 300)) { size in
  NSImage(size: size, flipped: false) { rect in
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.45, blue: 0.1, alpha: 1),
               ending: NSColor(srgbRed: 0.75, green: 0.1, blue: 0.55, alpha: 1))?.draw(in: rect, angle: -45)
    return true
  }
} : nil

var isPlaying = true
var elapsed = 12.0
var elapsedAt = Date()

func publish() {
  var info: [String: Any] = [
    MPMediaItemPropertyTitle: "Mentra Probe Song",
    MPMediaItemPropertyArtist: "Probe Artist",
    MPMediaItemPropertyPlaybackDuration: 200.0,
    MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
    MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
  ]
  info[MPMediaItemPropertyArtwork] = artwork
  center.nowPlayingInfo = info
  center.playbackState = isPlaying ? .playing : .paused
}

func setPlaying(_ playing: Bool) {
  if isPlaying { elapsed += Date().timeIntervalSince(elapsedAt) }
  elapsedAt = Date()
  isPlaying = playing
  publish()
}

func handle(_ command: MPRemoteCommand, _ name: String, _ apply: @escaping (MPRemoteCommandEvent) -> Void = { _ in }) {
  command.addTarget { event in
    print("command \(name)"); fflush(stdout)
    apply(event)
    return .success
  }
}

handle(cc.playCommand, "play") { _ in setPlaying(true) }
handle(cc.pauseCommand, "pause") { _ in setPlaying(false) }
handle(cc.togglePlayPauseCommand, "togglePlayPause") { _ in setPlaying(!isPlaying) }
handle(cc.nextTrackCommand, "nextTrack")
handle(cc.previousTrackCommand, "previousTrack")
handle(cc.changePlaybackPositionCommand, "changePlaybackPosition") { event in
  guard let event = event as? MPChangePlaybackPositionCommandEvent else { return }
  print("seek to \(event.positionTime)"); fflush(stdout)
  elapsed = event.positionTime
  elapsedAt = Date()
  publish()
}

publish()
print("publishing"); fflush(stdout)
DispatchQueue.main.asyncAfter(deadline: .now() + lifetime) { exit(0) }
app.run()
