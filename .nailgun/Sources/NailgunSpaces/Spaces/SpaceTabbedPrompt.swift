import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// A pick among tabs of `space … --prompts json` (e.g. `space cd`'s) in nailgun's picker: its tabs above the rows,
/// each tab's ⌘ keys, and the highlighted item's details in the overlay beside it, asked for with `PromptShow` lines
/// and updated as the command sends them. Main thread only.
final class SpaceTabbedPrompt {
  private let request: PromptRequest
  private let tabs: [PromptTab]
  /// Writes a line to the command's input.
  private let send: (String) -> Void
  private var tab = 0
  private var details: [PromptShow: PickerDetails.Entry] = [:]
  private var asked: Set<PromptShow> = []
  private var shown: PromptShow?
  private var pickerID: UUID?

  init(_ request: PromptRequest, send: @escaping (String) -> Void) {
    self.request = request
    self.tabs = request.tabs ?? []
    self.send = send
    self.tab = request.tab.flatMap { (request.tabs ?? []).indices.contains($0) ? $0 : nil } ?? 0
  }

  /// Shows the picker, calling `completion` with the answer, an empty one when cancelled.
  func show(completion: @escaping (PromptAnswer) -> Void) {
    var picker = PickerRequest(
      placeholder: request.title.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? request.title,
      rows: { [self] query in
        let items = tabs.indices.contains(tab) ? tabs[tab].items : []
        let extra = tabs.indices.contains(tab) ? tabs[tab].searchTerms : nil
        let searchOnlyFrom = tabs.indices.contains(tab) ? tabs[tab].searchOnlyFrom : nil
        let effective = SpaceCd.normalizeQuery(query)
        return items.enumerated().map { PickerRow(text: $1, id: $0) }.filter { row in
          guard SpaceCd.lists(row.id, searchOnlyFrom: searchOnlyFrom, query: query) else {
            return false
          }
          let text =
            extra.flatMap { $0.indices.contains(row.id) && !$0[row.id].isEmpty ? row.text + " " + $0[row.id] : nil }
            ?? row.text
          return FuzzyMatcher.matches(text, query: effective)
        }
      },
      onChoose: { [self] row, query in
        completion(row.map { PromptAnswer(picked: [$0.id], tab: tab, query: query) } ?? PromptAnswer())
      },
      message: message)
    picker.tabs = tabs.count > 1 ? tabs.map(\.title) : []
    picker.tab = tab
    picker.onTab = { [self] index in
      tab = index
      if let pickerID {
        Picker.shared.refresh(id: pickerID, message: message)
      }
    }
    picker.preview = { [self] row in preview(row) }
    let keys = Set(tabs.flatMap { $0.keys ?? [] }.map(\.key))
    picker.keyActions = keys.sorted().map { key in
      PickerKeyAction(
        key: key, modifiers: .command,
        applies: { [self] _ in tabs[tab].keys?.contains { $0.key == key } ?? false },
        run: { [self] row in completion(PromptAnswer(key: key, highlighted: row.id, tab: tab)) },
        withoutRow: tabs.contains { $0.keys?.contains { $0.key == key && $0.withoutRow == true } ?? false })
    }
    pickerID = picker.id
    Picker.shared.show(picker)
  }

  /// Takes the details the command sent, showing them when they are the highlighted item's.
  func received(_ detail: PromptDetail) {
    let item = PromptShow(tab: detail.tab, item: detail.item)
    details[item] = detail.entry
    if item == shown, let pickerID {
      Picker.shared.refresh(id: pickerID, message: message)
    }
  }

  /// The title's second line, then the keys of the tab shown.
  private var message: String? {
    let second = request.title.split(separator: "\n", maxSplits: 1).dropFirst().first.map(String.init)
    let keys = tabs.indices.contains(tab) ? tabs[tab].keys ?? [] : []
    let hints = keys.isEmpty ? nil : keys.map { "⌘\($0.key.uppercased()) \($0.title)" }.joined(separator: ", ")
    let lines = [second, hints].compactMap { $0 }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }

  /// Returns the details of `row` for the overlay beside the picker, asking the command for them the first time.
  private func preview(_ row: PickerRow) -> PickerPreview? {
    guard tabs.indices.contains(tab), tabs[tab].details == true else {
      shown = nil
      return nil
    }
    let item = PromptShow(tab: tab, item: row.id)
    shown = item
    if asked.insert(item).inserted {
      send(PromptProtocol.line(item))
    }
    let text = PickerDetails.render(details[item] ?? PickerDetails.Entry(updating: true))
    return .text(text, title: tabs[tab].title.isEmpty ? nil : tabs[tab].title)
  }
}
