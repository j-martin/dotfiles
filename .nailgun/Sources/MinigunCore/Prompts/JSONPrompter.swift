import Foundation

/// A prompt sent as one JSON line by `space … --prompts json`, for a UI to answer.
public struct PromptRequest: Codable, Equatable, Sendable {
  /// What kind of prompt it is.
  public enum Kind: String, Codable, Sendable {
    case pick, text, confirm
  }

  public var kind: Kind
  public var title: String
  public var items: [String]?
  public var multiple: Bool?
  public var preselected: [Int]?
  public var initial: String?
  public var defaultAnswer: Bool?
  /// The keys a pick offers besides ⏎, answered with `PromptAnswer.key`.
  public var keys: [PromptKey]?

  enum CodingKeys: String, CodingKey {
    case kind, title, items, multiple, preselected, initial, keys
    case defaultAnswer = "default"
  }

  /// Returns a request.
  public init(
    kind: Kind, title: String, items: [String]? = nil, multiple: Bool? = nil, preselected: [Int]? = nil,
    initial: String? = nil, defaultAnswer: Bool? = nil, keys: [PromptKey]? = nil
  ) {
    self.keys = keys
    self.kind = kind
    self.title = title
    self.items = items
    self.multiple = multiple
    self.preselected = preselected
    self.initial = initial
    self.defaultAnswer = defaultAnswer
  }
}

/// The answer to a `PromptRequest`, one JSON line; nil fields mean cancelled.
public struct PromptAnswer: Codable, Equatable, Sendable {
  /// The items picked, or with `key`, the marked ones.
  public var picked: [Int]?
  public var text: String?
  public var confirmed: Bool?
  /// The key of `PromptRequest.keys` pressed, on the `highlighted` item.
  public var key: String?
  public var highlighted: Int?

  /// Returns an answer.
  public init(
    picked: [Int]? = nil, text: String? = nil, confirmed: Bool? = nil, key: String? = nil, highlighted: Int? = nil
  ) {
    self.key = key
    self.highlighted = highlighted
    self.picked = picked
    self.text = text
    self.confirmed = confirmed
  }
}

/// The JSON prompt protocol: a prompt line is `{"prompt": <PromptRequest>}`, on its own line among the reports.
public enum PromptProtocol {
  struct Envelope: Codable {
    var prompt: PromptRequest
  }

  /// Returns the line sending `request`, without its newline.
  public static func line(_ request: PromptRequest) -> String {
    let data = (try? JSONEncoder().encode(Envelope(prompt: request))) ?? Data()
    return String(decoding: data, as: UTF8.self)
  }

  /// Returns the prompt a line sends, nil for another line, e.g. a report.
  public static func request(in line: String) -> PromptRequest? {
    guard line.hasPrefix("{\"prompt\"") else {
      return nil
    }
    return try? JSONDecoder().decode(Envelope.self, from: Data(line.utf8)).prompt
  }

  /// Returns the line answering a prompt, without its newline.
  public static func line(_ answer: PromptAnswer) -> String {
    return String(decoding: (try? JSONEncoder().encode(answer)) ?? Data(), as: UTF8.self)
  }

  /// Returns the answer a line holds, nil when it holds none.
  public static func answer(in line: String) -> PromptAnswer? {
    return try? JSONDecoder().decode(PromptAnswer.self, from: Data(line.utf8))
  }
}

/// Prompts through the JSON prompt protocol: writes each prompt to `write` (stderr by default) and reads its answer
/// from `readLine` (stdin by default), for nailgun to answer with its picker, e.g. through `hc exec -i --on <box>`.
public struct JSONPrompter: Prompter {
  var write: (String) -> Void
  var readAnswer: () -> String?

  /// Returns the prompter, on stderr and stdin unless given.
  public init(
    write: @escaping (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) },
    readAnswer: @escaping () -> String? = { Swift.readLine() }
  ) {
    self.write = write
    self.readAnswer = readAnswer
  }

  private func ask(_ request: PromptRequest) throws -> PromptAnswer {
    write(PromptProtocol.line(request))
    guard let line = readAnswer(), let answer = PromptProtocol.answer(in: line) else {
      throw PromptCancelled(request.title)
    }
    return answer
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    guard
      case .picked(let picked) = try pick(title, items: items, multiple: multiple, preselected: preselected, keys: [])
    else {
      throw PromptCancelled(title)
    }
    return picked
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey]) throws
    -> PickOutcome
  {
    let answer = try ask(
      PromptRequest(
        kind: .pick, title: title, items: items, multiple: multiple, preselected: preselected.sorted(),
        keys: keys.isEmpty ? nil : keys))
    if let key = answer.key, let highlighted = answer.highlighted {
      return .key(key, highlighted: highlighted, marked: answer.picked ?? [])
    }
    guard let picked = answer.picked, !picked.isEmpty else {
      throw PromptCancelled(title)
    }
    return .picked(picked)
  }

  public func text(_ title: String, initial: String) throws -> String {
    guard let text = try ask(PromptRequest(kind: .text, title: title, initial: initial)).text else {
      throw PromptCancelled(title)
    }
    return text.isEmpty ? initial : text
  }

  public func confirm(_ title: String, default: Bool) throws -> Bool {
    guard let confirmed = try ask(PromptRequest(kind: .confirm, title: title, defaultAnswer: `default`)).confirmed
    else {
      throw PromptCancelled(title)
    }
    return confirmed
  }
}
