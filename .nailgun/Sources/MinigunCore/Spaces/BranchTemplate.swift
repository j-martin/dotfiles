import Foundation

/// The branch naming convention, e.g. `{type}/{ticket}/{title}`.
public struct BranchTemplate: Equatable, Sendable {
  /// The default template.
  public static let standard = "{type}/{ticket}/{title}"
  /// The default maximum length of `{title}`.
  public static let standardTitleLength = 50
  /// The branch types offered.
  public static let types = ["feat", "fix", "chore", "refactor", "docs", "test", "ci", "perf"]

  public var template: String
  public var maxTitleLength: Int

  /// Returns the template, `standard` by default.
  public init(_ template: String = BranchTemplate.standard, maxTitleLength: Int = BranchTemplate.standardTitleLength) {
    self.template = template
    self.maxTitleLength = maxTitleLength
  }

  /// Returns the template that applies to `repository` (`<org>/<repository>`): the space's, else the repository's, else its org's in
  /// `branches`, else `global`, else `standard`.
  public static func resolve(
    space: String?, repository: String?, branches: [String: String], global: String?, maxTitleLength: Int?
  ) -> BranchTemplate {
    let org = repository.flatMap { $0.split(separator: "/").first.map(String.init) }
    let chosen =
      nonEmpty(space) ?? repository.flatMap { nonEmpty(branches[$0]) } ?? org.flatMap { nonEmpty(branches[$0]) }
      ?? nonEmpty(global) ?? standard
    return BranchTemplate(chosen, maxTitleLength: maxTitleLength ?? standardTitleLength)
  }

  private static func nonEmpty(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else {
      return nil
    }
    return value
  }

  /// Returns the branch name, `title` slugged and cut to `maxTitleLength`. Without a ticket, `{ticket}` and a separator
  /// next to it are left out, e.g. `feat/fix-login`.
  public func render(type: String, ticket: String?, title: String) -> String {
    var name = template
    name = name.replacingOccurrences(of: "{type}", with: type)
    name = name.replacingOccurrences(of: "{title}", with: Slug.make(title, maxLength: maxTitleLength))
    if let ticket, !ticket.isEmpty {
      return name.replacingOccurrences(of: "{ticket}", with: ticket)
    }
    name = name.replacingOccurrences(of: "{ticket}", with: "")
    for separator in ["/", "-", "_"] {
      while name.contains(separator + separator) {
        name = name.replacingOccurrences(of: separator + separator, with: separator)
      }
    }
    return name.trimmingCharacters(in: CharacterSet(charactersIn: "/-_"))
  }

  /// Returns the ticket in `branch` where the template puts it, else the first issue key anywhere in it, nil without
  /// one.
  public func ticket(in branch: String) -> String? {
    var pattern = "^"
    var rest = Substring(template)
    while !rest.isEmpty {
      if rest.hasPrefix("{type}") {
        pattern += "[^/]+?"
        rest = rest.dropFirst("{type}".count)
      } else if rest.hasPrefix("{ticket}") {
        pattern += "(?<ticket>[A-Za-z][A-Za-z0-9]*-[0-9]+|[0-9]+)"
        rest = rest.dropFirst("{ticket}".count)
      } else if rest.hasPrefix("{title}") {
        pattern += ".+"
        rest = rest.dropFirst("{title}".count)
      } else {
        pattern += NSRegularExpression.escapedPattern(for: String(rest.first!))
        rest = rest.dropFirst()
      }
    }
    pattern += "$"
    if let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: branch, range: NSRange(branch.startIndex..., in: branch)),
      let range = Range(match.range(withName: "ticket"), in: branch)
    {
      return String(branch[range])
    }
    return SpaceName.ticket(in: branch)
  }
}
