import Foundation
import MeshCore

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

extension MeshCLI {
  /// Prints each machine of the mesh with its links, this one marked, then the hosts down.
  static func list(socketPath: String) throws -> Int32 {
    let status = try status(socketPath: socketPath)
    for machine in status.machines.keys.sorted() {
      let links = status.machines[machine] ?? []
      let here = machine == status.name ? "  (this machine)" : ""
      print("\(machine)\(here)\t" + (links.isEmpty ? "no link" : "links to " + links.joined(separator: ", ")))
    }
    for host in status.unreached.keys.sorted() {
      print("\(host)\tdown, \(status.unreached[host] ?? "")")
    }
    return 0
  }

  /// Prints the events the machines handle, at once, then, as each machine answers, the values of the arguments it
  /// lists (`MeshEventInfo.Argument.listedBy`), e.g. its jobs: `<machine>  <event>  <value>`.
  static func listEventTypes(socketPath: String) throws -> Int32 {
    let here = try status(socketPath: socketPath).name
    let replies =
      try request(MeshRouter.eventsEvent, to: here, socketPath: socketPath, timeout: 10)
      + request(MeshRouter.eventsEvent, socketPath: socketPath, timeout: 10)
    var infos: [String: MeshEventInfo] = [:]
    var machines: [String: [String]] = [:]
    for reply in replies {
      for info in (reply.arguments ?? []).compactMap(MeshEventInfo.parse) {
        infos[info.event] = info
        machines[info.event, default: []].append(reply.from)
      }
    }
    let width = (infos.keys.map(\.count).max() ?? 0) + 2
    for event in infos.keys.sorted() {
      let info = infos[event]!
      let arguments = info.arguments.map { $0.optional ? "[\($0.name)]" : "<\($0.name)>" }.joined(separator: " ")
      let padded = event.padding(toLength: width, withPad: " ", startingAt: 0)
      print("\(padded)\(info.summary)\(arguments.isEmpty ? "" : " \(arguments)")  (\(machinesText(machines[event])))")
    }
    fflush(stdout)
    var asked = Set<String>()
    for event in infos.keys.sorted() {
      for argument in infos[event]!.arguments {
        guard let listing = argument.listedBy else {
          continue
        }
        for machine in (machines[event] ?? []).sorted() {
          let key = "\(machine) \(listing) \((argument.listedWith ?? []).joined(separator: " "))"
          guard asked.insert(key).inserted else {
            continue
          }
          let answers = try request(
            listing, arguments: argument.listedWith ?? [], to: machine, socketPath: socketPath, timeout: 10)
          for line in answers.filter({ $0.from == machine }).flatMap({ $0.arguments ?? [] }) {
            print("\(machine)\t\(event)\t\(line)")
          }
          fflush(stdout)
        }
      }
    }
    return 0
  }

  private static func machinesText(_ machines: [String]?) -> String {
    return (machines ?? []).sorted().joined(separator: ", ")
  }

  /// Runs `rsync` with `arguments`, each `<machine>:<path>` of a machine of the mesh reached as `<machine>.mesh`
  /// (`MeshSSHConfig`), e.g. `mesh rsync -av pi:~/notes/ ./notes/`.
  static func rsync(_ arguments: [String], socketPath: String) throws -> Int32 {
    guard !arguments.isEmpty else {
      return fail("Usage: rsync [rsync options...] <source>... <destination>, a machine's path as <machine>:<path>")
    }
    let config = (try? String(contentsOfFile: MeshSSHConfig.path, encoding: .utf8)) ?? ""
    let hosts = (try? MeshSettings.load())??.hosts.map(\.name) ?? []
    let machines = Set(MeshSSHConfig.machines(in: config) + hosts)
    let argv = ["rsync"] + meshPaths(arguments, machines: machines)
    SpaceCLI.printError(argv.joined(separator: " "))
    var cArguments = argv.map { strdup($0) } + [nil]
    execvp("rsync", &cArguments)
    return fail("Could not run rsync: \(String(cString: strerror(errno)))")
  }

  /// Returns `arguments` with each `<machine>:<path>` of `machines` as `<machine>.mesh:<path>`, options left alone.
  static func meshPaths(_ arguments: [String], machines: Set<String>) -> [String] {
    return arguments.map { argument in
      guard !argument.hasPrefix("-"), let colon = argument.firstIndex(of: ":") else {
        return argument
      }
      let machine = String(argument[..<colon])
      guard machines.contains(machine) else {
        return argument
      }
      return MeshSSHConfig.alias(machine) + argument[colon...]
    }
  }

  /// Sends `event` to every machine, or `machine`, through this machine's node, and returns the replies.
  static func request(
    _ event: String, arguments: [String] = [], to machine: String? = nil, socketPath: String, timeout: Int
  ) throws -> [MeshMessage] {
    let request = MeshMessage(
      kind: .request, from: MeshSettings.defaultName(), event: event, arguments: arguments, to: machine)
    let response = try UnixSocket.exchange(
      path: socketPath, payload: request.line(), timeout: timeout, partial: true,
      isComplete: { data in
        data.split(separator: UInt8(ascii: "\n")).contains { MeshMessage.parse(Data($0))?.kind == .done }
      })
    return response.split(separator: UInt8(ascii: "\n")).compactMap { MeshMessage.parse(Data($0)) }.filter {
      $0.kind == MeshMessage.Kind.reply
    }
  }
}
