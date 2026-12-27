import Foundation
import MeshCore
import Testing

@testable import NailgunCore

@Suite struct MediaListingTests {
  let brave = MediaSession(bundleIdentifier: "com.brave.Browser", title: "Talk", playbackRate: 0)
  let music = MediaSession(bundleIdentifier: "com.apple.Music", title: "Song", playbackRate: 0)

  @Test func marksWhatTheMachineThatPausedLastResumesWhenNothingPlays() {
    let here = MediaListing.Machine(
      name: "mac", sessions: [music], resumes: "com.apple.Music",
      paused: MediaMesh.Paused(machine: "mac", pausedAt: Date(timeIntervalSince1970: 200), musicOnly: true))
    let other = MediaListing.Machine(
      name: "mini", sessions: [brave], resumes: "com.brave.Browser",
      paused: MediaMesh.Paused(machine: "mini", pausedAt: Date(timeIntervalSince1970: 100), musicOnly: false))
    let entries = MediaListing.entries([other, here], here: "mac")
    #expect(entries.map(\.machine) == ["mac", "mini"])
    #expect(entries.map(\.remote) == [false, true])
    #expect(entries.map(\.resumesNext) == [false, true])
    #expect(entries.map(\.state) == ["paused", "paused"])
  }

  @Test func marksNothingWhileSomethingPlays() {
    var playing = brave
    playing.playbackRate = 1
    let machine = MediaListing.Machine(
      name: "mac", sessions: [playing, music], resumes: "com.apple.Music",
      paused: MediaMesh.Paused(machine: "mac", pausedAt: Date(), musicOnly: true))
    let entries = MediaListing.entries([machine], here: "mac")
    #expect(entries.map(\.state) == ["playing", "paused"])
    #expect(!entries.contains { $0.resumesNext })
  }

  @Test func readsTheReplyItWrites() throws {
    let at = Date(timeIntervalSince1970: 300)
    let reply = MediaListing.reply(sessions: [brave], resumes: "com.brave.Browser", pausedAt: at, musicOnly: false)
    let machine = try #require(MediaListing.machine("mini", reply: reply))
    #expect(machine.sessions == [brave])
    #expect(machine.resumes == "com.brave.Browser")
    #expect(machine.paused == MediaMesh.Paused(machine: "mini", pausedAt: at, musicOnly: false))
    #expect(
      MediaListing.machine(
        "mini", reply: MediaListing.reply(sessions: [], resumes: nil, pausedAt: nil, musicOnly: false))?.paused == nil)
  }

  @Test func encodesTheStateAndMachineBesideTheSession() throws {
    let entry = MediaListing.Entry(session: brave, machine: "mini", remote: true, resumesNext: true)
    let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any]
    #expect(json?["state"] as? String == "paused")
    #expect(json?["machine"] as? String == "mini")
    #expect(json?["remote"] as? Bool == true)
    #expect(json?["title"] as? String == "Talk")
  }
}
