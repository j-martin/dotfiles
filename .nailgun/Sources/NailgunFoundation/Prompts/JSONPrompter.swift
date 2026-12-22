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
  /// The tabs of a pick among tabs, instead of `items`, answered with `PromptAnswer.tab`.
  public var tabs: [PromptTab]?
  /// The tab of `tabs` shown first, the first one when nil.
  public var tab: Int?

  enum CodingKeys: String, CodingKey {
    case kind, title, items, multiple, preselected, initial, keys, tabs, tab
    case defaultAnswer = "default"
  }

  /// Returns a request.
  public init(
    kind: Kind, title: String, items: [String]? = nil, multiple: Bool? = nil, preselected: [Int]? = nil,
    initial: String? = nil, defaultAnswer: Bool? = nil, keys: [PromptKey]? = nil, tabs: [PromptTab]? = nil,
    tab: Int? = nil
  ) {
    self.keys = keys
    self.tabs = tabs
    self.tab = tab
    self.kind = kind
    self.title = title
    self.items = items
    self.multiple = multiple
    self.preselected = preselected
    self.initial = initial
    self.defaultAnswer = defaultAnswer
  }
}

/// A tab of a pick among tabs: its title, its items, the keys it offers besides ⏎, and whether its items have details,
/// sent as `PromptDetail` lines once the UI asks for them with `PromptShow` lines.
public struct PromptTab: Codable, Equatable, Sendable {
  public var title: String
  public var items: [String]
  public var searchTerms: [String]?
  /// The first of the search-only items, see `PickerModel.searchOnlyFrom`.
  public var searchOnlyFrom: Int?
  public var keys: [PromptKey]?
  public var details: Bool?

  /// Returns a tab.
  public init(
    title: String, items: [String], searchTerms: [String]? = nil, searchOnlyFrom: Int? = nil,
    keys: [PromptKey]? = nil, details: Bool? = nil
  ) {
    self.title = title
    self.items = items
    self.searchTerms = searchTerms
    self.searchOnlyFrom = searchOnlyFrom
    self.keys = keys
    self.details = details
  }
}

/// The details of an item of a tab, sent while a pick among tabs is open, again each time they change.
public struct PromptDetail: Codable, Equatable, Sendable {
  public var tab: Int
  public var item: Int
  public var text: String
  public var updated: Date?
  public var updating: Bool

  /// Returns the details of `item` of `tab`, their colors dropped: nailgun's picker shows plain text.
  public init(tab: Int, item: Int, entry: PickerDetails.Entry) {
    self.tab = tab
    self.item = item
    self.text = ANSI.strip(entry.text)
    self.updated = entry.updated
    self.updating = entry.updating
  }

  /// What the details pane shows of them.
  public var entry: PickerDetails.Entry {
    return PickerDetails.Entry(text: text, updated: updated, updating: updating)
  }
}

/// An item of a tab the UI shows, whose details it asks for, sent while a pick among tabs is open.
public struct PromptShow: Codable, Equatable, Hashable, Sendable {
  public var tab: Int
  public var item: Int

  /// Returns the item `item` of `tab`.
  public init(tab: Int, item: Int) {
    self.tab = tab
    self.item = item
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
  /// The tab of a pick among tabs `picked` and `highlighted` are in.
  public var tab: Int?
  /// The query typed in the picker when the item was chosen.
  public var query: String?

  /// Returns an answer.
  public init(
    picked: [Int]? = nil, text: String? = nil, confirmed: Bool? = nil, key: String? = nil, highlighted: Int? = nil,
    tab: Int? = nil, query: String? = nil
  ) {
    self.tab = tab
    self.query = query
    self.key = key
    self.highlighted = highlighted
    self.picked = picked
    self.text = text
    self.confirmed = confirmed
  }
}

/// The JSON prompt protocol: a prompt line is `{"prompt": <PromptRequest>}`, on its own line among the reports, and
/// its answer a `PromptAnswer` line. While a pick among tabs is open, the UI sends `{"show": <PromptShow>}` lines for
/// the items it shows, and the command `{"details": <PromptDetail>}` lines with their details, as they change.
public enum PromptProtocol {
  struct Envelope: Codable {
    var prompt: PromptRequest
  }

  struct DetailEnvelope: Codable {
    var details: PromptDetail
  }

  struct ShowEnvelope: Codable {
    var show: PromptShow
  }

  /// Returns the line sending `detail`, without its newline.
  public static func line(_ detail: PromptDetail) -> String {
    return String(decoding: (try? JSONEncoder().encode(DetailEnvelope(details: detail))) ?? Data(), as: UTF8.self)
  }

  /// Returns the details a line sends, nil for another line.
  public static func detail(in line: String) -> PromptDetail? {
    guard line.hasPrefix("{\"details\"") else {
      return nil
    }
    return try? JSONDecoder().decode(DetailEnvelope.self, from: Data(line.utf8)).details
  }

  /// Returns the line asking for the details of `show`, without its newline.
  public static func line(_ show: PromptShow) -> String {
    return String(decoding: (try? JSONEncoder().encode(ShowEnvelope(show: show))) ?? Data(), as: UTF8.self)
  }

  /// Returns the item a line asks the details of, nil for another line, e.g. an answer.
  public static func show(in line: String) -> PromptShow? {
    guard line.hasPrefix("{\"show\"") else {
      return nil
    }
    return try? JSONDecoder().decode(ShowEnvelope.self, from: Data(line.utf8)).show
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

extension PromptProtocol {
  /// Returns the answer of `prompter` to `request`, an empty one, read as cancelled, when it was cancelled or cannot be
  /// shown, e.g. a pick among tabs or without a terminal.
  public static func answer(_ request: PromptRequest, with prompter: Prompter) -> PromptAnswer {
    do {
      switch request.kind {
      case .confirm:
        return PromptAnswer(confirmed: try prompter.confirm(request.title, default: request.defaultAnswer ?? false))
      case .text:
        return PromptAnswer(text: try prompter.text(request.title, initial: request.initial ?? ""))
      case .pick:
        guard let items = request.items else {
          return PromptAnswer()
        }
        let picked = try prompter.pick(
          request.title, items: items, multiple: request.multiple ?? false,
          preselected: Set(request.preselected ?? []))
        return PromptAnswer(picked: picked)
      }
    } catch {
      return PromptAnswer()
    }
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
      throw PromptCancelled("Cancelled: \(request.title)")
    }
    return answer
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    guard
      case .picked(let picked) = try pick(title, items: items, multiple: multiple, preselected: preselected, keys: [])
    else {
      throw PromptCancelled("Cancelled: \(title)")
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
      throw PromptCancelled("Cancelled: \(title)")
    }
    return .picked(picked)
  }

  public func pickOne(_ title: String, items: [String], details: PickerDetails) throws -> Int {
    return try pickOne(title, tabs: [PickerTab(title: "", items: items, details: details)]).item
  }

  public func pickOne(_ title: String, tabs: [PickerTab], selected: Int) throws -> TabPick {
    let request = PromptRequest(
      kind: .pick, title: title,
      tabs: tabs.map {
        PromptTab(
          title: $0.title, items: $0.items, searchTerms: $0.searchTerms, searchOnlyFrom: $0.searchOnlyFrom,
          keys: $0.keys.isEmpty ? nil : $0.keys,
          details: $0.details == nil ? nil : true)
      }, tab: selected == 0 ? nil : selected)
    write(PromptProtocol.line(request))
    let stream = DetailsStream(tabs.map(\.details), write: write)
    stream.start()
    defer { stream.stop() }
    while let line = readAnswer() {
      if let show = PromptProtocol.show(in: line) {
        stream.show(show)
        continue
      }
      guard let answer = PromptProtocol.answer(in: line) else {
        break
      }
      let tab = answer.tab ?? selected
      if let key = answer.key, let highlighted = answer.highlighted {
        return TabPick(tab: tab, item: highlighted, key: key, query: answer.query)
      }
      guard let picked = answer.picked?.first else {
        break
      }
      return TabPick(tab: tab, item: picked, query: answer.query)
    }
    throw PromptCancelled("Cancelled: \(title)")
  }

  public func text(_ title: String, initial: String) throws -> String {
    guard let text = try ask(PromptRequest(kind: .text, title: title, initial: initial)).text else {
      throw PromptCancelled("Cancelled: \(title)")
    }
    return text.isEmpty ? initial : text
  }

  public func confirm(_ title: String, default: Bool) throws -> Bool {
    guard let confirmed = try ask(PromptRequest(kind: .confirm, title: title, defaultAnswer: `default`)).confirmed
    else {
      throw PromptCancelled("Cancelled: \(title)")
    }
    return confirmed
  }
}

/// Sends the details of the items a pick among tabs shows, once asked for, then again each time they change, from a
/// background thread watching them.
final class DetailsStream: @unchecked Sendable {
  static let interval: TimeInterval = 0.2

  private let tabs: [PickerDetails?]
  private let write: (String) -> Void
  private let lock = NSLock()
  private var shown: [PromptShow] = []
  private var sent: [PromptShow: PickerDetails.Entry] = [:]
  private var running = false

  init(_ tabs: [PickerDetails?], write: @escaping (String) -> Void) {
    self.tabs = tabs
    self.write = write
  }

  /// Starts watching the details, when there are some.
  func start() {
    guard tabs.contains(where: { $0 != nil }) else {
      return
    }
    lock.withLock { running = true }
    Thread.detachNewThread { [self] in
      var versions = tabs.map { $0?.version ?? 0 }
      while lock.withLock({ running }) {
        Thread.sleep(forTimeInterval: Self.interval)
        for (tab, details) in tabs.enumerated() {
          guard let details, details.version != versions[tab] else {
            continue
          }
          versions[tab] = details.version
          for show in lock.withLock({ shown }) where show.tab == tab {
            send(show)
          }
        }
      }
    }
  }

  func stop() {
    lock.withLock { running = false }
  }

  /// Sends the details of `show`, asking for them first (see `PickerDetails.text`), and keeps sending their changes.
  func show(_ show: PromptShow) {
    guard tabs.indices.contains(show.tab), let details = tabs[show.tab] else {
      return
    }
    _ = details.text(show.item)
    lock.withLock {
      if !shown.contains(show) {
        shown.append(show)
      }
    }
    send(show)
  }

  /// Sends the details of `show` unless they were already sent as they are.
  private func send(_ show: PromptShow) {
    guard let details = tabs[show.tab] else {
      return
    }
    let entry = details.entry(show.item)
    lock.withLock {
      guard sent[show] != entry else {
        return
      }
      sent[show] = entry
      write(PromptProtocol.line(PromptDetail(tab: show.tab, item: show.item, entry: entry)))
    }
  }
}
