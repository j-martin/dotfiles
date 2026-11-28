import Foundation
import NailgunCore

/// `nailgun snippets ...`: inspects and converts snippet files.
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
    case "convert":
      guard arguments.count == 3 else {
        fail("Usage: nailgun snippets convert <in.tsv|in.json> <out.yaml>")
      }
      convert(input: arguments[1], output: arguments[2])
    default:
      fail(usage)
    }
  }

  /// Rewrites the YAML snippet files of `arguments`, or of the config directories, in the style of `SnippetWriter`.
  /// With `--check`, only lists the files that would change and exits with 1 when there are some.
  static func format(_ arguments: [String], config: SnippetsConfig) {
    let check = arguments.contains("--check")
    var files = arguments.filter { $0 != "--check" }.map(Paths.expand)
    if files.isEmpty {
      files = config.directories.flatMap { directory in
        SnippetLoader.files(in: directory).filter { $0.hasSuffix(".yaml") || $0.hasSuffix(".yml") }
          .map { (directory as NSString).appendingPathComponent($0) }
      }
    }
    var changed: [String] = []
    var failed = false
    for file in files {
      do {
        let content = try String(contentsOfFile: file, encoding: .utf8)
        let formatted = try SnippetFormatter.format(content, source: file)
        if formatted == content {
          continue
        }
        changed.append(file)
        if !check {
          try formatted.write(toFile: file, atomically: true, encoding: .utf8)
        }
      } catch {
        failed = true
        FileHandle.standardError.write(Data("\(file): \(error)\n".utf8))
      }
    }
    for file in changed {
      print((check ? "Not formatted: " : "Formatted: ") + (file as NSString).abbreviatingWithTildeInPath)
    }
    if failed || (check && !changed.isEmpty) {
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

  static func convert(input: String, output: String) {
    do {
      let content = try String(contentsOfFile: input, encoding: .utf8)
      let yaml: String
      if input.hasSuffix(".tsv") {
        let (snippets, errors) = TsvSnippets.parse(content, source: input)
        for error in errors {
          FileHandle.standardError.write(Data(("Skipped " + error + "\n").utf8))
        }
        yaml = try SnippetWriter.listDocument(snippets)
      } else {
        let (group, errors) = try SnippetLoader.parse(content, source: input)
        for error in errors {
          FileHandle.standardError.write(Data(("Skipped " + error + "\n").utf8))
        }
        yaml = try SnippetWriter.document(group)
      }
      if FileManager.default.fileExists(atPath: output) {
        fail("\(output) already exists, not overwriting it")
      }
      try yaml.write(toFile: output, atomically: true, encoding: .utf8)
      print("Wrote \(output)")
    } catch {
      fail("Could not convert \(input): \(error)")
    }
  }
}
