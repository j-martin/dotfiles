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
  /// The repos the repo picker lists first, `<org>/<repo>`, merged across the settings files (⌃F in the picker saves
  /// them in the private one).
  public var favoriteRepos: [String]
  /// The hosts, or `<host>/<path prefix>`, whose links in tickets and PRs become the space's contexts, merged across
  /// the settings files.
  public var contextSources: [String]
  /// Whether spaces get a JetBrains project (`.idea/`).
  public var ideProject: Bool
  /// The days an archived space is kept before `space prune` deletes it.
  public var archiveDays: Int
  /// The days a scratch space without terminals stays untouched before `space prune` offers to archive it.
  public var scratchIdleDays: Int
  /// The days without activity after which the space pickers mark a space not done as stale.
  public var staleDays: Int
  /// `staleDays` for an ephemeral space (a review or scratch one), stale and offered to close sooner.
  public var ephemeralDays: Int
  /// The prompt template `space intake` runs (kept in `~/.config/private/nailgun.yaml`); intake fails when unset.
  public var intakePrompt: String?
  /// Optional prompt template `space intake` runs when the input is already a ticket key or URL.
  public var intakeTicketPrompt: String?

  /// The context sources every space knows.
  public static let defaultContextSources = ["slack.com", "atlassian.net/wiki", "granola.ai", "docs.google.com"]

  enum CodingKeys: String, CodingKey {
    case root, checkouts, branch, branches, branchTitleLength, defaultTracker, favoriteRepos, contextSources, ideProject
    case archiveDays, scratchIdleDays, staleDays, ephemeralDays, intakePrompt, intakeTicketPrompt
  }

  /// Returns the settings, defaults filling what is not set.
  public init(
    root: String = SpaceStore.defaultRoot, checkouts: String = "~/src", branch: String? = nil,
    branches: [String: String] = [:], branchTitleLength: Int? = nil, defaultTracker: String = "jira",
    favoriteRepos: [String] = [], contextSources: [String] = SpacesSettings.defaultContextSources,
    ideProject: Bool = true, archiveDays: Int = 30, scratchIdleDays: Int = 7, staleDays: Int = 14,
    ephemeralDays: Int = 3, intakePrompt: String? = nil, intakeTicketPrompt: String? = nil
  ) {
    self.root = root
    self.checkouts = checkouts
    self.branch = branch
    self.branches = branches
    self.branchTitleLength = branchTitleLength
    self.defaultTracker = defaultTracker
    self.favoriteRepos = favoriteRepos
    self.contextSources = contextSources
    self.ideProject = ideProject
    self.archiveDays = archiveDays
    self.scratchIdleDays = scratchIdleDays
    self.staleDays = staleDays
    self.ephemeralDays = ephemeralDays
    self.intakePrompt = intakePrompt
    self.intakeTicketPrompt = intakeTicketPrompt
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
      defaultTracker: try container.decodeIfPresent(String.self, forKey: .defaultTracker) ?? "jira",
      favoriteRepos: try container.decodeIfPresent([String].self, forKey: .favoriteRepos) ?? [],
      contextSources: try container.decodeIfPresent([String].self, forKey: .contextSources) ?? [],
      ideProject: try container.decodeIfPresent(Bool.self, forKey: .ideProject) ?? true,
      archiveDays: try container.decodeIfPresent(Int.self, forKey: .archiveDays) ?? 30,
      scratchIdleDays: try container.decodeIfPresent(Int.self, forKey: .scratchIdleDays) ?? 7,
      staleDays: try container.decodeIfPresent(Int.self, forKey: .staleDays) ?? 14,
      ephemeralDays: try container.decodeIfPresent(Int.self, forKey: .ephemeralDays) ?? 3,
      intakePrompt: try container.decodeIfPresent(String.self, forKey: .intakePrompt),
      intakeTicketPrompt: try container.decodeIfPresent(String.self, forKey: .intakeTicketPrompt))
  }

  /// Returns the settings from the `spaces` mapping of each file in `paths`, a later file's sub-keys winning, except
  /// `favoriteRepos`, merged, and `contextSources`, added to the default ones.
  public static func load(
    paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath],
    onError: (String, Error) -> Void = { _, _ in }
  ) -> SpacesSettings {
    var pairs: [(Node, Node)] = []
    var favorites: [String] = []
    var sources = defaultContextSources
    for (path, mapping) in YAMLSettings.mappings(paths: paths, onError: onError) {
      guard let spaces = mapping["spaces"]?.mapping else {
        continue
      }
      for (key, value) in spaces {
        if key == "favoriteRepos" {
          for repo in value.sequence?.compactMap(\.string) ?? [] where !favorites.contains(repo) {
            favorites.append(repo)
          }
          continue
        }
        if key == "contextSources" {
          for source in value.sequence?.compactMap(\.string) ?? [] where !sources.contains(source) {
            sources.append(source)
          }
          continue
        }
        pairs.removeAll { $0.0 == key }
        pairs.append((key, value))
      }
    }
    do {
      var settings = try YAMLDecoder().decode(SpacesSettings.self, from: Node.mapping(Node.Mapping(pairs)))
      settings.favoriteRepos = favorites
      settings.contextSources = sources
      return settings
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
