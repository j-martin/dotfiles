import AppKit
import NailgunKit

/// The dictation's text box at the top of the screen. Live, it shows the transcript as it is spoken; once ⇥ is
/// pressed or it is clicked, it becomes an editor taking the keyboard, without activating nailgun, so the app it
/// pastes into stays frontmost, as `Picker` does: ⏎ or ⌘⏎ submits the text, ⌥⏎ pastes it only, Escape closes it. The one exception to text
/// prompts going through `Picker`, since it edits in place what it showed live.
final class DictationEditor: NSObject, NSTextViewDelegate {
  private static let width: CGFloat = 680
  private static let height: CGFloat = 150
  private static let font = NSFont.systemFont(ofSize: 18)

  /// Called when clicked while live.
  var onClick: (() -> Void)?
  /// Called with the text on ⌘⏎ while editing, once closed.
  var onSubmit: ((String) -> Void)?
  /// Called with the text on ⌥⏎ while editing, once closed: pasted, not trained on. ⌥⏎ does nothing without it.
  var onPasteOnly: ((String) -> Void)?
  /// Called on Escape while editing, once closed.
  var onCancel: (() -> Void)?

  /// Whether it edits, else shows the transcript live.
  private(set) var isEditing = false
  /// Whether the text was typed into since editing began, so a late transcript does not replace it.
  private(set) var isEdited = false

  /// The text shown, without the live caret.
  var text: String { isEditing ? textView.string : liveText }

  /// The transcript shown live, followed by a blinking caret where the next words will appear.
  private var liveText = ""
  private var caretTimer: Timer?
  private var caretShown = true

  private let panel: EditorPanel
  private let textView: EditorTextView
  private let hint: NSTextField

  override init() {
    panel = EditorPanel(
      contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let scroll = NSScrollView(frame: NSRect(x: 16, y: 34, width: Self.width - 32, height: Self.height - 46))
    textView = EditorTextView(frame: scroll.bounds)
    hint = NSTextField(labelWithString: "")
    super.init()
    panel.level = .statusBar
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.onSubmit = { [weak self] in self?.submit() }

    let box = ClickView(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height))
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
    box.layer?.cornerRadius = 12
    box.onClick = { [weak self] in self?.clicked() }

    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    textView.font = Self.font
    textView.textColor = .white
    textView.insertionPointColor = .white
    textView.drawsBackground = false
    textView.isRichText = false
    textView.isEditable = false
    textView.isSelectable = false
    textView.allowsUndo = true
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isVerticallyResizable = true
    textView.autoresizingMask = [.width]
    textView.textContainer?.widthTracksTextView = true
    textView.delegate = self
    textView.onClick = { [weak self] in self?.clicked() }
    textView.onPasteOnly = { [weak self] in self?.pasteOnly() }
    textView.onCancel = { [weak self] in self?.cancel() }
    textView.onSubmit = { [weak self] in self?.submit() }
    scroll.documentView = textView

    hint.font = .systemFont(ofSize: 12)
    hint.textColor = .secondaryLabelColor
    hint.lineBreakMode = .byTruncatingTail
    hint.frame = NSRect(x: 16, y: 10, width: Self.width - 32, height: 18)

    box.addSubview(scroll)
    box.addSubview(hint)
    panel.contentView = box
  }

  /// Shows it live with `hint`, under the menu bar of the main screen.
  func showLive(hint text: String) {
    hint.stringValue = text
    position()
    panel.orderFrontRegardless()
    caretTimer?.invalidate()
    caretTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
      guard let self, !self.isEditing else {
        return
      }
      self.caretShown.toggle()
      self.renderLive()
    }
  }

  /// Shows it editing `text`, taking the keyboard, e.g. to correct a past dictation.
  func showEditing(_ text: String, hint: String) {
    setText(text)
    showLive(hint: hint)
    beginEditing(hint: hint)
  }

  /// Replaces the hint, e.g. once a double tap keeps dictating.
  func setHint(_ text: String) {
    hint.stringValue = text
  }

  /// Replaces the text, scrolled to its end, e.g. with the live transcript; not an edit.
  func setText(_ text: String) {
    guard isEditing else {
      if liveText != text {
        liveText = text
        caretShown = true
        renderLive()
      }
      return
    }
    guard textView.string != text else {
      return
    }
    textView.string = text
    textView.scrollToEndOfDocument(nil)
  }

  private var textAttributes: [NSAttributedString.Key: Any] {
    return [.font: Self.font, .foregroundColor: NSColor.white]
  }

  /// Shows `liveText` with the caret after it.
  private func renderLive() {
    let shown = NSMutableAttributedString(string: liveText, attributes: textAttributes)
    var caret = textAttributes
    caret[.foregroundColor] = caretShown ? NSColor.controlAccentColor : NSColor.clear
    shown.append(NSAttributedString(string: "▏", attributes: caret))
    textView.textStorage?.setAttributedString(shown)
    textView.scrollToEndOfDocument(nil)
  }

  /// Makes it an editor taking the keyboard, the cursor at the end.
  func beginEditing(hint text: String) {
    caretTimer?.invalidate()
    caretTimer = nil
    textView.typingAttributes = textAttributes
    textView.string = liveText
    isEditing = true
    isEdited = false
    textView.isEditable = true
    textView.isSelectable = true
    hint.stringValue = text
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(textView)
    textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
    PromptMarker.set("dictationEditor", busy: true)
  }

  /// Closes it, calling nothing.
  func close() {
    caretTimer?.invalidate()
    caretTimer = nil
    panel.orderOut(nil)
    if isEditing {
      PromptMarker.set("dictationEditor", busy: false)
    }
    isEditing = false
  }

  func textDidChange(_ notification: Notification) {
    isEdited = true
  }

  private func clicked() {
    if !isEditing {
      onClick?()
    }
  }

  private func submit() {
    guard isEditing else {
      return
    }
    let text = textView.string
    close()
    DispatchQueue.main.async { [onSubmit] in onSubmit?(text) }
  }

  private func pasteOnly() {
    guard isEditing, let onPasteOnly else {
      return
    }
    let text = textView.string
    close()
    DispatchQueue.main.async { onPasteOnly(text) }
  }

  private func cancel() {
    guard isEditing else {
      return
    }
    close()
    DispatchQueue.main.async { [onCancel] in onCancel?() }
  }

  private func position() {
    guard let screen = NSScreen.main else {
      return
    }
    let top = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top) - 8
    panel.setFrameOrigin(NSPoint(x: screen.frame.midX - Self.width / 2, y: top - Self.height))
  }
}

/// Takes the keyboard without activating nailgun, gives the editing keys the app has no Edit menu for, and submits on
/// ⌘⏎.
private final class EditorPanel: NSPanel {
  var onSubmit: (() -> Void)?

  override var canBecomeKey: Bool { true }

  private static let editActions: [String: Selector] = [
    "v": #selector(NSText.paste(_:)), "x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)),
    "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:")),
  ]

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
    if flags == .command, event.keyCode == 36 || event.keyCode == 76 {
      onSubmit?()
      return true
    }
    if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z",
      NSApp.sendAction(Selector(("redo:")), to: nil, from: self)
    {
      return true
    }
    if flags == .command, let key = event.charactersIgnoringModifiers, let action = Self.editActions[key],
      NSApp.sendAction(action, to: nil, from: self)
    {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}

/// The text, telling a click while it is not editable, Escape, ⏎, which submits it, and ⌥⏎: a dictation has no
/// newlines.
private final class EditorTextView: NSTextView {
  var onClick: (() -> Void)?
  var onCancel: (() -> Void)?
  var onSubmit: (() -> Void)?
  var onPasteOnly: (() -> Void)?

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    if isEditable {
      super.mouseDown(with: event)
    } else {
      onClick?()
    }
  }

  override func cancelOperation(_ sender: Any?) {
    onCancel?()
  }

  override func insertNewline(_ sender: Any?) {
    onSubmit?()
  }

  override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
    onPasteOnly?()
  }
}

/// The box around the text, telling a click.
private final class ClickView: NSView {
  var onClick: (() -> Void)?

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    onClick?()
  }
}
