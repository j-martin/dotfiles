import Foundation
import NailgunCore

/// The config and snippets of the daemon, reloaded when their files change.
final class SnippetStore {
  let configPath: String
  private(set) var config = SnippetsConfig()
  private(set) var library = SnippetLibrary(snippets: [])
  private var watcher: FileWatcher?
  private var formatting = false
  /// Called on the main queue after every reload.
  var onReload: (() -> Void)?

  init(configPath: String) {
    self.configPath = Paths.expand(configPath)
  }

  /// Loads the config and snippets, then watches their files.
  func start() {
    reload()
  }

  /// Reloads the config and snippets, keeping the previous config when it is invalid.
  func reload() {
    do {
      config = try SnippetsConfig.read(path: configPath)
    } catch {
      Output.log(
        "Could not read \(configPath), keeping the previous config: \(error)", level: "error", logger: "snippets")
    }
    library = SnippetLibrary.load(config)
    for error in library.errors {
      Output.log("Invalid snippet " + error, level: "error", logger: "snippets")
    }
    Output.log("Loaded \(library.snippets.count) snippets", logger: "snippets")
    writeVocabulary()
    watch()
    formatFiles()
    onReload?()
  }

  /// Formats the snippet files like `nailgun snippets fmt`, in the background; a rewritten file reloads the snippets,
  /// then is left alone as it is formatted.
  private func formatFiles() {
    guard !formatting else {
      return
    }
    formatting = true
    let files = SnippetFormatter.yamlFiles(in: config.directories)
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let result = SnippetFormatter.formatFiles(files)
      DispatchQueue.main.async {
        self?.formatting = false
        for file in result.changed {
          Output.log("Formatted " + (file as NSString).abbreviatingWithTildeInPath, logger: "snippets")
        }
        for failure in result.failures {
          Output.log("Could not format " + failure, level: "warning", logger: "snippets")
        }
      }
    }
  }

  private func watch() {
    watcher?.stop()
    var paths = [(configPath as NSString).deletingLastPathComponent] + config.directories
    if let source = config.vocabulary?.source {
      paths.append((source as NSString).deletingLastPathComponent)
    }
    // A missing directory is noticed once created, e.g. by the snippets generator, through its nearest parent.
    let watched = paths.map { path -> String in
      var existing = path
      while !FileManager.default.fileExists(atPath: existing) && existing != "/" {
        existing = (existing as NSString).deletingLastPathComponent
      }
      return existing
    }
    watcher = FileWatcher(paths: Array(Set(watched))) { [weak self] changed in
      let relevant = changed.contains { !($0 as NSString).lastPathComponent.hasPrefix(".") }
      if relevant {
        self?.reload()
      }
    }
  }

  /// Writes the MacParakeet vocabulary from `config.vocabulary.source`, only when its words changed.
  private func writeVocabulary() {
    guard let vocabulary = config.vocabulary else {
      return
    }
    do {
      let (group, _) = try SnippetLoader.loadFile(path: vocabulary.source)
      var existing: [String: Any]? = nil
      if let data = FileManager.default.contents(atPath: vocabulary.path) {
        existing = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      }
      let now = ISO8601DateFormatter().string(from: Date())
      let updated = Vocabulary.build(
        existing: existing, snippets: group.snippets, words: vocabulary.words, now: now)
      if !Vocabulary.hasChanged(existing: existing, updated: updated) {
        return
      }
      try Vocabulary.encode(updated).write(toFile: vocabulary.path, atomically: true, encoding: .utf8)
      Output.log(
        "Wrote \((updated["customWords"] as? [Any])?.count ?? 0) words to \(vocabulary.path)", logger: "snippets")
    } catch {
      Output.log("Could not write the vocabulary to \(vocabulary.path): \(error)", level: "error", logger: "snippets")
    }
  }
}
