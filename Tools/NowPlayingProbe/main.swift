import AppKit
import MediaPlayer
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let center = MPNowPlayingInfoCenter.default()
let cc = MPRemoteCommandCenter.shared()
cc.playCommand.addTarget { _ in .success }
cc.pauseCommand.addTarget { _ in .success }
cc.togglePlayPauseCommand.addTarget { _ in .success }
center.nowPlayingInfo = [
  MPMediaItemPropertyTitle: "Mentra Probe Song",
  MPMediaItemPropertyArtist: "Probe Artist",
  MPMediaItemPropertyPlaybackDuration: 200.0,
  MPNowPlayingInfoPropertyElapsedPlaybackTime: 12.0,
  MPNowPlayingInfoPropertyPlaybackRate: 1.0,
]
center.playbackState = .playing
print("publishing"); fflush(stdout)
DispatchQueue.main.asyncAfter(deadline: .now() + 25) { exit(0) }
app.run()
