import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct JSONPrompterTests {
  /// A prompter answering with `answers` in order, recording the lines it wrote.
  final class Script: @unchecked Sendable {
    var written: [String] = []
    var answers: [String]

    init(_ answers: [String]) {
      self.answers = answers
    }

    var prompter: JSONPrompter {
      return JSONPrompter(
        write: { self.written.append($0) },
        readAnswer: { self.answers.isEmpty ? nil : self.answers.removeFirst() })
    }
  }

  @Test func sendsAPickAndReadsThePickedItems() throws {
    let script = Script([PromptProtocol.line(PromptAnswer(picked: [2, 0]))])
    #expect(
      try script.prompter.pick("Repositories", items: ["a", "b", "c"], multiple: true, preselected: [2]) == [2, 0])
    #expect(
      PromptProtocol.request(in: script.written[0])
        == PromptRequest(kind: .pick, title: "Repositories", items: ["a", "b", "c"], multiple: true, preselected: [2]))
  }

  @Test func sendsTheKeysAndReadsTheKeyPressed() throws {
    let key = PromptKey(key: "f", title: "favorite")
    let script = Script([PromptProtocol.line(PromptAnswer(picked: [0], key: "f", highlighted: 2))])
    #expect(
      try script.prompter.pick("Repositories", items: ["a", "b", "c"], multiple: true, preselected: [], keys: [key])
        == .key("f", highlighted: 2, marked: [0]))
    #expect(PromptProtocol.request(in: script.written[0])?.keys == [key])
  }

  @Test func roundTripsTextAndConfirm() throws {
    let script = Script([#"{"text":""}"#, #"{"confirmed":false}"#])
    #expect(try script.prompter.text("Name", initial: "x") == "x")
    #expect(try !script.prompter.confirm("Sure?", default: true))
    #expect(PromptProtocol.request(in: script.written[1])?.defaultAnswer == true)
  }

  @Test func cancelsOnAnEmptyAnswerOrEndOfInput() {
    #expect(throws: PromptCancelled.self) { try Script(["{}"]).prompter.confirm("Sure?", default: true) }
    #expect(throws: PromptCancelled.self) { try Script([]).prompter.text("Name", initial: "") }
  }

  @Test func tellsPromptLinesFromReports() {
    #expect(PromptProtocol.request(in: "Created ~/src/spaces/x") == nil)
    #expect(PromptProtocol.request(in: PromptProtocol.line(PromptRequest(kind: .text, title: "t")))?.title == "t")
  }

  @Test func sendsTabsThenTheDetailsShownAndReadsTheTabPicked() throws {
    let details = PickerDetails(texts: ["about a", "about b"])
    let script = Script([
      PromptProtocol.line(PromptShow(tab: 0, item: 1)),
      PromptProtocol.line(PromptShow(tab: 0, item: 1)),
      PromptProtocol.line(PromptShow(tab: 1, item: 0)),
      PromptProtocol.line(PromptAnswer(picked: [0], tab: 1)),
    ])
    let key = PromptKey(key: "t", title: "transition")
    let picked = try script.prompter.pickOne(
      "Space",
      tabs: [
        PickerTab(title: "Spaces", items: ["a", "b"], details: details),
        PickerTab(title: "Jira", items: ["PLT-1"], keys: [key]),
      ])
    #expect(picked == TabPick(tab: 1, item: 0))
    #expect(
      PromptProtocol.request(in: script.written[0])?.tabs == [
        PromptTab(title: "Spaces", items: ["a", "b"], details: true),
        PromptTab(title: "Jira", items: ["PLT-1"], keys: [key]),
      ])
    #expect(script.written.count == 2)
    #expect(PromptProtocol.detail(in: script.written[1])?.text == "about b")
  }

  @Test func asksToShowTheSelectedTabFirst() throws {
    let script = Script([PromptProtocol.line(PromptAnswer(picked: [0]))])
    let tabs = (0..<3).map { PickerTab(title: "\($0)", items: ["a"]) }
    #expect(try script.prompter.pickOne("Space", tabs: tabs, selected: 1) == TabPick(tab: 1, item: 0))
    #expect(PromptProtocol.request(in: script.written[0])?.tab == 1)
  }

  @Test func readsAKeyPressedInATab() throws {
    let script = Script([PromptProtocol.line(PromptAnswer(key: "t", highlighted: 2, tab: 3))])
    let tabs = (0..<4).map { PickerTab(title: "\($0)", items: ["a", "b", "c"]) }
    #expect(try script.prompter.pickOne("Space", tabs: tabs) == TabPick(tab: 3, item: 2, key: "t"))
    #expect(throws: PromptCancelled.self) { try Script(["{}"]).prompter.pickOne("Space", tabs: tabs) }
  }

  @Test func tellsDetailsAndShowLinesFromAnswers() {
    let show = PromptProtocol.line(PromptShow(tab: 1, item: 2))
    #expect(PromptProtocol.show(in: show) == PromptShow(tab: 1, item: 2))
    #expect(PromptProtocol.detail(in: show) == nil)
    let detail = PromptDetail(tab: 0, item: 3, entry: PickerDetails.Entry(text: "x", updating: true))
    #expect(PromptProtocol.detail(in: PromptProtocol.line(detail)) == detail)
    #expect(PromptProtocol.show(in: PromptProtocol.line(PromptAnswer(picked: [1]))) == nil)
  }
}
