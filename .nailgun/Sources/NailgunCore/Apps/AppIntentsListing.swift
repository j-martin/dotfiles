import Foundation

/// The App Intents an app offers Siri and Shortcuts, read from its `Metadata.appintents/extract.actionsdata`, which
/// `appintentsmetadataprocessor` writes at build time.
public enum AppIntentsListing {
  /// An intent: its identifier, title, description, parameters and the Siri phrases running it.
  public struct Intent: Codable, Equatable, Sendable {
    public var identifier: String
    public var title: String
    public var summary: String
    public var parameters: [String]
    public var phrases: [String]

    public init(identifier: String, title: String, summary: String, parameters: [String], phrases: [String]) {
      self.identifier = identifier
      self.title = title
      self.summary = summary
      self.parameters = parameters
      self.phrases = phrases
    }
  }

  /// The metadata file of the app at `app`, a `.app` directory.
  public static func metadataPath(app: String) -> String {
    return "\(app)/Contents/Resources/Metadata.appintents/extract.actionsdata"
  }

  /// Returns the intents of the metadata `data`, sorted by title, each phrase naming the app `appName`.
  public static func intents(_ data: Data, appName: String) throws -> [Intent] {
    let metadata = try JSONDecoder().decode(Metadata.self, from: data)
    var phrases: [String: [String]] = [:]
    for shortcut in metadata.autoShortcuts ?? [] {
      phrases[shortcut.actionIdentifier, default: []] += shortcut.phraseTemplates.map {
        $0.key.replacingOccurrences(of: "${applicationName}", with: appName)
      }
    }
    return metadata.actions.values.map { action in
      Intent(
        identifier: action.identifier, title: action.title.key,
        summary: action.descriptionMetadata?.descriptionText.key ?? "",
        parameters: (action.parameters ?? []).map(\.name), phrases: phrases[action.identifier] ?? [])
    }.sorted { $0.title < $1.title }
  }

  private struct Text: Decodable {
    var key: String
  }

  private struct Metadata: Decodable {
    struct Action: Decodable {
      struct Description: Decodable {
        var descriptionText: Text
      }

      struct Parameter: Decodable {
        var name: String
      }

      var identifier: String
      var title: Text
      var descriptionMetadata: Description?
      var parameters: [Parameter]?
    }

    struct Shortcut: Decodable {
      var actionIdentifier: String
      var phraseTemplates: [Text]
    }

    var actions: [String: Action]
    var autoShortcuts: [Shortcut]?
  }
}
