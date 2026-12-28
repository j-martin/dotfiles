import Foundation

/// Pairing with a machine already in the mesh, over the mesh itself rather than a code typed and port 2023, so it
/// works behind the reverse tunnels too: the side asking sends its public keys (`mesh.pair.invite`); the machine asked
/// shows who asks and, once its user confirms there, authorizes them and replies its name, user, user keys, ssh host
/// keys and addresses. Only the machines of the mesh, linked over ssh, can ask, and nothing is added unconfirmed.
public enum MeshPairInvite {
  public static let event = "mesh.pair.invite"
  /// How long the machine asked waits for its user to confirm, and the side asking for its reply.
  public static let confirmSeconds = 120

  public static let info = MeshEventInfo(
    event: event, summary: "Asks to pair with this machine, once confirmed here",
    arguments: [.init(name: "keys", summary: "The public keys to authorize, OpenSSH lines")],
    reply: "paired, its name, user, keys, host keys and addresses; or refused and why", offered: false)

  /// What a machine that paired replies.
  public struct Paired: Equatable, Sendable {
    public var name: String
    public var user: String
    /// The public keys of its user, for the side asking to let it come back.
    public var keys: [String]
    /// Its ssh host keys, `type base64`, for the side asking to trust.
    public var hostKeys: [String]
    /// Its host names and addresses, most lasting first.
    public var addresses: [String]

    public init(name: String, user: String, keys: [String], hostKeys: [String], addresses: [String]) {
      self.name = name
      self.user = user
      self.keys = keys
      self.hostKeys = hostKeys
      self.addresses = addresses
    }
  }

  /// What the machine asked answered.
  public enum Answer: Equatable, Sendable {
    case paired(Paired)
    case refused(String)

    static let sections = ["keys", "host keys", "addresses"]

    /// Parses the arguments of a reply; nil when they are not one.
    public init?(_ arguments: [String]) {
      switch arguments.first {
      case "paired" where arguments.count >= 3:
        var lists: [String: [String]] = [:]
        var section: String?
        for argument in arguments.dropFirst(3) {
          if Self.sections.contains(argument) {
            section = argument
            lists[argument] = lists[argument] ?? []
          } else if let section {
            lists[section, default: []].append(argument)
          } else {
            return nil
          }
        }
        self = .paired(
          Paired(
            name: arguments[1], user: arguments[2], keys: lists["keys"] ?? [], hostKeys: lists["host keys"] ?? [],
            addresses: lists["addresses"] ?? []))
      case "refused":
        self = .refused(arguments.dropFirst().first ?? "refused")
      default:
        return nil
      }
    }

    /// The arguments of its reply.
    public var arguments: [String] {
      switch self {
      case .paired(let paired):
        return ["paired", paired.name, paired.user, "keys"] + paired.keys + ["host keys"] + paired.hostKeys
          + ["addresses"] + paired.addresses
      case .refused(let reason):
        return ["refused", reason]
      }
    }
  }
}
