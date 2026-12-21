import Foundation
import NailgunCore
import Testing

struct MediaSessionTests {
  @Test func parsesTheSessionsTheHelperPrints() throws {
    let json = """
      [{"album":"","artist":"Valigo","bundleIdentifier":"com.brave.Browser","displayName":"Brave Browser",
      "duration":433.4,"elapsedTime":269.7,"playbackRate":1,"processIdentifier":44170,"title":"A video"},
      {"bundleIdentifier":"com.apple.Music","displayName":"Music","processIdentifier":61729}]
      """
    let sessions = try MediaSession.parse(Data(json.utf8))
    #expect(sessions.map(\.bundleIdentifier) == ["com.brave.Browser", "com.apple.Music"])
    #expect(sessions.map(\.playing) == [true, false])
  }

  @Test func linesShowWhetherItPlaysItsAppAndItsMedia() {
    let playing = MediaSession(displayName: "Music", title: "Song", artist: "Band", playbackRate: 1)
    #expect(playing.line == "▶ Music: Song — Band")
    let paused = MediaSession(bundleIdentifier: "com.brave.Browser", title: "A video", artist: "", playbackRate: 0)
    #expect(paused.line == "⏸ com.brave.Browser: A video")
    #expect(MediaSession(displayName: "Podcasts").line == "⏸ Podcasts")
  }
}
