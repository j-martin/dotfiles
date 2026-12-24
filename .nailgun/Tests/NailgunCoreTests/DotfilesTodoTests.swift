import Testing

@testable import NailgunCore

@Suite struct DotfilesTodoTests {
  @Test func titlesATodoWithItsType() {
    #expect(
      DotfilesTodo.title(text: " pause on F3 ", type: "nailgun, space/herdr") == "nailgun, space/herdr: pause on F3")
    #expect(DotfilesTodo.title(text: "pause on F3", type: nil) == "pause on F3")
    #expect(DotfilesTodo.title(text: "pause on F3", type: " ") == "pause on F3")
  }

  @Test func readsTheTypeBackFromTheTitle() {
    let item = DotfilesTodo.item(
      ReminderItem(id: "1", name: "nailgun, space/herdr: pause on F3: twice", body: "n", completed: false))
    #expect(item.type == "nailgun, space/herdr")
    #expect(item.text == "pause on F3: twice")
    #expect(!item.question)
  }

  @Test func leavesATitleWithoutATypeWhole() {
    let item = DotfilesTodo.item(ReminderItem(id: "1", name: "Fix: the Login", body: "", completed: false))
    #expect(item.type == nil)
    #expect(item.text == "Fix: the Login")
  }

  @Test func readsAQuestion() {
    let item = DotfilesTodo.item(ReminderItem(id: "2", name: "Q: Test: press F3 twice", body: "", completed: false))
    #expect(item.question)
    #expect(item.type == nil)
    #expect(item.text == "Test: press F3 twice")
    #expect(DotfilesTodo.question(item.text) == "Q: Test: press F3 twice")
  }

  @Test func addsTheDoneSummaryToTheNotes() {
    #expect(DotfilesTodo.doneNotes("Some notes\n", summary: "did it (abc123)") == "Some notes\n\nDone: did it (abc123)")
    #expect(DotfilesTodo.doneNotes("", summary: "did it") == "Done: did it")
    #expect(DotfilesTodo.doneNotes("Kept", summary: nil) == "Kept")
  }

  @Test func listsTheTodosThenTheQuestions() {
    let items = [
      DotfilesTodo.Item(id: "q", type: nil, text: "test it", notes: "", question: true, completed: false),
      DotfilesTodo.Item(id: "t", type: "shell", text: "fix it", notes: "", question: false, completed: false),
    ]
    #expect(DotfilesTodo.lines(items) == ["t\tshell: fix it", "q\tQ: test it"])
  }

  @Test func readsTheTypesOfTypesYAML() {
    #expect(
      DotfilesTodo.types(yaml: "# Change types\n- nailgun, space/herdr\n- shell\n-  \n") == [
        "nailgun, space/herdr", "shell",
      ])
  }

  @Test func prefixesSynchronousNotesOnce() {
    #expect(DotfilesTodo.synchronousNotes(nil, synchronous: false) == nil)
    #expect(DotfilesTodo.synchronousNotes("context", synchronous: false) == "context")
    #expect(DotfilesTodo.synchronousNotes(nil, synchronous: true) == "synchronous: true")
    #expect(DotfilesTodo.synchronousNotes("context", synchronous: true) == "synchronous: true\n\ncontext")
    #expect(DotfilesTodo.synchronousNotes("synchronous: true\nmore", synchronous: true) == "synchronous: true\nmore")
  }

  @Test func appendsANewTypeOnceToTypesYAML() {
    let initial = "- nailgun\n- shell\n"
    #expect(DotfilesTodo.appendingType("herdr", to: initial) == "- nailgun\n- shell\n- herdr\n")
    #expect(DotfilesTodo.appendingType("shell", to: initial) == initial)
    #expect(DotfilesTodo.appendingType(" ", to: initial) == initial)
    #expect(DotfilesTodo.appendingType("herdr", to: "- nailgun") == "- nailgun\n- herdr\n")
  }

  @Test func readsEveryReminderOfTheQuestionsListAsAQuestion() {
    let legacy = DotfilesTodo.questionItem(ReminderItem(id: "a", name: "Q: test it", body: "Task: x", completed: false))
    let plain = DotfilesTodo.questionItem(ReminderItem(id: "b", name: "nailgun: test it", body: "", completed: true))
    #expect(
      legacy
        == DotfilesTodo.Item(id: "a", type: nil, text: "test it", notes: "Task: x", question: true, completed: false))
    #expect(plain.text == "nailgun: test it")
    #expect(plain.question)
    #expect(DotfilesTodo.lines([plain]) == ["b\tQ: nailgun: test it"])
  }

  @Test func listsTheLastTypePickedFirst() {
    let types = ["nailgun", "shell", "herdr"]
    #expect(DotfilesTodo.types(types, lastFirst: "herdr") == ["herdr", "nailgun", "shell"])
    #expect(DotfilesTodo.types(types, lastFirst: "gone") == types)
    #expect(DotfilesTodo.types(types, lastFirst: nil) == types)
  }

  @Test func splitsMultiLineTextIntoTitleAndNotes() {
    let single = DotfilesTodo.splitTitleAndNotes("just one line", notes: nil)
    #expect(single.title == "just one line")
    #expect(single.notes == nil)

    let multi = DotfilesTodo.splitTitleAndNotes("first line\nsecond line\nthird line", notes: "context")
    #expect(multi.title == "first line")
    #expect(multi.notes == "second line\nthird line\n\ncontext")

    let multiNoExisting = DotfilesTodo.splitTitleAndNotes("first\n\ndetails", notes: nil)
    #expect(multiNoExisting.title == "first")
    #expect(multiNoExisting.notes == "details")
  }

  @Test func buildsReminderURLsAndOSC8Hyperlinks() {
    #expect(
      DotfilesTodo.url(id: "796F0C8F-9F27-4C03-81EF-845DA17D8CEA")
        == "x-apple-reminderkit://REMCDReminder/796F0C8F-9F27-4C03-81EF-845DA17D8CEA")
    let linked = DotfilesTodo.lines(
      [DotfilesTodo.Item(id: "ID-1", type: "shell", text: "fix it", notes: "", question: false, completed: false)],
      hyperlinks: true)
    #expect(
      linked == [
        "\u{1B}]8;;x-apple-reminderkit://REMCDReminder/ID-1\u{1B}\\ID-1\u{1B}]8;;\u{1B}\\\t"
          + "\u{1B}]8;;x-apple-reminderkit://REMCDReminder/ID-1\u{1B}\\shell: fix it\u{1B}]8;;\u{1B}\\"
      ])
  }

  @Test func fallbackTextIsTheTitleThenTheNotes() {
    #expect(DotfilesTodo.fallbackText(title: "nailgun, x", notes: nil) == "nailgun, x")
    #expect(DotfilesTodo.fallbackText(title: "nailgun, x", notes: "") == "nailgun, x")
    #expect(DotfilesTodo.fallbackText(title: "nailgun, x", notes: "more") == "nailgun, x\n\nmore")
  }

  @Test func aLongFirstLineKeepsItsFirstSentenceAsTitle() {
    let text =
      "hto, when entering long text, take the first sentence as the title. The rest, e.g. this, goes to the notes"
      + " with the other lines.\nmore"
    let split = DotfilesTodo.splitTitleAndNotes(text, notes: "context")
    #expect(split.title == "hto, when entering long text, take the first sentence as the title.")
    #expect(split.notes == "The rest, e.g. this, goes to the notes with the other lines.\nmore\n\ncontext")
  }

  @Test func aShortOrUnpunctuatedLineStaysTheTitle() {
    #expect(DotfilesTodo.splitTitleAndNotes("Fix it. Then test it.", notes: nil).title == "Fix it. Then test it.")
    let long = String(repeating: "word ", count: 30).trimmingCharacters(in: .whitespaces)
    #expect(DotfilesTodo.splitTitleAndNotes(long, notes: nil) == (long, nil))
    let abbreviation =
      "Use a picker, e.g. the clipboard one, for everything that lists items in nailgun and in the"
      + " terminal. Then the rest"
    #expect(
      DotfilesTodo.splitTitleAndNotes(abbreviation, notes: nil).title
        == "Use a picker, e.g. the clipboard one, for everything that lists items in nailgun and in the terminal.")
  }

  @Test func aQuestionsNotesEndWithTheAnswerLine() {
    #expect(DotfilesTodo.questionNotes("Task: x") == "Task: x\n\nAnswer: ")
    #expect(DotfilesTodo.questionNotes(nil) == "Answer: ")
  }

  @Test func theAnswerIsWhatFollowsTheAnswerLine() {
    #expect(DotfilesTodo.answer(in: "Task: x\n\nAnswer: ") == nil)
    #expect(DotfilesTodo.answer(in: "Task: x") == nil)
    #expect(DotfilesTodo.answer(in: "Task: x\n\nAnswer: yes, do it") == "yes, do it")
    #expect(DotfilesTodo.answer(in: "Task: x\n\nAnswer:\nkeep it\nbut rename it\n") == "keep it\nbut rename it")
  }

  @Test func anAnsweredQuestionShowsItsAnswer() {
    let question = DotfilesTodo.questionItem(
      ReminderItem(id: "3", name: "Test the picker", body: "Task: x\n\nAnswer: works\nmostly", completed: false))
    #expect(question.answer == "works\nmostly")
    #expect(DotfilesTodo.lines([question]) == ["3\tQ: Test the picker → works"])
    let todo = DotfilesTodo.item(ReminderItem(id: "4", name: "a: b", body: "Answer: no", completed: false))
    #expect(todo.answer == nil)
  }
}
