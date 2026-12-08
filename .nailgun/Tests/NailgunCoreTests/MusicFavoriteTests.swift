import Foundation
import Testing

@testable import NailgunCore

@Suite struct MusicFavoriteTests {
  @Test func scriptSetsTheFavoritedPropertyOfTheCurrentTrack() {
    #expect(MusicFavorite.script().contains("set favorited of current track to true"))
  }

  @Test func messageNamesTheFavoritedTrack() {
    #expect(MusicFavorite.message(result: [false, "Artist", "Song"]) == "★ Favorited\nSong\nArtist")
  }

  @Test func messageSaysWhenTheTrackWasAlreadyAFavorite() {
    #expect(MusicFavorite.message(result: [true, "Artist", "Song"]) == "★ Already a favorite\nSong\nArtist")
  }

  @Test func messageSkipsAMissingArtist() {
    #expect(MusicFavorite.message(result: [false, nil, "Song"]) == "★ Favorited\nSong")
  }

  @Test func messageIsNilForAnUnexpectedResult() {
    #expect(MusicFavorite.message(result: ["Song"]) == nil)
  }

  @Test func braveMessageSaysTheSongWasLiked() {
    #expect(MusicFavorite.braveMessage(count: 1) == "★ Liked in Brave")
  }

  @Test func braveMessageSaysTheSongWasAlreadyLiked() {
    #expect(MusicFavorite.braveMessage(count: MusicFavorite.braveAlreadyFavorite) == "★ Already liked in Brave")
  }

  @Test func braveMessageIsNilWhenNoTabPlaysASong() {
    #expect(MusicFavorite.braveMessage(count: 0) == nil)
  }

  @Test func braveScriptLikesSpotifyYouTubeMusicAndYouTube() {
    for host in ["open.spotify.com", "music.youtube.com", "www.youtube.com"] {
      #expect(MusicFavorite.braveScript.contains("'\(host)'"))
    }
  }
}
