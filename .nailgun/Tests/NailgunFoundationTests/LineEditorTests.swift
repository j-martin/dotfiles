import NailgunFoundation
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

  @Test func decodesModifiedArrowAndWordEditingCSISequences() {
    #expect(LineEditor.decodeCSI("1;3D") == .wordLeft)
    #expect(LineEditor.decodeCSI("1;5D") == .wordLeft)
    #expect(LineEditor.decodeCSI("3D") == .wordLeft)
    #expect(LineEditor.decodeCSI("5D") == .wordLeft)
    #expect(LineEditor.decodeCSI("1;3C") == .wordRight)
    #expect(LineEditor.decodeCSI("1;5C") == .wordRight)
    #expect(LineEditor.decodeCSI("3C") == .wordRight)
    #expect(LineEditor.decodeCSI("5C") == .wordRight)
    #expect(LineEditor.decodeCSI("1;9D") == .home)
    #expect(LineEditor.decodeCSI("1;9C") == .end)
    #expect(LineEditor.decodeCSI("3;3~") == .killWordForward)
    #expect(LineEditor.decodeCSI("127;3u") == .killWordBackward)
    #expect(LineEditor.decodeCSI("127;9u") == .killToStart)
    #expect(LineEditor.decodeCSI("13;2u") == .newline)
  }

  @Test func placesTheCursorOnTheRowsALongLineWrapsTo() {
    let placed = LineEditor.layout(widths: [25], cursorLine: 0, cursorWidth: 25, columns: 10)
    #expect(placed.cursorRow == 2)
    #expect(placed.cursorColumn == 5)
    #expect(placed.totalRows == 3)
  }

  @Test func countsTheWrappedRowsOfTheLinesBeforeTheCursor() {
    let placed = LineEditor.layout(widths: [25, 4, 12], cursorLine: 2, cursorWidth: 11, columns: 10)
    #expect(placed.cursorRow == 5)
    #expect(placed.cursorColumn == 1)
    #expect(placed.totalRows == 6)
  }

  @Test func givesALineFillingItsRowsTheRowTheCursorEndsOn() {
    let placed = LineEditor.layout(widths: [20], cursorLine: 0, cursorWidth: 20, columns: 10)
    #expect(placed.cursorRow == 2)
    #expect(placed.cursorColumn == 0)
    #expect(placed.totalRows == 3)
  }
}
