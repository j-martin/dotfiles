import Foundation
import NailgunCore
import NailgunKit

/// `nailgun snippets ...`: inspects, formats and generates snippet files.
enum SnippetsCommand {
  /// Runs the `snippets` subcommand in `arguments`.
  static func run(_ arguments: [String], configPath: String) {
    switch arguments.first {
    case "dump":
      dump(readConfig(configPath))
    case "check":
      check(readConfig(configPath))
    case "generate":
      SnippetsGenerator.run(Array(arguments.dropFirst()))
    case "fmt":
      format(Array(arguments.dropFirst()), config: readConfig(configPath))
    default:
      fail(usage(["snippets"]))
    }
  }

  /// Rewrites the YAML snippet files of `arguments`, or of the config directories, in the style of `SnippetWriter`.
  /// With `--check`, only lists the files that would change and exits with 1 when there are some.
  static func format(_ arguments: [String], config: SnippetsConfig) {
    let check = arguments.contains("--check")
    var files = arguments.filter { $0 != "--check" }.map(Paths.expand)
    if files.isEmpty {
      files = SnippetFormatter.yamlFiles(in: config.directories)
    }
    let result = SnippetFormatter.formatFiles(files, checkOnly: check)
    for failure in result.failures {
      FileHandle.standardError.write(Data((failure + "\n").utf8))
    }
    for file in result.changed {
      print((check ? "Not formatted: " : "Formatted: ") + (file as NSString).abbreviatingWithTildeInPath)
    }
    if !result.failures.isEmpty || (check && !result.changed.isEmpty) {
      exit(1)
    }
  }

  /// Returns the config at `path`, exiting when it cannot be read.
  static func readConfig(_ path: String) -> SnippetsConfig {
    do {
      return try SnippetsConfig.read(path: path)
    } catch {
      fail("Could not read \(path): \(error)")
    }
  }

  static func dump(_ config: SnippetsConfig) {
    let library = SnippetLibrary.load(config)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = (try? encoder.encode(library.snippets)) ?? Data()
    print(String(decoding: data, as: UTF8.self))
    for error in library.errors {
      FileHandle.standardError.write(Data(("Invalid snippet " + error + "\n").utf8))
    }
  }

  static func check(_ config: SnippetsConfig) {
    let library = SnippetLibrary.load(config)
    var errors = library.errors
    if let source = config.vocabulary?.source {
      do {
        errors += Vocabulary.errors(try SnippetLoader.loadFile(path: source).0.snippets, source: source)
      } catch {
        errors.append("\(source): \(error)")
      }
    }
    for error in errors {
      print("Invalid snippet " + error)
    }
    print("\(library.snippets.count) snippets, \(errors.count) errors")
    if !errors.isEmpty {
      exit(1)
    }
  }
}
