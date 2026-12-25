import Foundation
import MeshCore

/// Lets a device of the mesh (the iOS app) sign in here through a reverse tunnel without pairing with this machine:
/// asked over the mesh, which only its machines reach, it adds the device's key to `authorized_keys`, accepted only
/// from `127.0.0.1` and `::1`, where the tunnels arrive.
public enum MeshAuthorize {
  public static let event = "mesh.authorize"
  /// The comment of the keys it adds, telling them apart.
  public static let comment = "nailgun-mesh-device"

  public static let info = MeshEventInfo(
    event: event, summary: "Accepts a device's key for the ssh reached through the tunnels, from 127.0.0.1 only",
    arguments: [.init(name: "key", summary: "Its public key, an OpenSSH line")], reply: "added or known",
    offered: false)

  /// The `authorized_keys` line of `key`, an OpenSSH public key, for `device`; nil when it is not one.
  public static func line(_ key: String, device: String) -> String? {
    let words = key.split(whereSeparator: \.isWhitespace)
    guard words.count >= 2, words[0].hasPrefix("ssh-") || words[0].hasPrefix("ecdsa-") else {
      return nil
    }
    let name = device.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }
    return "from=\"127.0.0.1,::1\" \(words[0]) \(words[1]) \(comment) \(name)"
  }

  /// Adds the key of `session` to the `authorized_keys` of `pair`, replying `added`, `known` or why it failed.
  public static func handle(_ session: MeshSession, pair: MeshPair = MeshPair()) {
    guard let key = session.arguments.first, let line = line(key, device: session.from) else {
      session.reply(["failed", "Not a public key"])
      return
    }
    do {
      session.reply([try pair.authorizeLine(line) ? "added" : "known"])
    } catch {
      session.reply(["failed", "\(error)"])
    }
  }
}
