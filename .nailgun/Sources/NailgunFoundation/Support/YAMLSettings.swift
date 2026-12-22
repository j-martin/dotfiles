import Foundation
import Yams

/// nailgun's settings files: `~/.config/nailgun/nailgun.yaml`, public, and `~/.config/private/nailgun.yaml`, kept out of the
/// repository, whose top-level keys win. `nailgun-core` reads the same files, wherever the dotfiles are installed.
public enum YAMLSettings {
  public static let publicPath = Paths.expand("~/.config/nailgun/nailgun.yaml")
  public static let privatePath = Paths.expand("~/.config/private/nailgun.yaml")

  /// Returns the top-level keys of the files in `paths`, a later file's winning; missing files are skipped and invalid
  /// ones reported to `onError` with their path.
  public static func merged(
    paths: [String] = [publicPath, privatePath], onError: (String, Error) -> Void = { _, _ in }
  ) -> [String: Node] {
    var merged: [String: Node] = [:]
    for (_, mapping) in mappings(paths: paths, onError: onError) {
      merged.merge(mapping) { _, new in new }
    }
    return merged
  }

  /// Returns the top-level mapping of each file in `paths` that exists and parses, in order.
  public static func mappings(paths: [String], onError: (String, Error) -> Void = { _, _ in }) -> [(
    String, [String: Node]
  )] {
    var result: [(String, [String: Node])] = []
    for path in paths {
      guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
        continue
      }
      do {
        guard let mapping = try Yams.compose(yaml: content)?.mapping else {
          continue
        }
        var values: [String: Node] = [:]
        for (key, value) in mapping {
          if let key = key.string {
            values[key] = value
          }
        }
        result.append((path, values))
      } catch {
        onError(path, error)
      }
    }
    return result
  }
}
