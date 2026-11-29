import Foundation
import NailgunCore

/// `nailgun herdr focus [--agents claude,copilot]`: prints the focused Herdr pane, its terminal, and whether it runs
/// an agent, from the Herdr app's socket.
enum HerdrCommand {
  static let usage = "Usage: nailgun herdr focus [--agents claude,copilot]"

  /// Runs the `herdr` subcommand in `arguments`.
  static func run(_ arguments: [String]) {
    guard arguments.first == "focus" else {
      fail(usage)
    }
    do {
      let options = try Options(Array(arguments.dropFirst()))
      let patterns = options.value("agents", default: "claude,copilot").split(separator: ",").map(String.init)
      let data = try JSONSerialization.data(
        withJSONObject: try focus(agentPatterns: patterns) ?? NSNull(), options: [.fragmentsAllowed])
      print(String(decoding: data, as: UTF8.self))
    } catch {
      fail("\(error)")
    }
  }

  /// Returns the focused pane, with the address of its terminal and whether its app matches `agentPatterns`, or nil
  /// without a focused pane.
  static func focus(agentPatterns: [String]) throws -> [String: Any]? {
    let status = try JSONSerialization.jsonObject(with: answer(HerdrRequest.status)) as? [String: Any]
    guard let pane = status?["focused_pane"] as? String, !pane.isEmpty else {
      return nil
    }
    let layout = try JSONSerialization.jsonObject(with: answer(HerdrRequest.layout)) as? [String: Any]
    guard let terminal = terminals(layout).first(where: { $0["pane"] as? String == pane }) else {
      return ["pane": pane]
    }
    let app = terminal["app"] as? String ?? ""
    return [
      "pane": pane,
      "terminal": terminal["terminal"] as? String ?? "",
      "agent": agentPatterns.contains { app.contains($0) },
    ]
  }

  /// Returns Herdr's answer to `request`, throwing when it is an error.
  private static func answer(_ request: [String: Any]) throws -> Data {
    let response = try HerdrSocket.send(request)
    if let error = HerdrRequest.error(of: response) {
      throw HerdrSocket.Failure(description: "Herdr failed: \(error)")
    }
    return response
  }

  /// Returns every terminal of every tab of every space of a `herdr-app ls` layout.
  static func terminals(_ layout: [String: Any]?) -> [[String: Any]] {
    let spaces = layout?["spaces"] as? [[String: Any]] ?? []
    return spaces.flatMap { ($0["tabs"] as? [[String: Any]]) ?? [] }
      .flatMap { ($0["terminals"] as? [[String: Any]]) ?? [] }
  }
}
