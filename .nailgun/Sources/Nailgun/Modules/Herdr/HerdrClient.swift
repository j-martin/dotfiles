import Foundation
import MinigunCore
import NailgunCore

/// Talks to the Herdr app through its socket and runs `hc`, which block: only call it off the main thread.
final class HerdrClient {
  private let log: (String, String) -> Void
  /// When each terminal was created by address, which never changes, so `hc get` runs once per terminal.
  private var createdCache: [String: Int] = [:]
  private let createdLock = NSLock()

  private static let summariesFile = Paths.expand("~/.config/herdr-app/shared.json")
  private static let summariesKey = "jm-pane.summaries"

  /// `log` receives a message and its level.
  init(log: @escaping (String, String) -> Void) {
    self.log = log
  }

  /// Runs `program` with `arguments` and returns its output, nil and logged when it fails.
  func run(_ program: String, _ arguments: [String]) -> String? {
    do {
      return String(decoding: try Shell.run(program, arguments), as: UTF8.self)
    } catch {
      log("\(error)", "error")
      return nil
    }
  }

  private func decode<T: Decodable>(_ type: T.Type, _ program: String, _ arguments: [String]) -> T? {
    guard let output = run(program, arguments) else {
      return nil
    }
    do {
      return try JSONDecoder().decode(type, from: Data(output.utf8))
    } catch {
      log("Could not decode \(program) \(arguments.joined(separator: " ")): \(error)", "error")
      return nil
    }
  }

  /// Sends `request` to Herdr's socket and returns its answer, nil and logged when it fails or answers an error.
  private func send(_ request: [String: Any]) -> Data? {
    do {
      let response = try HerdrSocket.send(request)
      if let error = HerdrRequest.error(of: response) {
        log("Herdr \(request.keys.sorted().joined(separator: " ")) failed: \(error)", "error")
        return nil
      }
      return response
    } catch {
      log("\(error)", "error")
      return nil
    }
  }

  private func decode<T: Decodable>(_ type: T.Type, _ request: [String: Any]) -> T? {
    guard let response = send(request) else {
      return nil
    }
    do {
      return try JSONDecoder().decode(type, from: response)
    } catch {
      log("Could not decode Herdr's answer to \(request.keys.sorted()): \(error)", "error")
      return nil
    }
  }

  /// Runs `command` like `herdr-app do <command> <flags>`.
  @discardableResult
  func doCommand(_ command: String, flags: [String] = []) -> String? {
    return send(HerdrRequest.run(command, arguments: HerdrRequest.arguments(flags: flags)))
      .map { String(decoding: $0, as: UTF8.self) }
  }

  /// Runs `command` like `herdr-app do <command> <json>`, nil values of `arguments` left out.
  @discardableResult
  func doCommand(_ command: String, arguments: [String: Any?]) -> String? {
    return send(HerdrRequest.run(command, arguments: arguments.compactMapValues { $0 }))
      .map { String(decoding: $0, as: UTF8.self) }
  }

  /// Returns the spaces, tabs and terminals, like `herdr-app ls`.
  /// Opens a terminal in `folder` running `argv`, in a new tab of the Herdr space showing `space`, else in a new Herdr
  /// space named after it, and labels it `jm.space=<space>` so jm-tidy keeps it there. Returns its address, nil and
  /// logged when Herdr fails.
  func open(in space: Space, folder: String, argv: [String], layout: HerdrLayout? = nil) -> String? {
    let herdr = HerdrSpaceFinder.herdrSpace(of: space, in: layout ?? self.layout())
    let output =
      herdr?.id != nil
      ? doCommand("tab.new", arguments: ["space": herdr?.id, "folder": folder, "argv": argv])
      : doCommand("space.new", arguments: ["name": space.displayName, "folder": folder, "argv": argv])
    let decoded = output.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    guard let terminal = decoded?["terminal"] as? String else {
      log("Herdr did not open a terminal in \(space.path): \(output ?? "")", "error")
      return nil
    }
    _ = run("hc", ["label", terminal, "jm.space=\(space.path)"])
    return terminal
  }

  func layout() -> HerdrLayout? {
    return decode(HerdrLayout.self, HerdrRequest.layout)
  }

  /// Returns what the window shows, like `herdr-app status`.
  func status() -> HerdrStatus? {
    return decode(HerdrStatus.self, HerdrRequest.status)
  }

  /// Returns the terminals of `hc ls --json`.
  func hcTerminals() -> [HcTerminal]? {
    return decode(HcList.self, "hc", ["ls", "--json"])?.terminals
  }

  /// Returns the details of the terminal at `address`.
  func details(_ address: String) -> HcDetails? {
    return decode(HcDetails.self, "hc", ["get", address, "--json"])
  }

  /// Returns the working directory of the focused Herdr terminal.
  func focusedCwd() -> String? {
    guard let pane = status()?.focusedPane, let layout = layout(),
      let terminal = HerdrFinder.findPane(layout, pane: pane)
    else {
      return nil
    }
    return details(terminal.terminal)?.liveCwd
  }

  /// Returns when each agent terminal of `layout` was created by address, reading only the terminals not seen before.
  func createdTimes(_ layout: HerdrLayout, patterns: [String]) -> [String: Int] {
    createdLock.lock()
    let known = createdCache
    createdLock.unlock()
    var created: [String: Int] = [:]
    for terminal in layout.terminals where terminal.pane != nil && HerdrFinder.isAgent(terminal.app, patterns: patterns)
    {
      if let time = known[terminal.terminal] {
        created[terminal.terminal] = time
      } else if let time = details(terminal.terminal)?.createdMs {
        created[terminal.terminal] = time
      } else {
        created[terminal.terminal] = 0
      }
    }
    createdLock.lock()
    createdCache = created.filter { $0.value != 0 }
    createdLock.unlock()
    return created
  }

  /// Returns the `herdr-app ls` layout, `herdr-app status` and `hc ls --json` terminals, read in parallel.
  func snapshot() -> (layout: HerdrLayout?, status: HerdrStatus?, terminals: [HcTerminal]?) {
    var layout: HerdrLayout?
    var status: HerdrStatus?
    var terminals: [HcTerminal]?
    let group = DispatchGroup()
    DispatchQueue.global().async(group: group) { layout = self.layout() }
    DispatchQueue.global().async(group: group) { status = self.status() }
    DispatchQueue.global().async(group: group) { terminals = self.hcTerminals() }
    group.wait()
    return (layout, status, terminals)
  }

  /// Returns the live folder, then the start folder when another, of each terminal of `layout` by address.
  func terminalFolders(_ layout: HerdrLayout) -> [String: [String]] {
    var folders: [String: [String]] = [:]
    for terminal in layout.terminals {
      folders[terminal.terminal] = details(terminal.terminal)?.folders ?? []
    }
    return folders
  }

  /// Returns every agent's session summary by terminal address, published by the `jm-pane` Herdr mod.
  func summaries() -> [String: String] {
    guard let data = FileManager.default.contents(atPath: Self.summariesFile),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      return [:]
    }
    return object[Self.summariesKey] as? [String: String] ?? [:]
  }
}
