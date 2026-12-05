import Foundation
import Yams

/// The `spaces` settings of `nailgun.yaml`, the private file's sub-keys winning over the public one's.
public struct SpacesSettings: Equatable, Sendable, Decodable {
  /// The folder holding the spaces.
  public var root: String
  /// The folder holding the clones, `<root>/<forge>/<org>/<repo>`.
  public var checkouts: String
  /// The global branch template.
  public var branch: String?
  /// Branch templates by `<org>` or `<org>/<repo>`.
  public var branches: [String: String]
  /// The maximum length of a branch's `{title}`.
  public var branchTitleLength: Int?
  /// The tracker of tasks that name none.
  public var defaultTracker: String

  enum CodingKeys: String, CodingKey {
    case root, checkouts, branch, branches, branchTitleLength, defaultTracker
  }

  /// Returns the settings, defaults filling what is not set.
  public init(
    root: String = SpaceStore.defaultRoot, checkouts: String = "~/src", branch: String? = nil,
    branches: [String: String] = [:], branchTitleLength: Int? = nil, defaultTracker: String = "jira"
  ) {
    self.root = root
    self.checkouts = checkouts
    self.branch = branch
    self.branches = branches
    self.branchTitleLength = branchTitleLength
    self.defaultTracker = defaultTracker
  }

  /// Decodes the `spaces` mapping, defaults filling missing keys.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      root: try container.decodeIfPresent(String.self, forKey: .root) ?? SpaceStore.defaultRoot,
      checkouts: try container.decodeIfPresent(String.self, forKey: .checkouts) ?? "~/src",
      branch: try container.decodeIfPresent(String.self, forKey: .branch),
      branches: try container.decodeIfPresent([String: String].self, forKey: .branches) ?? [:],
      branchTitleLength: try container.decodeIfPresent(Int.self, forKey: .branchTitleLength),
      defaultTracker: try container.decodeIfPresent(String.self, forKey: .defaultTracker) ?? "jira")
  }

  /// Returns the settings from the `spaces` mapping of each file in `paths`, a later file's sub-keys winning.
  public static func load(
    paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath],
    onError: (String, Error) -> Void = { _, _ in }
  ) -> SpacesSettings {
    var pairs: [(Node, Node)] = []
    for (_, mapping) in YAMLSettings.mappings(paths: paths, onError: onError) {
      guard let spaces = mapping["spaces"]?.mapping else {
        continue
      }
      for (key, value) in spaces {
        pairs.removeAll { $0.0 == key }
        pairs.append((key, value))
      }
    }
    do {
      return try YAMLDecoder().decode(SpacesSettings.self, from: Node.mapping(Node.Mapping(pairs)))
    } catch {
      onError("spaces", error)
      return SpacesSettings()
    }
  }

  /// Returns the branch template for `repo` (`<org>/<repo>`) in `space`.
  public func branchTemplate(space: SpaceConfig?, repo: String?) -> BranchTemplate {
    return BranchTemplate.resolve(
      space: space?.branch, repo: repo, branches: branches, global: branch, maxTitleLength: branchTitleLength)
  }
}
