import AppKit
import CoreAudioTypes
import MediaPlayer

// Publishes a silent fake track as the system Now Playing item and prints every remote command it receives,
// so the Now Playing bridge and Mentra's commands can be checked without playing audio.
// Usage: NowPlayingProbe [seconds to stay up, default 25] [--artwork] [--queue] [--format lossless|hires|atmos]
//        [--transition] [--elapsed SECONDS]
//
// --queue publishes five more songs as the app's playback queue, through MediaPlayer's private queue data source,
// the way Music publishes its Up Next. Playing, removing or moving a queued song from Mentra changes the queue and
// prints the command with the items MediaPlayer decoded from it. --format gives the current song an audio format,
// and --transition marks it as mixing into the next song, both in its queue item's metadata. --elapsed starts the
// song at that position instead of 12 s, such as 185 to reach the last 10 s of its 200 s soon.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let center = MPNowPlayingInfoCenter.default()
let cc = MPRemoteCommandCenter.shared()
let arguments = Array(CommandLine.arguments.dropFirst())
let lifetime = arguments.first.flatMap(Double.init) ?? 25

/// A 300 pt square in orange and magenta, so artwork and its song color can be checked too.
let artwork = arguments.contains("--artwork") ? MPMediaItemArtwork(boundsSize: CGSize(width: 300, height: 300)) { size in
  NSImage(size: size, flipped: false) { rect in
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.45, blue: 0.1, alpha: 1),
               ending: NSColor(srgbRed: 0.75, green: 0.1, blue: 0.55, alpha: 1))?.draw(in: rect, angle: -45)
    return true
  }
} : nil

struct QueuedSong {
  let id: String
  let title: String
  let artist: String
  let duration: Double
}

/// The songs the probe plays: `songs[0]` is the current one. Without --queue it is the probe song alone.
var songs = [QueuedSong(id: "probe-0", title: "Mentra Probe Song", artist: "Probe Artist", duration: 200)]
let publishesQueue = arguments.contains("--queue")
if publishesQueue {
  songs += (1...5).map { QueuedSong(id: "probe-\($0)", title: "Queued Song \($0)", artist: "Queue Artist \($0)", duration: 150 + Double($0) * 10) }
}
let format = arguments.firstIndex(of: "--format").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
let inTransition = arguments.contains("--transition")
/// With a queue data source, MediaRemote reads the current song from its queue item, not from `nowPlayingInfo`, so the
/// item carries the position and rate too. It carries no artwork, so --artwork shows only without a queue.
let usesQueueDataSource = publishesQueue || format != nil || inTransition

var isPlaying = true
var elapsed = arguments.firstIndex(of: "--elapsed").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil } ?? 12
var elapsedAt = Date()

func publish() {
  let song = songs[0]
  var info: [String: Any] = [
    MPMediaItemPropertyTitle: song.title,
    MPMediaItemPropertyArtist: song.artist,
    MPMediaItemPropertyPlaybackDuration: song.duration,
    MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
    MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
  ]
  info[MPMediaItemPropertyArtwork] = artwork
  center.nowPlayingInfo = info
  center.playbackState = isPlaying ? .playing : .paused
  if usesQueueDataSource { invalidateQueue() }
}

func currentElapsed() -> Double {
  isPlaying ? elapsed + Date().timeIntervalSince(elapsedAt) : elapsed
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

cc.changeShuffleModeCommand.currentShuffleType = .off
cc.changeRepeatModeCommand.currentRepeatType = .off
handle(cc.changeShuffleModeCommand, "changeShuffleMode") { event in
  guard let event = event as? MPChangeShuffleModeCommandEvent else { return }
  print("shuffle \(["off", "items", "collections"][event.shuffleType.rawValue])"); fflush(stdout)
  cc.changeShuffleModeCommand.currentShuffleType = event.shuffleType
  let upNext = songs.dropFirst().sorted { $0.id < $1.id }
  songs = [songs[0]] + (event.shuffleType == .off ? upNext : upNext.reversed())
  if usesQueueDataSource { invalidateQueue() }
}
handle(cc.changeRepeatModeCommand, "changeRepeatMode") { event in
  guard let event = event as? MPChangeRepeatModeCommandEvent else { return }
  print("repeat \(["off", "one", "all"][event.repeatType.rawValue])"); fflush(stdout)
  cc.changeRepeatModeCommand.currentRepeatType = event.repeatType
}

// MARK: Playback queue

/// Answers MediaPlayer's private MPNowPlayingPlaybackQueueDataSource requests: item identifiers by offset from the
/// current song, and each item by identifier. The selector names come from the system's own selector strings.
final class QueueDataSource: NSObject {
  @objc func nowPlayingInfoCenter(_ center: MPNowPlayingInfoCenter, contentItemIDsFromOffset from: Int, toOffset to: Int,
                                  nowPlayingIndex index: UnsafeMutablePointer<Int>?) -> [String] {
    let lower = max(from, 0), upper = min(to, songs.count - 1)
    index?.pointee = from <= 0 ? 0 : -1
    return lower <= upper ? songs[lower...upper].map(\.id) : []
  }

  @objc func nowPlayingInfoCenter(_ center: MPNowPlayingInfoCenter, contentItemIDForOffset offset: Int) -> String? {
    songs.indices.contains(offset) ? songs[offset].id : nil
  }

  @objc func nowPlayingInfoCenter(_ center: MPNowPlayingInfoCenter, contentItemForID identifier: String) -> MPContentItem? {
    guard let song = songs.first(where: { $0.id == identifier }),
          let itemClass = NSClassFromString("MPNowPlayingContentItem") as? MPContentItem.Type else { return nil }
    let item = itemClass.init(identifier: identifier)
    item.title = song.title
    item.setValue(song.artist, forKey: "trackArtistName")
    item.setValue(song.duration, forKey: "duration")
    guard song.id == songs[0].id else { return item }
    item.setValue(currentElapsed(), forKey: "elapsedTime")
    item.setValue(Float(isPlaying ? 1 : 0), forKey: "playbackRate")
    if let format, let formatClass = NSClassFromString("MPNowPlayingInfoAudioFormat") as? NSObject.Type {
      let (codec, sampleRate, bitDepth, spatial): (UInt32, Double, Int, Bool) = switch format {
        case "atmos": (kAudioFormatEnhancedAC3, 48_000, 0, true)
        case "hires": (kAudioFormatAppleLossless, 96_000, 24, false)
        default: (kAudioFormatAppleLossless, 44_100, 16, false)
      }
      let audioFormat = formatClass.init()
      audioFormat.setValue(codec, forKey: "codec")
      audioFormat.setValue(sampleRate, forKey: "sampleRate")
      audioFormat.setValue(bitDepth, forKey: "bitDepth")
      audioFormat.setValue(spatial, forKey: "spatialized")
      audioFormat.setValue(spatial, forKey: "multiChannel")
      item.setValue(audioFormat, forKey: "activeFormat")
    }
    if inTransition {
      item.setValue(["startTime": song.duration - 10, "endTime": song.duration - 2, "style": 1], forKey: "transitionInfo")
      item.setValue(true, forKey: "inTransition")
    }
    return item
  }
}

/// A text property of a command event, or nil when its class has none (KVC would throw).
func field(_ key: String, of event: MPRemoteCommandEvent) -> String? {
  event.responds(to: NSSelectorFromString(key)) ? event.value(forKey: key) as? String : nil
}

/// Tells MediaRemote that the queue changed, so readers ask for it again.
func invalidateQueue() {
  center.perform(NSSelectorFromString("invalidatePlaybackQueue"))
}

/// Queue commands are private MPRemoteCommandCenter properties. Each prints what MediaPlayer decoded from the
/// command's options, then changes the fake queue.
func handleQueueCommand(_ property: String, _ name: String, _ apply: @escaping (MPRemoteCommandEvent) -> Void) {
  guard let command = cc.value(forKey: property) as? MPRemoteCommand else { return print("no \(property)") }
  command.addTarget { event in
    let fields = ["contentItemID", "insertAfterContextItemID", "insertBeforeContextItemID"]
      .compactMap { key in field(key, of: event).map { "\(key)=\($0)" } }
    print("command \(name) \(fields.joined(separator: " "))"); fflush(stdout)
    apply(event)
    invalidateQueue()
    return .success
  }
}

let dataSource = QueueDataSource()
if usesQueueDataSource {
  center.setValue(dataSource, forKey: "playbackQueueDataSource")
  handleQueueCommand("playItemInQueueCommand", "playItemInQueue") { event in
    guard let id = field("contentItemID", of: event), let index = songs.firstIndex(where: { $0.id == id }) else { return }
    songs.removeFirst(index)
    elapsed = 0
    elapsedAt = Date()
    publish()
  }
  handleQueueCommand("removeFromPlaybackQueueCommand", "removeFromPlaybackQueue") { event in
    guard let id = field("contentItemID", of: event), id != songs[0].id else { return }
    songs.removeAll { $0.id == id }
  }
  handleQueueCommand("reorderQueueCommand", "reorderQueue") { event in
    guard let id = field("contentItemID", of: event), let after = field("insertAfterContextItemID", of: event),
          let from = songs.firstIndex(where: { $0.id == id }), from > 0 else { return }
    let song = songs.remove(at: from)
    songs.insert(song, at: (songs.firstIndex { $0.id == after } ?? 0) + 1)
  }
}

publish()
invalidateQueue()
print("publishing"); fflush(stdout)
DispatchQueue.main.asyncAfter(deadline: .now() + lifetime) { exit(0) }
app.run()
