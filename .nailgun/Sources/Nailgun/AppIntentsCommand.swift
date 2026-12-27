import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit

/// `nailgun utils list-app-intents`: prints the App Intents of the installed Nailgun.app, which Siri and Shortcuts run.
enum AppIntentsCommand {
  /// Runs the command with its `arguments`, those after `list-app-intents`.
  static func run(_ arguments: [String]) {
    guard arguments.allSatisfy({ $0 == "--json" }) else {
      fail("Usage: nailgun utils list-app-intents [\(OutputFormat.option)]")
    }
    let intents: [AppIntentsListing.Intent]
    do {
      intents = try installed()
    } catch {
      fail("\(error)")
    }
    if arguments.contains("--json") {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      do {
        OutputFormat.print(json: try encoder.encode(intents))
      } catch {
        fail("\(error)")
      }
      return
    }
    print(
      TextTable.lines(
        header: ["INTENT", "PARAMETERS", "SIRI PHRASES", "SUMMARY"],
        intents.map { intent in
          [
            intent.title, intent.parameters.isEmpty ? "-" : intent.parameters.joined(separator: ", "),
            intent.phrases.isEmpty ? "-" : intent.phrases.map { "“\($0)”" }.joined(separator: ", "), intent.summary,
          ]
        }
      ).joined(separator: "\n"))
  }

  /// The intents of the installed Nailgun.app: this one when it runs from it.
  static func installed() throws -> [AppIntentsListing.Intent] {
    let app =
      Bundle.main.bundleURL.pathExtension == "app"
      ? Bundle.main.bundlePath : "\(NSHomeDirectory())/Applications/Nailgun.app"
    let path = AppIntentsListing.metadataPath(app: app)
    do {
      return try AppIntentsListing.intents(Data(contentsOf: URL(fileURLWithPath: path)), appName: "Nailgun")
    } catch {
      throw MeshFailure(description: "Could not read the App Intents of \(path): \(error)")
    }
  }

  /// One line per intent, its title then its Siri phrases, for an alert.
  static func summary() -> String {
    guard let intents = try? installed() else {
      return "No App Intents in this Nailgun.app"
    }
    return intents.map { intent in
      intent.title + (intent.phrases.isEmpty ? "" : ": “" + intent.phrases.joined(separator: "”, “") + "”")
    }.joined(separator: "\n")
  }
}
