import Foundation
import Yams

/// The LLM check of `git sync` for secrets and machine specific content in what it is about to push, by the local
/// Ollama model or an agent (`claude`, `copilot` or `opencode`), and its gitleaks check.
public struct GitLeakCheck {
  /// Who reads the diff.
  public enum Reviewer: Equatable {
    /// The local Ollama model of that name.
    case ollama(String)
    /// The agent of that `$AGENT` value: `claude`, `opencode`, else copilot.
    case agent(String)

    /// Its name in what it prints, e.g. `claude (claude-sonnet-5.5)`.
    public var name: String {
      switch self {
      case .ollama(let model): return model
      case .agent(let agent): return "\(agent) (\(GitLeakCheck.agentModel))"
      }
    }

    /// The most bytes of diff per prompt, to fit its context: the local model's is far smaller.
    var chunkBytes: Int {
      switch self {
      case .ollama: return 60_000
      case .agent: return 300_000
      }
    }
  }

  /// The model the agents run the check with.
  public static let agentModel = "claude-sonnet-5.5"
  /// How long the local model may take on a part, as one stuck loading or generating would hang the sync.
  static let ollamaTimeout = 180.0
  /// Names the local model under `tasks.leak-check`, as the agents' tooling reads it.
  static var ollamaModelsFile: String { Paths.expand("~/.config/ollama/models.yaml") }

  let reviewer: Reviewer
  /// The first part of the diff read, counted from 1, e.g. to resume after a failure.
  let fromPart: Int
  let console: GitConsole

  /// Returns the check of `reviewer`, from the part `fromPart`, telling `console`.
  public init(reviewer: Reviewer, fromPart: Int = 1, console: GitConsole) {
    self.reviewer = reviewer
    self.fromPart = fromPart
    self.console = console
  }

  /// Returns the local model of the leak check, failing when none is set.
  public static func ollamaModel() throws -> String {
    let text = (try? String(contentsOfFile: ollamaModelsFile, encoding: .utf8)) ?? ""
    let settings = (try? Yams.load(yaml: text)) as? [String: Any]
    guard let model = (settings?["tasks"] as? [String: Any])?["leak-check"] as? String, !model.isEmpty else {
      throw GitFailure("No tasks.leak-check model in \(ollamaModelsFile).")
    }
    return model
  }

  /// Checks `diff` in parts small enough for the reviewer, and returns why not to push, with the findings, or nil when
  /// it found nothing. Fails when it cannot run.
  public func check(_ diff: String) throws -> String? {
    let name = reviewer.name
    let chunks = Self.chunks(diff, maxBytes: reviewer.chunkBytes)
    console.print("Checking diff for secrets and machine specific paths with \(name) (\(chunks.count) part(s))...")
    if fromPart > chunks.count {
      throw GitFailure("No part \(fromPart) to start from, the diff has \(chunks.count) part(s) for \(name).")
    }
    var findings: [String] = []
    for (index, chunk) in chunks.enumerated() where index + 1 >= fromPart {
      if chunks.count > 1 {
        console.print("  part \(index + 1)/\(chunks.count)")
      }
      findings += try check(part: chunk)
    }
    guard findings.isEmpty else {
      let list = findings.joined(separator: "\n")
      console.printError("Possible secrets or machine specific paths found (\(name)):\n\(list)")
      return "Possible secrets or machine specific paths found (\(name)), not pushing:\n\(list)"
    }
    console.print("No leaks found (\(name)).")
    return nil
  }

  private func check(part: String) throws -> [String] {
    let name = reviewer.name
    let captured = try run(part)
    if captured.timedOut {
      throw GitFailure("Leak check timed out after \(Int(Self.ollamaTimeout / 60))m (\(name)).")
    }
    if captured.status != 0 {
      let errors = String(decoding: captured.errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      throw GitFailure("Leak check failed to run (\(name)), exit status \(captured.status).\n\(errors)")
    }
    let reply = String(decoding: captured.output, as: UTF8.self)
    guard let findings = Self.findings(in: reply) else {
      throw GitFailure("Leak check returned invalid output (\(name)): \(reply)")
    }
    return findings
  }

  /// Runs the reviewer on `diff`, given through stdin (a file for OpenCode and Copilot, whose `-p` ignores stdin) since
  /// it can exceed the max argument size.
  private func run(_ diff: String) throws -> Shell.Captured {
    let prompt = Self.prompt(host: Self.hostName())
    let input = Data(diff.utf8)
    switch reviewer {
    case .ollama(let model):
      return try Shell.capture(
        "ollama", ["run", "--format", "json", "--hidethinking", "--nowordwrap", model, prompt], input: input,
        timeout: Self.ollamaTimeout)
    case .agent("claude"):
      return try Shell.capture(
        "claude",
        ["-p", prompt, "--model", Self.agentModel.replacingOccurrences(of: ".", with: "-"), "--output-format", "text"],
        input: input)
    case .agent("opencode"):
      let file = try Self.diffFile(input)
      defer { try? FileManager.default.removeItem(at: file) }
      return try Shell.capture("opencode", ["run", prompt, "--file", file.path, "--archived"])
    case .agent:
      let file = try Self.diffFile(input)
      defer { try? FileManager.default.removeItem(at: file) }
      return try Shell.capture(
        "copilot",
        [
          "-p", "\(prompt)\n\nThe diff is @\(file.path)", "--model", Self.agentModel, "--silent",
          "--no-custom-instructions", "--add-dir", file.deletingLastPathComponent().path,
        ])
    }
  }

  /// Writes `input` to a new temporary diff file and returns it, for the agents reading the diff from a file.
  private static func diffFile(_ input: Data) throws -> URL {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("git-sync-\(UUID().uuidString).diff")
    try input.write(to: file)
    return file
  }

  /// Returns whether gitleaks finds nothing in `diff`, printing what it finds, redacted; true when it is not installed.
  public static func gitleaks(_ diff: String, console: GitConsole) throws -> Bool {
    guard Shell.has("gitleaks") else {
      console.print("gitleaks is not installed (mise install gitleaks), skipping it.")
      return true
    }
    console.print("Checking diff for secrets with gitleaks...")
    let report = FileManager.default.temporaryDirectory.appendingPathComponent("gitleaks-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: report) }
    let captured = try Shell.capture(
      "gitleaks",
      [
        "stdin", "--no-banner", "--redact", "--verbose", "--report-format", "json", "--report-path", report.path,
      ], input: Data(diff.utf8))
    let printed = String(decoding: captured.output + captured.errors, as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if !printed.isEmpty {
      console.print(printed)
    }
    guard captured.status == 0 else {
      let findings = (try? Data(contentsOf: report)).map { locate(report: $0, in: diff) } ?? []
      for finding in findings {
        console.printError(finding)
      }
      console.printError("Secrets found (gitleaks).")
      return false
    }
    console.print("No leaks found (gitleaks).")
    return true
  }

  // MARK: Pure parts

  /// Returns where each finding of a gitleaks JSON `report` on `diff`, a `leakDiff`, is: its file, which gitleaks
  /// cannot tell from its standard input, and its rule.
  static func locate(report: Data, in diff: String) -> [String] {
    struct Finding: Decodable {
      let line: Int
      let rule: String

      enum CodingKeys: String, CodingKey {
        case line = "StartLine"
        case rule = "RuleID"
      }
    }
    guard let findings = try? JSONDecoder().decode([Finding].self, from: report) else {
      return []
    }
    return findings.map { finding in
      let file = Self.file(ofLine: finding.line, in: diff) ?? "an unknown file"
      return "In \(file), line \(finding.line) of the diff (\(finding.rule))"
    }
  }

  /// Returns the file of the line `number`, from 1, of `diff`, a `leakDiff`: the one its `diff --git` header above names.
  static func file(ofLine number: Int, in diff: String) -> String? {
    let lines = diff.split(separator: "\n", omittingEmptySubsequences: false).prefix(number)
    guard let header = lines.last(where: { $0.hasPrefix("diff --git ") }),
      let range = header.range(of: " b/", options: .backwards)
    else {
      return nil
    }
    return String(header[range.upperBound...])
  }

  /// Returns the instructions of the check, `host` the name of this machine.
  static func prompt(host: String) -> String {
    return """
      You are a security reviewer. The input is a git diff about to be pushed to a public repository.
      It only contains the file headers and the added lines.
      Only consider added lines (starting with "+", excluding "+++" file headers).
      The messages of the commits about to be pushed come as the added lines of a COMMIT_MESSAGES file: check them too.
      Report:
      - type "secret": API keys, tokens, passwords, private keys, credentials, auth headers, connection strings with credentials.
      - type "path": absolute paths starting with /Users/ or /home/ (e.g. /Users/alice/foo, /home/bob/bar).
      - type "machine": the host name of this machine, given below, or other identifiers of a private machine (serial numbers, private IP addresses, MAC addresses).
      Do NOT report placeholders, environment variable references ($HOME, $PATH, ~/...), example values, or other system paths (/usr/bin, /opt/homebrew, /tmp, /etc).
      Reply ONLY with JSON: {"findings": [{"type": "secret"|"path", "file": "...", "value": "<exact offending text>", "reason": "..."}]}
      Use an empty findings array when there is nothing to report.
      The host name of this machine: \(host)

      """
  }

  /// Returns the short host name of this machine, as `hostname -s` prints it.
  static func hostName() -> String {
    return String(ProcessInfo.processInfo.hostName.split(separator: ".").first ?? "")
  }

  /// Returns the diff the checks read: only the file headers and added lines of `diff`, removed lines cannot leak
  /// anything, then `messages`, the unpushed commit messages, as the added lines of a `COMMIT_MESSAGES` file, so every
  /// check reads them like the code.
  static func leakDiff(diff: String, messages: String) -> String {
    var lines = diff.split(separator: "\n", omittingEmptySubsequences: false)
      .filter { $0.hasPrefix("diff --git") || $0.hasPrefix("+") }.map(String.init)
    if !messages.isEmpty {
      lines.append("diff --git a/COMMIT_MESSAGES b/COMMIT_MESSAGES")
      var messageLines = messages.split(separator: "\n", omittingEmptySubsequences: false)
      if messageLines.last == "" {
        messageLines.removeLast()
      }
      lines += messageLines.map { "+\($0)" }
    }
    return lines.map { $0 + "\n" }.joined()
  }

  /// Returns `input` in parts of at most `maxBytes`, cut before a file header (`diff --git`). A file longer than that is
  /// cut between its lines, its header repeated at the top of the next part.
  static func chunks(_ input: String, maxBytes: Int) -> [String] {
    var lines = input.split(separator: "\n", omittingEmptySubsequences: false)
    if lines.last == "" {
      lines.removeLast()
    }
    var chunks: [String] = []
    var chunk = ""
    var size = 0
    var header = ""
    for line in lines {
      let text = String(line) + "\n"
      let length = text.utf8.count
      if size > 0, size + length > maxBytes {
        chunks.append(chunk)
        chunk = ""
        size = 0
        if !line.hasPrefix("diff --git ") {
          chunk = header
          size = header.utf8.count
        }
      }
      if line.hasPrefix("diff --git ") {
        header = text
      }
      chunk += text
      size += length
    }
    if size > 0 {
      chunks.append(chunk)
    }
    return chunks
  }

  /// Returns the findings of a reviewer's `reply`, one `- [type] file: value` and its reason each, or nil when it holds
  /// no JSON. Agents may wrap the JSON in prose or code fences, and small models over-report paths, so only the paths
  /// that really are user specific are kept.
  static func findings(in reply: String) -> [String]? {
    guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
      let object = try? JSONSerialization.jsonObject(with: Data(reply[start...end].utf8)) as? [String: Any]
    else {
      return nil
    }
    let findings = object["findings"] as? [[String: Any]] ?? []
    return findings.compactMap { finding in
      func field(_ key: String) -> String {
        guard let value = finding[key], !(value is NSNull) else {
          return "null"
        }
        return value as? String ?? "\(value)"
      }
      let value = (finding["value"] as? String) ?? ""
      if field("type") == "path", value.range(of: #"/(Users|home)/[^/\s]+"#, options: .regularExpression) == nil {
        return nil
      }
      return "- [\(field("type"))] \(field("file")): \(field("value"))\n  \(field("reason"))"
    }
  }
}
