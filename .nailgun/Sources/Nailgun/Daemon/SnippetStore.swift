import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit

/// The config and snippets of the daemon, reloaded when their files change.
final class SnippetStore {
  let configPath: String
  private(set) var config = SnippetsConfig()
  private(set) var library = SnippetLibrary(snippets: [])
  private var watcher: FileWatcher?
  private var formatting = false
  private var loggedSnippetCount: Int?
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
    if library.snippets.count != loggedSnippetCount {
      Output.log("Loaded \(library.snippets.count) snippets", logger: "snippets")
      loggedSnippetCount = library.snippets.count
    }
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
}
