import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit

/// Talks to the Herdr app through its socket and runs `hc`, which block: only call it off the main thread.
package final class HerdrClient {
  private let log: (String, String) -> Void
  /// When each terminal was created by address, which never changes, so `hc get` runs once per terminal.
  private var createdCache: [String: Int] = [:]
  private let createdLock = NSLock()

  private static let summariesFile = Paths.expand("~/.config/herdr-app/shared.json")
  private static let summariesKey = "jm-pane.summaries"

  /// `log` receives a message and its level.
  package init(log: @escaping (String, String) -> Void) {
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
  package func doCommand(_ command: String, flags: [String] = []) -> String? {
    return send(HerdrRequest.run(command, arguments: HerdrRequest.arguments(flags: flags)))
      .map { String(decoding: $0, as: UTF8.self) }
  }

  /// Runs `command` like `herdr-app do <command> <json>`, nil values of `arguments` left out.
  @discardableResult
  package func doCommand(_ command: String, arguments: [String: Any?]) -> String? {
    return send(HerdrRequest.run(command, arguments: arguments.compactMapValues { $0 }))
      .map { String(decoding: $0, as: UTF8.self) }
  }

  /// Returns the spaces, tabs and terminals, like `herdr-app ls`.
  /// Opens a terminal in `directory` running `argv`, in a new tab of the Herdr space showing `space`, else in a new Herdr
  /// space named after it, and labels it `jm.space=<space>` so jm-space keeps it there. Returns its address, nil and
  /// logged when Herdr fails.
  package func open(in space: Space, directory: String, argv: [String], layout: HerdrLayout? = nil) -> String? {
    let herdr = HerdrSpaceFinder.herdrSpace(of: space, in: layout ?? self.layout())
    let output =
      herdr?.id != nil
      ? doCommand("tab.new", arguments: ["space": herdr?.id, "folder": directory, "argv": argv])
      : doCommand("space.new", arguments: ["name": space.displayName, "folder": directory, "argv": argv])
    let decoded = output.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    guard let terminal = decoded?["terminal"] as? String else {
      log("Herdr did not open a terminal in \(space.path): \(output ?? "")", "error")
      return nil
    }
    do {
      try HcSocket.label(terminal, ["jm.space": space.path])
    } catch {
      log("Could not label \(terminal) with its space: \(error)", "error")
    }
    return terminal
  }

  package func layout() -> HerdrLayout? {
    return decode(HerdrLayout.self, HerdrRequest.layout)
  }

  /// Returns what the window shows, like `herdr-app status`.
  func status() -> HerdrStatus? {
    return decode(HerdrStatus.self, HerdrRequest.status)
  }

  /// Returns the live terminals as `hc ls` lists them, with what `hc get` shows of each, read from Herdr core's
  /// socket in one request; nil and logged when it does not answer.
  func coreTerminals() -> [HcCoreTerminal]? {
    do {
      return try HcSocket.terminals()
    } catch {
      log("Could not list the Herdr terminals: \(error)", "error")
      return nil
    }
  }

  /// Returns the terminals of `hc ls --json`.
  func hcTerminals() -> [HcTerminal]? {
    return coreTerminals()?.map(\.terminal)
  }

  /// Returns the details of the terminal at `address`, like `hc get`.
  func details(_ address: String) -> HcDetails? {
    do {
      return try HcSocket.terminal(address).details
    } catch {
      log("Could not read the Herdr terminal \(address): \(error)", "error")
      return nil
    }
  }

  /// Returns the details of the live terminals by address, like `hc get` for each, in one request.
  func allDetails() -> [String: HcDetails] {
    var byAddress: [String: HcDetails] = [:]
    for terminal in coreTerminals() ?? [] {
      byAddress[terminal.address] = terminal.details
    }
    return byAddress
  }

  /// Returns the address of the focused Herdr terminal, nil when no terminal pane has the focus.
  package func focusedTerminal() -> String? {
    guard let pane = status()?.focusedPane, let layout = layout() else {
      return nil
    }
    return HerdrFinder.findPane(layout, pane: pane)?.terminal
  }

  /// Returns the working directory of the focused Herdr terminal.
  package func focusedCwd() -> String? {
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

  /// Returns the live directory, then the start directory when another, of each terminal of `layout` by address.
  func terminalDirectories(_ layout: HerdrLayout) -> [String: [String]] {
    return terminalDirectories(layout, known: allDetails())
  }

  /// Returns the live directory, then the start directory when another, of each terminal of `layout` by address, from
  /// `known` details.
  func terminalDirectories(_ layout: HerdrLayout, known: [String: HcDetails]) -> [String: [String]] {
    var directories: [String: [String]] = [:]
    for terminal in layout.terminals {
      directories[terminal.terminal] = known[terminal.terminal]?.directories ?? []
    }
    return directories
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
