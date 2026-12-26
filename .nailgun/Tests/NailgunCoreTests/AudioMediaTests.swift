import Foundation
import Testing

@testable import NailgunCore

@Suite struct AudioMediaTests {
  @Test func offersThePausedPlayersTheOneResumedFirstFirst() {
    #expect(MediaPlayback.resumeOptions([.music, .brave, .nowPlaying]) == [.nowPlaying, .brave, .music])
    #expect(MediaPlayback.resumeOptions([.music]) == [.music])
    #expect(MediaPlayback.resumeOptions([]) == [])
  }

  @Test func resumesTheOnlyPausedPlayer() {
    #expect(MediaPlayback.resumeChoice([.brave]) == .brave)
  }

  @Test func resumesMusicWhenItWasTheOnlyPausedPlayer() {
    #expect(MediaPlayback.resumeChoice([.music]) == .music)
  }

  @Test func resumesTheOtherPlayerWhenMusicWasPausedWithIt() {
    #expect(MediaPlayback.resumeChoice([.music, .brave]) == .brave)
  }

  @Test func resumesMusicAtOnceWhenItWasTheOnlyPausedPlayerAndNothingPlays() {
    #expect(MediaPlayback.resumesMusicAtOnce(lastPaused: [.music], state: PlayersState(music: false)))
  }

  @Test func pausesFirstWhenSomethingPlays() {
    #expect(!MediaPlayback.resumesMusicAtOnce(lastPaused: [.music], state: PlayersState(music: true)))
    #expect(
      !MediaPlayback.resumesMusicAtOnce(
        lastPaused: [.music], state: PlayersState(music: false, nowPlaying: "com.brave.Browser")))
  }

  @Test func pausesFirstWhenMoreThanMusicWasPaused() {
    #expect(!MediaPlayback.resumesMusicAtOnce(lastPaused: [.music, .brave], state: PlayersState(music: false)))
    #expect(!MediaPlayback.resumesMusicAtOnce(lastPaused: [], state: PlayersState(music: false)))
  }

  @Test func prefersTheNowPlayingSessionOverOtherPlayers() {
    #expect(MediaPlayback.resumeChoice([.brave, .music, .nowPlaying]) == .nowPlaying)
  }

  @Test func resumesNothingWhenNothingWasPaused() {
    #expect(MediaPlayback.resumeChoice([]) == nil)
  }

  @Test func keepsThePlayerStartedLast() {
    #expect(MediaPlayback.keepChoice([.nowPlaying, .brave], recent: .nowPlaying) == .nowPlaying)
  }

  @Test func keepsAnotherPlayerOverMusicStartedLast() {
    #expect(MediaPlayback.keepChoice([.music, .brave], recent: .music) == .brave)
  }

  @Test func keepsAnotherPlayerOverMusicWithoutRecentPlayer() {
    #expect(MediaPlayback.keepChoice([.music, .brave], recent: nil) == .brave)
  }

  @Test func keepsMusicWhenItIsTheOnlyPlayer() {
    #expect(MediaPlayback.keepChoice([.music], recent: .music) == .music)
  }

  @Test func mapsTheNowPlayingAppToItsPlayer() {
    #expect(MediaPlayback.sourceOf(bundleID: "com.brave.Browser") == .brave)
    #expect(MediaPlayback.sourceOf(bundleID: "com.apple.Music") == .music)
    #expect(MediaPlayback.sourceOf(bundleID: "com.apple.podcasts") == .nowPlaying)
  }

  @Test func decodesTheNowPlayingSession() {
    let json = Data(#"{"playing":true,"bundleIdentifier":"com.brave.Browser","title":"x"}"#.utf8)
    #expect(
      MediaPlayback.decodeNowPlaying(json)
        == NowPlaying(playing: true, bundleIdentifier: "com.brave.Browser", title: "x"))
  }

  @Test func decodesNothingPlayingAsNil() {
    #expect(MediaPlayback.decodeNowPlaying(Data("null".utf8)) == nil)
    #expect(MediaPlayback.decodeNowPlaying(Data("not json".utf8)) == nil)
  }

  @Test func decodesTheNowPlayingStreamUpdates() {
    let line = #"{"type":"data","diff":false,"payload":{"playing":true,"bundleIdentifier":"com.apple.Music"}}"#
    #expect(
      MediaPlayback.decodeStreamLine(line) == NowPlaying(playing: true, bundleIdentifier: "com.apple.Music"))
    #expect(MediaPlayback.decodeStreamLine(#"{"type":"data","diff":false,"payload":{}}"#) == NowPlaying())
    #expect(MediaPlayback.decodeStreamLine("not json") == nil)
  }

  @Test func pausesAnotherAppThroughTheNowPlayingSession() {
    let current = NowPlaying(playing: true, bundleIdentifier: "com.apple.Safari")
    #expect(MediaPlayback.shouldPauseNowPlaying(current, bravePaused: nil))
  }

  @Test func leavesMusicToItsOwnPause() {
    let current = NowPlaying(playing: true, bundleIdentifier: "com.apple.Music")
    #expect(!MediaPlayback.shouldPauseNowPlaying(current, bravePaused: nil))
  }

  @Test func leavesBraveToItsTabsWhenTheyWerePaused() {
    let current = NowPlaying(playing: true, bundleIdentifier: "com.brave.Browser")
    #expect(!MediaPlayback.shouldPauseNowPlaying(current, bravePaused: 1))
    #expect(MediaPlayback.shouldPauseNowPlaying(current, bravePaused: nil))
  }

  @Test func pausesBraveThroughNowPlayingWhenItsTabsPausedNothing() {
    // e.g. a YouTube video embedded in another site's page, which the tabs' scripts cannot reach.
    let current = NowPlaying(playing: true, bundleIdentifier: "com.brave.Browser")
    #expect(MediaPlayback.shouldPauseNowPlaying(current, bravePaused: 0))
  }

  @Test func doesNotPauseASessionThatIsNotPlaying() {
    #expect(!MediaPlayback.shouldPauseNowPlaying(NowPlaying(playing: false), bravePaused: nil))
    #expect(!MediaPlayback.shouldPauseNowPlaying(nil, bravePaused: nil))
  }

  @Test func resumesTheNowPlayingSessionOrMusicWithoutAPausedPlayer() {
    #expect(MediaPlayback.sourceToResume(nil, current: NowPlaying(bundleIdentifier: "x")) == .nowPlaying)
    #expect(MediaPlayback.sourceToResume(nil, current: nil) == .music)
    #expect(MediaPlayback.sourceToResume(.brave, current: nil) == .brave)
  }

  @Test func scriptsCarryThePauseID() {
    #expect(MediaPlayback.pauseScript(id: "42").contains("dataset.nailgunPaused = '42'"))
    #expect(MediaPlayback.playScript(id: "42").contains("=== '42'"))
  }

  @Test func raisesTheVolumeRoundingUp() {
    #expect(AudioPolicy.volumeChange(current: 20.2, by: 5) == .set(26))
  }

  @Test func mutesAtOrBelowZero() {
    #expect(AudioPolicy.volumeChange(current: 3, by: -5) == .mute)
    #expect(AudioPolicy.volumeChange(current: 50, by: -100) == .mute)
  }

  @Test func capsTheVolumeAtOneHundred() {
    #expect(AudioPolicy.volumeChange(current: 98, by: 5) == .set(100))
  }

  @Test func usesTheConfiguredVolumeOrTheFallback() {
    #expect(AudioPolicy.defaultVolume(of: "DAC", volumes: ["DAC": 100]) == 100)
    #expect(AudioPolicy.defaultVolume(of: "Other", volumes: ["DAC": 100]) == 15)
  }

  @Test func keepsTheConnectedDevicesInPriorityOrder() {
    #expect(
      AudioPolicy.connected(priority: ["A", "B", "C"], available: ["C", "A", "Z"]) == ["A", "C"])
  }

  @Test func detectsASilencedOutput() {
    #expect(AudioPolicy.isSilenced(muted: true, volume: 50))
    #expect(AudioPolicy.isSilenced(muted: false, volume: 0))
    #expect(!AudioPolicy.isSilenced(muted: false, volume: nil))
    #expect(!AudioPolicy.isSilenced(muted: false, volume: 10))
  }

  @Test func findsAPriorityDeviceSpelledOtherwise() {
    let available = ["MacBook Pro Microphone", "RØDE VideoMic GO II", "AirPods Pro"]
    #expect(
      AudioPolicy.connected(priority: ["RODE VideoMic GO II", "MacBook Pro Microphone"], available: available) == [
        "RØDE VideoMic GO II", "MacBook Pro Microphone",
      ])
    #expect(AudioPolicy.connected(priority: ["røde videomic go 2"], available: available).isEmpty)
  }

  @Test func ranksThePriorityDevicesAboveOne() {
    let priority = ["RØDE VideoMic GO II", "Samson Q2U Microphone", "MacBook Pro Microphone"]
    let available = ["MacBook Pro Microphone", "RØDE VideoMic GO II", "AirPods Pro"]
    #expect(
      AudioPolicy.ranking(above: "MacBook Pro Microphone", priority: priority, available: available) == [
        "RØDE VideoMic GO II"
      ])
    #expect(AudioPolicy.ranking(above: "AirPods Pro", priority: priority, available: available).count == 2)
    #expect(AudioPolicy.ranking(above: "RØDE VideoMic GO II", priority: priority, available: available).isEmpty)
  }

  @Test func scriptsBraveOnlyWhenItsSessionPlays() {
    let brave = MediaPlayback.braveBundleID
    #expect(MediaPlayback.braveTarget(nil) == .every)
    #expect(MediaPlayback.braveTarget([]) == .skip)
    #expect(
      MediaPlayback.braveTarget([MediaSession(bundleIdentifier: brave, title: "A video", playbackRate: 0)]) == .skip)
    #expect(
      MediaPlayback.braveTarget([MediaSession(bundleIdentifier: brave, title: "A video", playbackRate: 1)])
        == .title("A video"))
    #expect(MediaPlayback.braveTarget([MediaSession(bundleIdentifier: brave, title: "", playbackRate: 1)]) == .every)
  }

  @Test func picksTheBraveTabsTitledAfterTheMedia() {
    let video = BrowserTab(window: 1, index: 2, title: "A video - YouTube", url: "https://youtube.com/watch")
    let other = BrowserTab(window: 1, index: 1, title: "Inbox", url: "https://mail.example.com")
    #expect(MediaPlayback.tabs([other, video], for: .title("A video")) == [video])
    #expect(MediaPlayback.tabs([other, video], for: .title("Elsewhere")) == [other, video])
    #expect(MediaPlayback.tabs([other, video], for: .skip).isEmpty)
    #expect(MediaPlayback.tabs([other, video], for: .every) == [other, video])
  }
}
