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

  /// Prints one table of the events the machines handle, each `global` or `per machine`, at once, then in it the values
  /// each machine lists for their arguments (`MeshEventInfo.Argument.listedBy`), e.g. its jobs, as it answers.
  static func listEventTypes(socketPath: String) throws -> Int32 {
    let spinner = Spinner.start("the events of the mesh")
    defer { spinner?.stop() }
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
    let sorted = infos.keys.sorted()
    let header = eventTypesHeader
    let rows = sorted.map { event in
      let info = infos[event]!
      let arguments = info.arguments.map(argumentText)
      return [
        event, scope(info), arguments.isEmpty ? "-" : arguments.joined(separator: " "),
        machinesText(machines[event]), info.summary, "-",
      ]
    }
    let listed = sorted.filter { infos[$0]!.arguments.contains { $0.listedBy != nil } }
    let valueRows = listed.flatMap { event in
      infos[event]!.arguments.filter { $0.listedBy != nil }.flatMap { argument in
        (machines[event] ?? []).map { [event, scope(infos[event]!), argumentText(argument), $0, "-", ""] }
      }
    }
    let widths = TextTable.widths([header] + rows + valueRows)
    spinner?.stop()
    print(([header] + rows).map { TextTable.line($0, widths: widths) }.joined(separator: "\n"))
    fflush(nil)
    var asked = Set<String>()
    for event in listed {
      for argument in infos[event]!.arguments {
        guard let listing = argument.listedBy else {
          continue
        }
        for machine in (machines[event] ?? []).sorted() {
          let key = "\(machine) \(listing) \((argument.listedWith ?? []).joined(separator: " "))"
          guard asked.insert(key).inserted else {
            continue
          }
          spinner?.update("\(listing) of \(machine)")
          let answers = try request(
            listing, arguments: argument.listedWith ?? [], to: machine, socketPath: socketPath, timeout: 10)
          spinner?.stop()
          for line in answers.filter({ $0.from == machine }).flatMap({ $0.arguments ?? [] }) {
            print(
              TextTable.line(
                [event, scope(infos[event]!), argumentText(argument), machine, "-", line], widths: widths))
          }
          fflush(nil)
        }
      }
    }
    return 0
  }

  /// The columns of `mesh list-event-types`, `-` where one does not apply.
  static let eventTypesHeader = ["EVENT", "SCOPE", "ARGUMENTS", "MACHINES", "SUMMARY", "VALUE"]

  private static func argumentText(_ argument: MeshEventInfo.Argument) -> String {
    return argument.optional ? "[\(argument.name)]" : "<\(argument.name)>"
  }

  /// `per machine` for an event taking a value each machine lists, e.g. its jobs, else `global`.
  static func scope(_ info: MeshEventInfo) -> String {
    return info.arguments.contains { $0.listedBy != nil } ? "per machine" : "global"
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
  package static func request(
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
