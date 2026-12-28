import Foundation
import MeshCore

/// Pairs with a machine already in the mesh without typing its code (`mesh pair --machine <machine>`): asked over the
/// mesh, which only its machines reach, the machine shows who asks and, once confirmed there, listens as `mesh pair`
/// does and replies its code and addresses; the machine asking then joins it at the first address it reaches.
/// Nothing is added before someone confirms on the machine asked, so a machine without a screen (`mesh run`) refuses.
public enum MeshPairInvite {
  public static let event = "mesh.pair.invite"
  /// How long the machine asked waits for its user to confirm, and the one asking for its reply.
  public static let confirmSeconds = 120

  public static let info = MeshEventInfo(
    event: event, summary: "Asks to pair with this machine, once confirmed here",
    reply: "listening, the code and this machine's addresses; or refused and why", offered: false)

  /// What the machine asked answered.
  public enum Answer: Equatable, Sendable {
    case listening(code: String, addresses: [String])
    case refused(String)

    /// Parses the arguments of a reply; nil when they are not one.
    public init?(_ arguments: [String]) {
      switch arguments.first {
      case "listening" where arguments.count >= 2:
        self = .listening(code: arguments[1], addresses: Array(arguments.dropFirst(2)))
      case "refused":
        self = .refused(arguments.dropFirst().first ?? "refused")
      default:
        return nil
      }
    }

    /// The arguments of its reply.
    public var arguments: [String] {
      switch self {
      case .listening(let code, let addresses): return ["listening", code] + addresses
      case .refused(let reason): return ["refused", reason]
      }
    }
  }

  /// Refuses `session` for `reason`.
  public static func refuse(_ session: MeshSession, _ reason: String) {
    session.reply(Answer.refused(reason).arguments)
  }

  /// Listens with a new code, replies it to `session` with this machine's addresses once listening, and returns the
  /// request of the machine that joined; nil when none did. Blocks while listening.
  public static func accept(
    _ session: MeshSession, settings: MeshSettings?, pair: MeshPair = MeshPair(), report: (String) -> Void
  ) throws -> MeshPairing.Request? {
    let code = MeshPairing.newCode()
    let addresses = MeshAddresses.own(settings)
    do {
      return try pair.listen(
        code: code, ready: { session.reply(Answer.listening(code: code, addresses: addresses).arguments) },
        report: report)
    } catch {
      refuse(session, "could not listen: \(error)")
      throw error
    }
  }

  /// Asks `machine` to pair through the node at `socketPath`, then joins it at the first of its addresses that
  /// answers; returns what joining did and the address joined.
  public static func join(
    _ machine: String, pair: MeshPair = MeshPair(), socketPath: String = MeshSettings.socketPath
  ) throws -> (joined: MeshPair.Joined, destination: String) {
    let replies = try MeshCLI.request(
      event, to: machine, socketPath: socketPath, timeout: confirmSeconds + 10)
    guard let reply = replies.first(where: { $0.from == machine }), let answer = Answer(reply.arguments ?? []) else {
      throw MeshPair.Failure(description: "\(machine) did not answer: is its nailgun up to date, and its user there?")
    }
    switch answer {
    case .refused(let reason):
      throw MeshPair.Failure(description: "\(machine) refused: \(reason)")
    case .listening(let code, let addresses):
      var failures: [String] = []
      for address in addresses {
        do {
          return (try pair.join(destination: address, code: code), address)
        } catch {
          failures.append("\(address): \(error)")
        }
      }
      throw MeshPair.Failure(
        description: "No address of \(machine) answered the pairing:\n" + failures.joined(separator: "\n"))
    }
  }
}
