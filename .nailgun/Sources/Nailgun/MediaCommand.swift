import Foundation
import MeshCore
import NailgunCore
import NailgunFoundation
import NailgunKit

/// `nailgun media`: lists the media sessions, pauses and resumes, here or with `--mesh` on every machine of the mesh.
enum MediaCommand {
  static let usage = """
    Usage: nailgun media <list|pause|resume> [--mesh|-m]
      list [--output|-o json|yaml]  Print every app with a media session, playing (▶) or paused (⏸), with its title
                                 and artist; when nothing plays, the one a resume plays is marked (resumes next).
                                 In JSON or YAML, each has its state (playing or paused), machine, remote (another
                                 machine's) and resumesNext
      pause                      Pause every player: Music, the Brave tabs and the Now Playing session
      resume                     Resume what the last pause paused
      --mesh, -m                 On every machine of the mesh: list their sessions, pause them all, or resume on the
                                 one that paused last, Music losing to any other player
    """

  /// Seconds a machine has to pause or answer: pausing waits up to 3 seconds for a hung Brave tab.
  static let timeout = 6

  /// Runs the `media` subcommand in `arguments`, those after `media`.
  static func run(_ arguments: [String]) {
    let options = Set(arguments.dropFirst().map { $0 == "-m" ? "--mesh" : $0 })
    let allowed: Set<String> = arguments.first == "list" ? ["--json", "--mesh"] : ["--mesh"]
    guard ["list", "pause", "resume"].contains(arguments.first ?? ""), options.isSubset(of: allowed),
      options.count == arguments.count - 1
    else {
      fail(usage)
    }
    let mesh = options.contains("--mesh")
    do {
      switch arguments.first {
      case "pause":
        try pause(mesh: mesh)
      case "resume":
        try resume(mesh: mesh)
      default:
        let entries = try list(mesh: mesh)
        if options.contains("--json") {
          let encoder = JSONEncoder()
          encoder.outputFormatting = [.sortedKeys]
          OutputFormat.print(json: try encoder.encode(entries))
        } else {
          for entry in entries {
            print(entry.line)
          }
        }
      }
    } catch {
      fail("\(error)")
    }
  }

  /// This machine's name in the mesh, nil when its node does not answer, e.g. stopped.
  private static func here() -> String? {
    return try? MeshCLI.status().name
  }

  /// Sends `event` to this machine, with `mesh` to every machine too, at once, and returns the replies, this
  /// machine's first.
  private static func ask(_ event: String, here: String, mesh: Bool) -> [MeshMessage] {
    let spinner = Spinner.start(mesh ? "the replies of the mesh" : "the reply")
    defer { spinner?.stop() }
    nonisolated(unsafe) var replies: [[MeshMessage]] = [[], []]
    let group = DispatchGroup()
    for (index, machine) in (mesh ? [here, nil] : [here]).enumerated() {
      group.enter()
      DispatchQueue.global().async {
        replies[index] =
          (try? MeshCLI.request(event, to: machine, socketPath: MeshSettings.socketPath, timeout: timeout)) ?? []
        group.leave()
      }
    }
    group.wait()
    return Array(replies.joined())
  }

  /// Pauses here, with `mesh` everywhere, printing what each machine paused; without a mesh node, has the daemon
  /// pause here.
  static func pause(mesh: Bool) throws {
    guard let here = here() else {
      guard !mesh else {
        throw MeshFailure(description: "The mesh node does not answer here: `nailgun mesh start` starts it")
      }
      Daemon.postAction("media.pauseHere")
      print("Pausing here")
      return
    }
    for reply in ask(MediaMesh.pauseEvent, here: here, mesh: mesh) {
      let count = Int(reply.arguments?.first ?? "") ?? 0
      print("\(reply.from): " + (count == 0 ? "nothing playing" : "paused \(count) player" + (count == 1 ? "" : "s")))
    }
  }

  /// Resumes what the last pause paused here, with `mesh` on the machine that paused last (`MediaMesh.choose`).
  static func resume(mesh: Bool) throws {
    guard let here = here() else {
      guard !mesh else {
        throw MeshFailure(description: "The mesh node does not answer here: `nailgun mesh start` starts it")
      }
      Daemon.postAction("media.resumeHere")
      print("Resuming here")
      return
    }
    let paused = ask(MediaMesh.resumableEvent, here: here, mesh: mesh).compactMap {
      MediaMesh.paused(by: $0.from, reply: $0.arguments ?? [])
    }
    guard let machine = MediaMesh.choose(paused) else {
      print("Nothing to resume")
      return
    }
    try MeshCLI.send(MediaMesh.resumeEvent, arguments: [], to: machine)
    print("Resumed on \(machine)")
  }

  /// Asks this machine's daemon for its sessions and what a resume plays, with `mesh` every machine of the mesh too,
  /// at once; without a mesh node, lists this machine's sessions alone.
  static func list(mesh: Bool) throws -> [MediaListing.Entry] {
    return try Spinner.loading(mesh ? "the media sessions of the mesh" : "the media sessions") {
      try listSessions(mesh: mesh)
    }
  }

  private static func listSessions(mesh: Bool) throws -> [MediaListing.Entry] {
    guard let here = here() else {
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
