import Foundation

/// Pairing two machines, or a device and a machine, without passwords: the machine to reach listens a few minutes
/// (`mesh pair`) and shows a one-time code; the other connects to it on `port` with that code (`mesh pair <host>
/// <code>`, or the app's Pair), sends its public key, and gets back the keys of the machine's users to authorize the
/// way back and its ssh host keys to trust. Each message is signed with the code, so no one without it adds a key or
/// passes for either side. One JSON line each way.
public enum MeshPairing {
  /// The TCP port the machine to reach listens on while pairing.
  public static let port = 2023
  /// How long it listens.
  public static let listenSeconds = 300
  /// The wrong codes it takes before it stops listening.
  public static let maxFailures = 5
  /// The characters of a code: Crockford's base 32, no I, L, O or U to misread.
  static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
  /// The characters of a code: 60 bits.
  static let codeLength = 12

  /// What the side joining sends.
  public struct Request: Codable, Equatable, Sendable {
    /// Its name in the mesh, e.g. `mac` or `iphone`.
    public var name: String
    /// The user it runs as, nil for a device.
    public var user: String?
    /// Its public key, an `authorized_keys` line.
    public var key: String
    /// Random, so a reply answers this request only.
    public var nonce: String
    public var mac: String = ""

    /// Returns the request, signed with `code`.
    public init(name: String, user: String?, key: String, code: String, nonce: String = MeshPairing.nonce()) {
      self.name = name
      self.user = user
      self.key = key
      self.nonce = nonce
      mac = MeshPairing.sign(fields, code: code)
    }

    var fields: [String] {
      return ["request", name, user ?? "", key, nonce]
    }

    /// Returns whether it was signed with `code`.
    public func isSigned(with code: String) -> Bool {
      return MeshPairing.matches(mac, MeshPairing.sign(fields, code: code))
    }
  }

  /// What the machine listening answers.
  public struct Reply: Codable, Equatable, Sendable {
    /// Its name in the mesh.
    public var name: String
    /// The user it runs as, who the joining side signs in as.
    public var user: String
    /// The public keys of its user, `authorized_keys` lines, for the joining side to let it come back.
    public var keys: [String]
    /// Its ssh host keys, e.g. `ssh-ed25519 AAAA…`, for the joining side to trust.
    public var hostKeys: [String]
    /// Why the pairing was refused, e.g. a wrong code; nothing else is then given or signed.
    public var error: String?
    public var mac: String = ""

    /// Returns the reply to `request`, signed with `code`.
    public init(
      name: String, user: String, keys: [String], hostKeys: [String], answering request: Request, code: String
    ) {
      self.name = name
      self.user = user
      self.keys = keys
      self.hostKeys = hostKeys
      mac = MeshPairing.sign(fields(nonce: request.nonce), code: code)
    }

    /// Returns a refusal for `reason`.
    public init(refusing reason: String) {
      name = ""
      user = ""
      keys = []
      hostKeys = []
      error = reason
    }

    func fields(nonce: String) -> [String] {
      return ["reply", nonce, name, user] + keys + ["host keys"] + hostKeys
    }

    /// Returns whether it answers `request` and was signed with `code`.
    public func answers(_ request: Request, code: String) -> Bool {
      return error == nil && MeshPairing.matches(mac, MeshPairing.sign(fields(nonce: request.nonce), code: code))
    }
  }

  /// Returns a new code, e.g. `K7QM-2XHD-9PWA`.
  public static func newCode() -> String {
    var generator = SystemRandomNumberGenerator()
    let characters = (0..<codeLength).map { _ in alphabet[Int(generator.next() % UInt64(alphabet.count))] }
    return stride(from: 0, to: codeLength, by: 4).map { String(characters[$0..<$0 + 4]) }.joined(separator: "-")
  }

  /// Returns `code` as typed, cased and grouped as it may be (O read as 0, I and L as 1), as `newCode` makes them;
  /// nil when it cannot be one.
  public static func normalized(_ code: String) -> String? {
    let characters = code.uppercased().compactMap { character -> Character? in
      switch character {
      case "-", " ": return nil
      case "O": return "0"
      case "I", "L": return "1"
      default: return character
      }
    }
    guard characters.count == codeLength, characters.allSatisfy(alphabet.contains) else {
      return nil
    }
    return stride(from: 0, to: codeLength, by: 4).map { String(characters[$0..<$0 + 4]) }.joined(separator: "-")
  }

  /// Returns a random nonce.
  public static func nonce() -> String {
    var generator = SystemRandomNumberGenerator()
    return MeshDigest.hex((0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) })
  }

  static func sign(_ fields: [String], code: String) -> String {
    let key = Array((normalized(code) ?? code).utf8)
    let message = Array(("nailgun-pair-1\n" + fields.joined(separator: "\n")).utf8)
    return MeshDigest.hex(MeshDigest.hmac(key: key, message: message))
  }

  /// Compares two signatures in a time that does not tell where they differ.
  static func matches(_ a: String, _ b: String) -> Bool {
    let left = Array(a.utf8)
    let right = Array(b.utf8)
    guard left.count == right.count else {
      return false
    }
    return zip(left, right).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
  }

  /// Returns `value` as one JSON line, its newline included.
  public static func line<T: Encodable>(_ value: T) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return ((try? encoder.encode(value)) ?? Data()) + Data("\n".utf8)
  }
}
