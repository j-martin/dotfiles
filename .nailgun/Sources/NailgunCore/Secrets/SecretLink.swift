import Foundation

/// The link between a secret of the login keychain and its copy in 1Password (`nailgun utils secrets`), each side
/// pointing at the other: the keychain item's comment names the 1Password vault and item (`1password:<vault>/<item>`),
/// the 1Password item has the keychain's service and account as fields (`keychain-service`, `keychain-account`).
public enum SecretLink {
  public static let commentPrefix = "1password:"
  public static let serviceField = "keychain-service"
  public static let accountField = "keychain-account"

  /// The comment of a keychain item copied to, or from, the 1Password item `item` of `vault`.
  public static func comment(vault: String, item: String) -> String {
    return "\(commentPrefix)\(vault)/\(item)"
  }

  /// The 1Password vault and item a keychain item's comment names, nil when it names none.
  public static func parse(comment: String) -> (vault: String, item: String)? {
    guard comment.hasPrefix(commentPrefix) else {
      return nil
    }
    let rest = comment.dropFirst(commentPrefix.count)
    guard let slash = rest.lastIndex(of: "/"), slash != rest.startIndex, rest.index(after: slash) != rest.endIndex
    else {
      return nil
    }
    return (String(rest[..<slash]), String(rest[rest.index(after: slash)...]))
  }

  /// The JSON `op item create` reads on stdin for a password item titled `title`, holding `password`, linked to the
  /// keychain item of `service` and `account`: the secret never goes on a command line.
  public static func itemTemplate(title: String, password: String, service: String, account: String) -> Data {
    let fields: [[String: String]] = [
      ["id": "password", "type": "CONCEALED", "purpose": "PASSWORD", "label": "password", "value": password],
      ["id": serviceField, "type": "STRING", "label": serviceField, "value": service],
      ["id": accountField, "type": "STRING", "label": accountField, "value": account],
    ]
    let item: [String: Any] = ["title": title, "category": "PASSWORD", "fields": fields]
    return (try? JSONSerialization.data(withJSONObject: item, options: [.sortedKeys])) ?? Data()
  }

  /// The value of the field labelled, or of id, `name` in the JSON of `op item get --format json`, nil without it.
  public static func field(_ name: String, in item: Data) -> String? {
    guard let object = try? JSONSerialization.jsonObject(with: item) as? [String: Any],
      let fields = object["fields"] as? [[String: Any]]
    else {
      return nil
    }
    let field = fields.first { ($0["label"] as? String) == name } ?? fields.first { ($0["id"] as? String) == name }
    return field?["value"] as? String
  }
}
