import Testing

@testable import NailgunCore

@Suite struct OpenArgumentsTests {
  @Test func readsAPathAtItsLineAndColumn() {
    #expect(OpenArguments.parse(["a.go", "12", "3"]) == .position(path: "a.go", line: 12, column: 3))
    #expect(OpenArguments.parse(["a.go", "12"]) == .position(path: "a.go", line: 12, column: nil))
    #expect(OpenArguments.parse(["a.go", "", ""]) == .position(path: "a.go", line: nil, column: nil))
  }

  @Test func readsOtherArgumentsAsPaths() {
    #expect(OpenArguments.parse(["a.go"]) == .paths(["a.go"]))
    #expect(OpenArguments.parse(["a.go", "b.go"]) == .paths(["a.go", "b.go"]))
    #expect(OpenArguments.parse(["a.go", "1", "2", "3"]) == .paths(["a.go", "1", "2", "3"]))
  }

  @Test func readsADashAsStdin() {
    #expect(OpenArguments.parse(["-"]) == .stdin)
  }

  @Test func readsALeadingEditorOption() {
    #expect(OpenArguments.editorOption(["--editor", "emacs", "a.go", "3"]) == ("emacs", ["a.go", "3"]))
    #expect(OpenArguments.editorOption(["a.go"]) == (nil, ["a.go"]))
  }

  @Test func needsAPath() {
    #expect(OpenArguments.parse([]) == nil)
    #expect(OpenArguments.parse([""]) == nil)
  }

  @Test func recognizesReminderURLsAndBareUUIDs() {
    let id = "796F0C8F-9F27-4C03-81EF-845DA17D8CEA"
    let expected = "x-apple-reminderkit://REMCDReminder/\(id)"
    #expect(OpenArguments.reminderURL(of: expected, fileExists: { _ in false })?.absoluteString == expected)
    #expect(OpenArguments.reminderURL(of: "reminder:\(id)", fileExists: { _ in false })?.absoluteString == expected)
    #expect(OpenArguments.reminderURL(of: id, fileExists: { _ in false })?.absoluteString == expected)
    #expect(OpenArguments.reminderURL(of: id, fileExists: { _ in true }) == nil)
    #expect(OpenArguments.reminderURL(of: "README.md", fileExists: { _ in false }) == nil)
  }
}
