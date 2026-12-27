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

/// `nailgun apps media list [--format json|yaml]`: prints the media sessions.
package enum MediaCommand {
  static let usage = """
    Usage: nailgun apps media list [--format json|yaml] [--mesh]
      Print every app with a media session of this machine, playing (▶) or paused (⏸), with its title and artist;
      when nothing plays, the one a resume plays is marked (resumes next)
      --json  Print them as a JSON array instead, each with its state (playing or paused), machine, remote (another
              machine's) and resumesNext
      --mesh  List the sessions of every machine of the mesh, the one a resume plays picked among them all
    """

  /// Runs the `media` subcommand in `arguments`, those after `media`.
  package static func run(_ arguments: [String]) {
    let options = Set(arguments.dropFirst())
    guard arguments.first == "list", options.isSubset(of: ["--json", "--mesh"]), options.count == arguments.count - 1
    else {
      fail(usage)
    }
    do {
      let entries = try list(mesh: options.contains("--mesh"))
      if options.contains("--json") {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        OutputFormat.print(json: try encoder.encode(entries))
      } else {
        for entry in entries {
          print(entry.line)
        }
      }
    } catch {
      fail("\(error)")
    }
  }

  /// Asks this machine's daemon for its sessions and what a resume plays, with `mesh` every machine of the mesh too,
  /// at once; without a mesh node, lists this machine's sessions alone.
  static func list(mesh: Bool) throws -> [MediaListing.Entry] {
    guard let here = try? MeshCLI.status().name else {
      let name = MeshSettings.defaultName()
      return MediaListing.entries([MediaListing.Machine(name: name, sessions: try MediaSessions.list())], here: name)
    }
    nonisolated(unsafe) var replies: [[MeshMessage]] = [[], []]
    let group = DispatchGroup()
    for (index, machine) in (mesh ? [nil, here] : [here]).enumerated() {
      group.enter()
      DispatchQueue.global().async {
        replies[index] =
          (try? MeshCLI.request(MediaListing.event, to: machine, socketPath: MeshSettings.socketPath, timeout: 5)) ?? []
        group.leave()
      }
    }
    group.wait()
    var machines = replies.joined().compactMap { MediaListing.machine($0.from, reply: $0.arguments ?? []) }
    if !machines.contains(where: { $0.name == here }) {
      machines.append(MediaListing.Machine(name: here, sessions: try MediaSessions.list()))
    }
    return MediaListing.entries(machines, here: here)
  }
}
