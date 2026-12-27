import Foundation
import Testing

@testable import NailgunCore

@Suite struct AppIntentsListingTests {
  private let metadata = """
    {
      "actions": {
        "PauseMediaIntent": {
          "identifier": "PauseMediaIntent",
          "title": {"key": "Pause Media Everywhere", "alternatives": []},
          "descriptionMetadata": {"descriptionText": {"key": "Pauses every player.", "alternatives": []}},
          "parameters": []
        },
        "RunMeshActionIntent": {
          "identifier": "RunMeshActionIntent",
          "title": {"key": "Run a Mesh Action", "alternatives": []},
          "parameters": [{"name": "action"}, {"name": "machine"}]
        }
      },
      "autoShortcuts": [
        {"actionIdentifier": "PauseMediaIntent", "phraseTemplates": [{"key": "${applicationName} pause everything"}]}
      ]
    }
    """

  @Test func readsTheIntentsWithTheirPhrasesSortedByTitle() throws {
    let intents = try AppIntentsListing.intents(Data(metadata.utf8), appName: "Nailgun")
    #expect(
      intents == [
        AppIntentsListing.Intent(
          identifier: "PauseMediaIntent", title: "Pause Media Everywhere", summary: "Pauses every player.",
          parameters: [], phrases: ["Nailgun pause everything"]),
        AppIntentsListing.Intent(
          identifier: "RunMeshActionIntent", title: "Run a Mesh Action", summary: "",
          parameters: ["action", "machine"],
          phrases: []),
      ])
  }

  @Test func failsOnMetadataWithoutActions() {
    #expect(throws: (any Error).self) {
      try AppIntentsListing.intents(Data("{}".utf8), appName: "Nailgun")
    }
  }
}
