import Foundation
import NailgunCore
import NailgunFoundation
import Security

/// `nailgun utils secrets`: copies secrets between the login keychain and 1Password (`op`), each copy pointing at the
/// other (`SecretLink`), and stores a file as a secret, its original then overwritten and deleted once confirmed.
enum SecretsCommand {
  static let commandTree = CommandTree(
    nodes: [
      .init(
        name: "list", aliases: ["ls", "l"], summary: "List the keychain secrets linked to 1Password",
        detail: "\n\nList the keychain secrets linked to 1Password, each `<service> <account> → <vault>/<item>`."),
      .init(
        name: "to-1password", aliases: ["op"], summary: "Copy a keychain secret to 1Password, linking both",
        detail: """
          [--service|-s <service>] [--account|-a <account>] [--vault|-V <vault>] [--title|-t <title>]

          Copy the keychain secret of <service> (and <account>, else its only one) to a new password item of
          <vault> (Private by default) titled <title> (the service by default), its keychain-service and
          keychain-account fields naming it, and its comment naming the item; asks what is missing.
          """),
      .init(
        name: "to-keychain", aliases: ["kc"], summary: "Copy a 1Password secret to the keychain, linking both",
        detail: """
          [<item>] [--vault|-V <vault>] [--field|-F <field>] [--service|-s <service>] [--account|-a <account>]

          Copy the <field> (password by default) of the 1Password <item> to the keychain as <service>
          (the item's title by default) and <account>, its comment naming the item, and the item's keychain-service
          and keychain-account fields naming it; asks what is missing.
          """),
      .init(
        name: "store-file", aliases: ["f"], summary: "Store a file in the keychain or 1Password, then shred it",
        detail: """
          [<file> [keychain|1password]] [--service|-s <service>] [--account|-a <account>] [--vault|-V <vault>]
          [--title|-t <title>] [--keep|-k]

          Store the file (asked when missing) in the keychain (its contents in base64, as <service> and <account>, the file's name by
          default) or in 1Password (a document of <vault> titled <title>), then, once confirmed and unless --keep,
          overwrite it with random bytes and delete it: best effort, as APFS and SSDs may keep old blocks.
          """),
    ])

  private static let valued: Set<String> = ["service", "account", "vault", "title", "field"]
  private static let defaultVault = "Private"

  /// Runs `arguments`, those after `secrets`.
  static func run(_ arguments: [String], prompter: Prompter = TerminalPrompter()) -> Int32 {
    let arguments = commandTree.expand(arguments)
    let program = "nailgun utils secrets"
    switch commandTree.dispatch(arguments, program: program) {
    case .help(let text, let status):
      print(text)
      return status
    case .unknown(let text):
      return fail(text)
    case .run:
      break
    }
    do {
      let parsed = try Arguments(Array(arguments.dropFirst()), valued: valued)
      switch arguments.first {
      case "list":
        for line in try Keychain.linked() {
          print(line)
        }
      case "to-1password":
        try toOnePassword(parsed, prompter: prompter)
      case "to-keychain":
        try toKeychain(parsed, prompter: prompter)
      case "store-file":
        try storeFile(parsed, prompter: prompter)
      default:
        return fail(commandTree.renderUsage(for: [], program: program) ?? "")
      }
      return 0
    } catch {
      return fail("\(error)")
    }
  }

  private static func toOnePassword(_ parsed: Arguments, prompter: Prompter) throws {
    let service = try parsed.value("service") ?? prompter.text("Keychain service", initial: "")
    let secret = try Keychain.read(service: service, account: parsed.value("account"))
    let vault = parsed.value("vault") ?? defaultVault
    let title = parsed.value("title") ?? service
    let template = SecretLink.itemTemplate(
      title: title, password: String(decoding: secret.data, as: UTF8.self), service: service,
      account: secret.account)
    let created = try Shell.run(
      "op", ["item", "create", "--vault", vault, "--format", "json", "-"], input: template)
    guard let object = try JSONSerialization.jsonObject(with: created) as? [String: Any],
      let item = object["id"] as? String
    else {
      throw SecretsFailure(description: "op created no item")
    }
    try Keychain.setComment(SecretLink.comment(vault: vault, item: item), service: service, account: secret.account)
    print("Copied \(service) (\(secret.account)) to 1Password: \(vault)/\(item) “\(title)”")
  }

  private static func toKeychain(_ parsed: Arguments, prompter: Prompter) throws {
    let name = try parsed.positionals.first ?? prompter.text("1Password item", initial: "")
    let vault = parsed.value("vault") ?? defaultVault
    let data = try Shell.run("op", ["item", "get", name, "--vault", vault, "--format", "json", "--reveal"])
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let item = object["id"] as? String, let title = object["title"] as? String
    else {
      throw SecretsFailure(description: "op found no item \(name)")
    }
    let fieldName = parsed.value("field") ?? "password"
    guard let value = SecretLink.field(fieldName, in: data) else {
      throw SecretsFailure(description: "\(title) has no \(fieldName) field")
    }
    let service = try parsed.value("service") ?? prompter.text("Keychain service", initial: title)
    let account = try parsed.value("account") ?? prompter.text("Keychain account", initial: NSUserName())
    try Keychain.write(
      Data(value.utf8), service: service, account: account, comment: SecretLink.comment(vault: vault, item: item))
    _ = try Shell.run(
      "op",
      [
        "item", "edit", item, "--vault", vault, "\(SecretLink.serviceField)[text]=\(service)",
        "\(SecretLink.accountField)[text]=\(account)",
      ])
    print("Copied \(title) to the keychain as \(service) (\(account)), linked to \(vault)/\(item)")
  }

  private static func storeFile(_ parsed: Arguments, prompter: Prompter) throws {
    let destinations = ["keychain", "1password"]
    let file = try parsed.positionals.first ?? prompter.text("File to store", initial: "")
    let destination =
      try parsed.positionals.count > 1
      ? parsed.positionals[1] : destinations[prompter.pickOne("Store it in", items: destinations, preselected: 0)]
    guard destinations.contains(destination) else {
      throw SecretsFailure(
        description: "Usage: nailgun utils secrets store-file [<file> [keychain|1password]] [options]")
    }
    let path = Paths.expand(file)
    guard let contents = FileManager.default.contents(atPath: path) else {
      throw SecretsFailure(description: "Cannot read \(path)")
    }
    let name = (path as NSString).lastPathComponent
    if destination == "keychain" {
      let service = parsed.value("service") ?? name
      let account = parsed.value("account") ?? NSUserName()
      try Keychain.write(Data(contents.base64EncodedString().utf8), service: service, account: account, comment: nil)
      print("Stored \(name) in the keychain as \(service) (\(account)), in base64")
    } else {
      let vault = parsed.value("vault") ?? defaultVault
      let title = parsed.value("title") ?? name
      _ = try Shell.run("op", ["document", "create", path, "--vault", vault, "--title", title])
      print("Stored \(name) in 1Password: \(vault) “\(title)”")
    }
    guard !parsed.flag("keep"), try prompter.confirm("Overwrite and delete \(path)?", default: false) else {
      print("Kept \(path)")
      return
    }
    try shred(path, size: contents.count)
    print("Overwrote and deleted \(path)")
  }

  /// Overwrites the file with random bytes, flushed to the disk, then deletes it.
  private static func shred(_ path: String, size: Int) throws {
    let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    var bytes = [UInt8](repeating: 0, count: max(size, 1))
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    try handle.write(contentsOf: Data(bytes))
    try handle.synchronize()
    try handle.close()
    try FileManager.default.removeItem(atPath: path)
  }

  private static func fail(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    return 1
  }
}

struct SecretsFailure: Error, CustomStringConvertible {
  var description: String
}

/// The generic passwords of the login keychain, through Security.
private enum Keychain {
  /// The secret of `service` and `account`, else of the service's only account.
  static func read(service: String, account: String?) throws -> (account: String, data: Data) {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecReturnAttributes as String: true, kSecReturnData as String: true,
    ]
    if let account {
      query[kSecAttrAccount as String] = account
    }
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let found = item as? [String: Any],
      let data = found[kSecValueData as String] as? Data
    else {
      throw SecretsFailure(description: "No keychain secret \(service)\(account.map { " (\($0))" } ?? ""): \(status)")
    }
    return (found[kSecAttrAccount as String] as? String ?? "", data)
  }

  /// Stores `data` as `service` and `account`, replacing the secret there, with `comment`.
  static func write(_ data: Data, service: String, account: String, comment: String?) throws {
    let match: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    var attributes: [String: Any] = [kSecValueData as String: data]
    if let comment {
      attributes[kSecAttrComment as String] = comment
    }
    var status = SecItemUpdate(match as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(match.merging(attributes) { $1 } as CFDictionary, nil)
    }
    guard status == errSecSuccess else {
      throw SecretsFailure(description: "Could not store \(service) (\(account)) in the keychain: \(status)")
    }
  }

  /// Sets the comment of the secret of `service` and `account`.
  static func setComment(_ comment: String, service: String, account: String) throws {
    let match: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let status = SecItemUpdate(match as CFDictionary, [kSecAttrComment as String: comment] as CFDictionary)
    guard status == errSecSuccess else {
      throw SecretsFailure(description: "Could not link \(service) (\(account)): \(status)")
    }
  }

  /// A line per secret linked to 1Password: `<service> <account> → <vault>/<item>`.
  static func linked() throws -> [String] {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitAll,
    ]
    var items: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &items)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw SecretsFailure(description: "Could not list the keychain: \(status)")
    }
    return (items as? [[String: Any]] ?? []).compactMap { item in
      guard let comment = item[kSecAttrComment as String] as? String,
        let link = SecretLink.parse(comment: comment)
      else {
        return nil
      }
      let service = item[kSecAttrService as String] as? String ?? ""
      let account = item[kSecAttrAccount as String] as? String ?? ""
      return "\(service) \(account) → \(link.vault)/\(link.item)"
    }.sorted()
  }
}
