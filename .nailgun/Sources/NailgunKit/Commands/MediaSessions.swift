import Foundation
import NailgunCore
import NailgunFoundation

/// Lists the media sessions of the Mac with the helper built into the app's resources (`App/MediaSessions`): its
/// library, loaded into /usr/bin/perl, as MediaRemote only answers platform binaries.
package enum MediaSessions {
  enum Failure: Error, CustomStringConvertible {
    case missingHelper(String)

    var description: String {
      switch self {
      case .missingHelper(let path):
        return "The media sessions helper is missing at \(path): build the app with `mise run build`"
      }
    }
  }

  /// The resources directory of the app, `~/bin/nailgun` resolved to the binary in it.
  private static var resources: URL? {
    return Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources")
  }

  /// Returns the media sessions, playing or paused. Blocks for up to a few seconds: call off the main thread.
  package static func list() throws -> [MediaSession] {
    let script = resources?.appendingPathComponent("media-sessions.pl").path ?? "media-sessions.pl"
    let library = resources?.appendingPathComponent("media-sessions.dylib").path ?? "media-sessions.dylib"
    for path in [script, library] where !FileManager.default.fileExists(atPath: path) {
      throw Failure.missingHelper(path)
    }
    return try MediaSession.parse(Shell.run("/usr/bin/perl", [script, library]))
  }
}

/// `nailgun apps media list [--json]`: prints the media sessions.
package enum MediaCommand {
  static let usage = """
    Usage: nailgun apps media list [--json]
      Print every app with a media session, playing (▶) or paused (⏸), with its title and artist
      --json  Print them as a JSON array instead
    """

  /// Runs the `media` subcommand in `arguments`, those after `media`.
  package static func run(_ arguments: [String]) {
    guard arguments.first == "list", arguments.count <= 2, arguments.count == 1 || arguments[1] == "--json" else {
      fail(usage)
    }
    do {
      let sessions = try MediaSessions.list()
      if arguments.count == 2 {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        print(String(decoding: try encoder.encode(sessions), as: UTF8.self))
      } else {
        for session in sessions {
          print(session.line)
        }
      }
    } catch {
      fail("\(error)")
    }
  }
}
