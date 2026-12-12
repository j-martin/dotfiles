import Foundation
import Testing

@testable import MinigunCore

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
    #expect(try script.prompter.pick("Repos", items: ["a", "b", "c"], multiple: true, preselected: [2]) == [2, 0])
    #expect(
      PromptProtocol.request(in: script.written[0])
        == PromptRequest(kind: .pick, title: "Repos", items: ["a", "b", "c"], multiple: true, preselected: [2]))
  }

  @Test func sendsTheKeysAndReadsTheKeyPressed() throws {
    let key = PromptKey(key: "f", title: "favorite")
    let script = Script([PromptProtocol.line(PromptAnswer(picked: [0], key: "f", highlighted: 2))])
    #expect(
      try script.prompter.pick("Repos", items: ["a", "b", "c"], multiple: true, preselected: [], keys: [key])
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
}
