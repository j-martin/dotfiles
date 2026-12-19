import MinigunCore
import Testing

@Suite struct LineEditorTests {
  @Test func supportsEmacsReadlineNavigationAndEditing() {
    var editor = LineEditor(initial: "hello world")
    editor.apply(.home)
    #expect(editor.cursor == 0)
    editor.apply(.wordRight)
    #expect(editor.cursor == 5)
    editor.apply(.character("!"))
    #expect(editor.text == "hello! world")
    editor.apply(.end)
    editor.apply(.killWordBackward)
    #expect(editor.text == "hello! ")
    #expect(editor.killRing == "world")
    editor.apply(.yank)
    #expect(editor.text == "hello! world")
  }

  @Test func killsToEndAndStartAndYanks() {
    var editor = LineEditor(initial: "one two three")
    editor.apply(.wordLeft)
    editor.apply(.killToEnd)
    #expect(editor.text == "one two ")
    editor.apply(.killToStart)
    #expect(editor.text == "")
    editor.apply(.yank)
    #expect(editor.text == "one two ")
  }

  @Test func killsWordForwardAndTransposes() {
    var editor = LineEditor(initial: "ab cd")
    editor.apply(.home)
    editor.apply(.killWordForward)
    #expect(editor.text == " cd")
    editor.apply(.end)
    editor.apply(.transpose)
    #expect(editor.text == " dc")
  }

  @Test func eofDeletesForwardOrCancelsWhenEmpty() {
    var editor = LineEditor(initial: "a")
    editor.apply(.home)
    #expect(editor.apply(.eof) == .editing)
    #expect(editor.text == "")
    #expect(editor.apply(.eof) == .cancelled)
  }

  @Test func cancelIfEmptyNeverDiscardsTypedText() {
    var editor = LineEditor(initial: "keep me")
    #expect(editor.apply(.cancelIfEmpty) == .editing)
    #expect(editor.text == "keep me")
    #expect(editor.apply(.submit) == .submitted("keep me"))

    var empty = LineEditor()
    #expect(empty.apply(.cancelIfEmpty) == .cancelled)
  }

  @Test func supportsMultiLineEditingAndVerticalMovement() {
    var editor = LineEditor(initial: "first line")
    editor.apply(.newline)
    for char in "second" {
      editor.apply(.character(char))
    }
    #expect(editor.text == "first line\nsecond")
    editor.apply(.up)
    #expect(editor.cursor == 6)
    editor.apply(.end)
    #expect(editor.cursor == 10)
    editor.apply(.down)
    #expect(editor.cursor == editor.characters.count)
  }
}
