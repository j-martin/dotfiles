import Foundation

/// Writes the generated snippet files.
public enum GeneratorFiles {
  /// Replaces `path` with `data` atomically so a reader never sees a partial file. Returns false without writing
  /// when the content is unchanged, since watchers reload on every change.
  public static func write(path: String, data: Data) throws -> Bool {
    if let existing = FileManager.default.contents(atPath: path), existing == data {
      return false
    }
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    return true
  }

  /// Returns the YAML file of `prefix` followed by `name`, lowercased with unsafe characters replaced, e.g.
  /// `gcp-projects-` and `My Org` -> `gcp-projects-my-org.yaml`.
  public static func safeFileName(prefix: String, name: String) -> String {
    let replaced = name.lowercased().replacing(/[^a-z0-9.\-]+/, with: "-")
    return prefix + replaced.trimmingCharacters(in: CharacterSet(charactersIn: "-.")) + ".yaml"
  }

  /// Removes the YAML files, and the JSON files of the previous format, of `directory` starting with `prefix` that are
  /// not in `keep`, and returns their paths, sorted. A missing directory has none.
  public static func removeStaleFiles(directory: String, prefix: String, keep: Set<String>) throws -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    var removed: [String] = []
    for name in names.sorted()
    where name.hasPrefix(prefix)
      && (name.hasSuffix(".yaml") || name.hasSuffix(".json")) && !keep.contains(name)
    {
      let path = (directory as NSString).appendingPathComponent(name)
      try FileManager.default.removeItem(atPath: path)
      removed.append(path)
    }
    return removed
  }
}
