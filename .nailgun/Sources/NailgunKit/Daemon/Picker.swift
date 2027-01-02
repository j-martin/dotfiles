import AppKit
import NailgunCore
import NailgunFoundation

/// A row of the picker; `id` identifies it for the caller.
package struct PickerRow {
  package var text: String
  package var subText: String?
  package var id: Int
  /// Image shown before the texts, e.g. an app's icon.
  package var icon: NSImage? = nil
  /// Its place in a tree, drawn with lines before its texts, e.g. an agent under its space.
  package var tree: TreeGuide? = nil
  /// Whether it shows only as context of the rows below, e.g. the space of a matching agent: the first other row is
  /// highlighted.
  package var isContext = false

  package init(
    text: String,
    subText: String? = nil,
    id: Int,
    icon: NSImage? = nil,
    tree: TreeGuide? = nil,
    isContext: Bool = false
  ) {
    self.text = text
    self.subText = subText
    self.id = id
    self.icon = icon
    self.tree = tree
    self.isContext = isContext
  }
}

/// What the overlay beside the picker shows for the highlighted row.
package enum PickerPreview {
  case image(NSImage)
  /// A text, e.g. a multiline clip, wrapped and cut to fit, under its `title` when set, e.g. `Markdown preview`.
  case text(String, title: String? = nil)

  /// Its text, nil for an image.
  package var text: String? {
    if case .text(let text, _) = self {
      return text
    }
    return nil
  }
}

/// A shortcut acting on the highlighted row, run once the picker is closed, e.g. ⇧⌘C copying a clip's path.
package struct PickerKeyAction {
  /// The key, as typed without modifiers, e.g. `c`.
  var key: String
  var modifiers: NSEvent.ModifierFlags
  /// Whether it acts on the row; the key is left to the picker otherwise.
  var applies: (PickerRow) -> Bool
  var run: (PickerRow) -> Void
  /// Whether the picker stays open, e.g. to play the highlighted row's clip, else it closes first.
  var keepsOpen = false
  /// Whether it also runs when no row is shown, on a row of id -1, e.g. creating one.
  var withoutRow = false

  package init(
    key: String,
    modifiers: NSEvent.ModifierFlags,
    applies: @escaping (PickerRow) -> Bool,
    run: @escaping (PickerRow) -> Void,
    keepsOpen: Bool = false,
    withoutRow: Bool = false
  ) {
    self.key = key
    self.modifiers = modifiers
    self.applies = applies
    self.run = run
    self.keepsOpen = keepsOpen
    self.withoutRow = withoutRow
  }
}

/// The search of a typed query, run off the main thread so typing never waits for it, see `PickerRequest.search`.
package struct PickerSearch {
  /// Returns the matching rows on a background queue, reading only what it captured, e.g. a copy of the clipboard
  /// history.
  var rows: () -> [PickerRow]
  /// Called on the main thread with them, returning the rows shown, e.g. keeping what the rows' ids point to, or with
  /// icons from a cache only the main thread touches.
  var finish: ([PickerRow]) -> [PickerRow] = { $0 }

  package init(
    rows: @escaping () -> [PickerRow],
    finish: @escaping ([PickerRow]) -> [PickerRow] = { $0 }
  ) {
    self.rows = rows
    self.finish = finish
  }
}

/// How a picker takes dictation (see `DictationModule`): the dictation key dictates into its query.
package enum PickerDictation {
  /// When the dictation key is pressed.
  case available
  /// As soon as the picker opens, music paused, e.g. to dictate a reminder: an opt-in.
  case listening
  /// Never: the dictation key dictates into the focused app's text box instead.
  case off
}

/// What the picker shows, and what happens on a pick.
package struct PickerRequest {
  /// Makes it a multiselect: ⇥ marks or unmarks the highlighted row, ⇧⇥ marks every shown row or, when all are
  /// marked, unmarks them, ⌘R inverts the marks of the shown rows, and ⏎ calls it with the marked rows, in
  /// their order, else the highlighted one, instead of `onChoose`, which still gets a cancel.
  package var onChooseMany: (([PickerRow]) -> Void)? = nil
  /// The ids of the rows a multiselect starts with marked.
  package var marked: Set<Int> = []
  /// Identifies it, e.g. to `refresh` it only while it is still shown.
  package let id = UUID()
  var placeholder: String
  /// Text the query starts with, editable, e.g. the clipboard to remind about.
  var query: String = ""
  /// Returns the rows matching the typed query. Not read when `search` is set, except by a multiselect.
  var rows: (String) -> [PickerRow] = { _ in [] }
  /// Returns, on the main thread, the search of the typed query, run on a background queue instead of `rows`: typing
  /// never waits for it, a newer query's result replacing it, and ⏎ waits for the last one.
  var search: ((String) -> PickerSearch)? = nil
  /// Called once the picker is closed, with the picked row and the query, or nil when cancelled.
  var onChoose: (PickerRow?, String) -> Void
  /// Called with the highlighted row on command + C, once the picker is closed. Copying is disabled when nil.
  var onCopy: ((PickerRow) -> Void)? = nil
  /// Text shown above the rows, e.g. what a description is asked for.
  package var message: String? = nil
  /// Called with the highlighted row and the modifiers on Enter with command or option, once the picker is closed.
  /// Enter with them is a plain choose when nil.
  var onModifiedChoose: ((PickerRow, NSEvent.ModifierFlags) -> Void)? = nil
  /// Returns the text replacing the typed query, e.g. a calculation's result once `=` is typed, nil to keep it.
  var rewriteQuery: ((String) -> String?)? = nil
  /// Called with the highlighted row on forward delete (fn + delete) at the end of the query; the picker stays open
  /// and reads its rows again.
  var onDelete: ((PickerRow) -> Void)? = nil
  /// Called with the highlighted row on command + shift + S, once the picker is closed.
  var onSave: ((PickerRow) -> Void)? = nil
  /// Returns a preview of a row, e.g. a copied picture, shown in an overlay beside the picker while highlighted.
  package var preview: ((PickerRow) -> PickerPreview?)? = nil
  /// Returns details of a row, e.g. the ways to paste a clip and where it was copied from, each shown in an overlay
  /// under its preview, in order.
  var details: ((PickerRow) -> [PickerPreview])? = nil
  /// Tabs shown above the rows, the `tab` one selected first, switched with the left and right arrow keys, a click, ⌃
  /// and their first letter (see `PickerTabs.jump`), or tab then a fuzzy search of their names.
  package var tabs: [String] = []
  /// The index of the tab of `tabs` selected first.
  package var tab = 0
  /// Called with the index of the tab switched to, before the rows are read again.
  package var onTab: ((Int) -> Void)? = nil
  /// Shortcuts acting on the highlighted row, checked before the picker's own.
  package var keyActions: [PickerKeyAction] = []
  /// Returns the keyboard shortcuts of the highlighted row, nil when none, shown in an overlay under the picker, see
  /// `PickerShortcuts.text`.
  var shortcuts: ((PickerRow?) -> String?)? = nil
  /// Returns a text of the highlighted row shown in the top overlay beside the picker, above the preview, e.g. the
  /// copied text of a clip whose preview shows what is known about it, nil for none.
  var header: ((PickerRow) -> PickerPreview?)? = nil
  /// Called with the highlighted row whenever it changes, e.g. to show it in its app behind the picker, the way ⌘⇥
  /// shows the window it would switch to.
  var onHighlight: ((PickerRow) -> Void)? = nil
  /// Whether the dictation key dictates into the query, and whether it starts listening as the picker opens.
  package var dictation = PickerDictation.available
  /// Whether it opens on top of the picker shown instead of replacing it, e.g. the clipboard's: that one comes back as
  /// it was left once this one (or a picker following it) closes, a pasted clip landing in its query.
  package var stacksOnTop = false

  package init(
    onChooseMany: (([PickerRow]) -> Void)? = nil,
    marked: Set<Int> = [],
    placeholder: String,
    query: String = "",
    rows: @escaping (String) -> [PickerRow] = { _ in [] },
    search: ((String) -> PickerSearch)? = nil,
    onChoose: @escaping (PickerRow?, String) -> Void,
    onCopy: ((PickerRow) -> Void)? = nil,
    message: String? = nil,
    onModifiedChoose: ((PickerRow, NSEvent.ModifierFlags) -> Void)? = nil,
    rewriteQuery: ((String) -> String?)? = nil,
    onDelete: ((PickerRow) -> Void)? = nil,
    onSave: ((PickerRow) -> Void)? = nil,
    preview: ((PickerRow) -> PickerPreview?)? = nil,
    details: ((PickerRow) -> [PickerPreview])? = nil,
    tabs: [String] = [],
    tab: Int = 0,
    onTab: ((Int) -> Void)? = nil,
    keyActions: [PickerKeyAction] = [],
    shortcuts: ((PickerRow?) -> String?)? = nil,
    header: ((PickerRow) -> PickerPreview?)? = nil,
    onHighlight: ((PickerRow) -> Void)? = nil,
    dictation: PickerDictation = PickerDictation.available
  ) {
    self.onChooseMany = onChooseMany
    self.marked = marked
    self.placeholder = placeholder
    self.query = query
    self.rows = rows
    self.search = search
    self.onChoose = onChoose
    self.onCopy = onCopy
    self.message = message
    self.onModifiedChoose = onModifiedChoose
    self.rewriteQuery = rewriteQuery
    self.onDelete = onDelete
    self.onSave = onSave
    self.preview = preview
    self.details = details
    self.tabs = tabs
    self.tab = tab
    self.onTab = onTab
    self.keyActions = keyActions
    self.shortcuts = shortcuts
    self.header = header
    self.onHighlight = onHighlight
    self.dictation = dictation
  }
}

/// Panel that takes the keyboard without activating the helper, so the app it was opened from stays frontmost and
/// gets the paste.
private final class PickerPanel: NSPanel {
  var onCopyKey: (() -> Bool)?
  /// Called on ⌘R; returns whether it inverted the marks of a multiselect.
  var onInvertKey: (() -> Bool)?
  var onSaveKey: (() -> Bool)?
  /// Called with a key, without modifiers and lowercased, and its modifiers; returns whether it handled it.
  var onKeyAction: ((String, NSEvent.ModifierFlags) -> Bool)?
  var onNumberKey: ((Int) -> Bool)?
  /// Called with -1 on ⌘[ and 1 on ⌘]; returns whether it went back or forward to another picker.
  var onNavigate: ((Int) -> Bool)?
  /// Called with the letter of a ⌃ letter key; returns whether it jumped to a tab, the field getting it otherwise.
  var onControlLetter: ((Character) -> Bool)?
  /// Called with -1 on ⌃← and 1 on ⌃→; returns whether it switched tabs, the field getting it otherwise.
  var onControlArrow: ((Int) -> Bool)?

  /// Jumps to a tab on ⌃ letter, and switches tabs on ⌃← and ⌃→, before the field editor, which binds most of them,
  /// e.g. ⌃E and ⌃→ to the end of the line.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .control {
      if let direction = Self.arrowDirections[event.keyCode], let onControlArrow, onControlArrow(direction) {
        return
      }
      if let letter = event.charactersIgnoringModifiers?.lowercased().first, letter.isLetter,
        let onControlLetter, onControlLetter(letter)
      {
        return
      }
    }
    super.sendEvent(event)
  }

  /// The tab moves of the left and right arrow key codes.
  private static let arrowDirections: [UInt16: Int] = [123: -1, 124: 1]

  override var canBecomeKey: Bool { true }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    // Only these, so a keypad digit, which adds the numeric pad flag, still counts.
    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
    if let key = event.charactersIgnoringModifiers?.lowercased(), let onKeyAction, onKeyAction(key, flags) {
      return true
    }
    if flags == .command && event.charactersIgnoringModifiers == "c", let onCopyKey, onCopyKey() {
      return true
    }
    if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "r", let onInvertKey, onInvertKey() {
      return true
    }
    if flags == [.command, .shift] && event.charactersIgnoringModifiers?.lowercased() == "s", let onSaveKey,
      onSaveKey()
    {
      return true
    }
    if flags == .command, let key = event.charactersIgnoringModifiers, let step = ["[": -1, "]": 1][key],
      let onNavigate, onNavigate(step)
    {
      return true
    }
    if flags == .command, let number = event.charactersIgnoringModifiers.flatMap({ Int($0) }), (1...9).contains(number),
      let onNumberKey, onNumberKey(number)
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

  /// The ⌘ editing keys of the query, which the app has no Edit menu to give it.
  private static let editActions: [String: Selector] = [
    "v": #selector(NSText.paste(_:)), "x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)),
    "a": #selector(NSText.selectAll(_:)),
  ]
}

/// A searchable list in a floating panel.
package final class Picker: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate
{
  package static let shared = Picker()

  private let width: CGFloat = 720
  private let previewMaxSize = CGSize(width: 480, height: 480)
  /// Characters of a text preview measured and shown, more than fit `previewMaxSize`, so a huge clip stays fast.
  private let previewMaxCharacters = 4000
  private let previewPadding: CGFloat = 10
  private let previewGap: CGFloat = 8
  private let previewOverlay = PickerOverlay()
  /// Overlay under the picker listing the keyboard shortcuts.
  private let shortcutsOverlay = PickerOverlay()
  /// Overlay on top of the ones beside the picker, see `PickerRequest.header`.
  private let headerOverlay = PickerOverlay()
  /// Overlays of the details, made as needed.
  private var detailsOverlays: [PickerOverlay] = []
  /// Height of the preview's content at least, when the details leave little room.
  private let previewMinHeight: CGFloat = 80
  /// Height of the details overlay's content at most.
  private let detailsMaxHeight: CGFloat = 160
  private let maxVisibleRows = 10
  /// Lines of the query shown at most, wrapped or not, the picker growing to show them.
  private static let maxQueryLines = 12
  private let rowHeight: CGFloat = 44

  private let panel: PickerPanel
  private let field = NSTextField()
  private let messageLabel = NSTextField(wrappingLabelWithString: "")
  private let table = NSTableView()
  private let scroll = NSScrollView()
  private let tabsHeight: CGFloat = 30
  private let tabScroll = NSScrollView()
  private let tabStack = NSStackView()
  private var tabButtons: [NSButton] = []
  private var tabIndex = 0
  private var tabTitles: [String] = []
  /// The query typed before tab started searching the tabs, restored after; nil when not searching them.
  private var queryBeforeTabSearch: String?
  private let tabSearchPlaceholder = "Find a tab: ⏎ or ⇥ picks it, esc goes back"
  private var tabScrollHeight: NSLayoutConstraint!
  /// Height of the query field, set from its text wrapped (see `queryExtraHeight`): an editable field does not
  /// measure its wrapped lines while typed in.
  private var fieldHeight: NSLayoutConstraint!
  /// Height of the query field on one line.
  private var fieldLineHeight: CGFloat = 0
  private var request: PickerRequest?
  /// A picker as it was left: its request, query, highlighted row and tab, to go back or forward to.
  private struct Visit {
    var request: PickerRequest
    var query: String
    var highlighted: Int?
    var tab: Int
    var at = Date()
  }
  /// The pickers under the one shown, opened on top of them (`PickerRequest.stacksOnTop`), the last shown again next.
  private var stacked: [Visit] = []
  /// The pickers chosen from on the way to the one shown, the last the one before it: ⌘[ goes back to it.
  private var backVisits: [Visit] = []
  /// The pickers gone back from, the last the one ⌘] goes forward to again.
  private var forwardVisits: [Visit] = []
  /// The picker a row was just chosen in, the one before the picker its choice shows next, if any.
  private var chosenVisit: Visit?
  /// How long after a choice a picker shown is the next step of it, e.g. once the agents loaded.
  private static let nextStepSeconds: TimeInterval = 15
  /// Whether `show` shows a picker gone back or forward to, which keeps the visits.
  private var navigating = false
  /// The id of the row to highlight once the rows are shown, as a picker gone back to was left.
  private var highlightOnShow: Int?
  private var rows: [PickerRow] = []
  /// The ids of the rows marked in a multiselect, kept once closed, e.g. for a key action to read.
  package private(set) var marked: Set<Int> = []
  private var closing = false
  /// The number of searches started, telling a search's result whether a newer one replaces it.
  private var searches = 0
  /// Whether a search started with `PickerRequest.search` has not shown its rows yet.
  private var searching = false
  /// The modifiers of a ⏎ that came while searching, choosing once the rows are shown; nil without one.
  private var chooseOnceSearched: NSEvent.ModifierFlags?
  private let searchQueue = DispatchQueue(label: "nailgun.picker.search", qos: .userInteractive)

  private override init() {
    panel = PickerPanel(
      contentRect: NSRect(x: 0, y: 0, width: 720, height: 400),
      styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
    super.init()
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isMovableByWindowBackground = true
    panel.level = .modalPanel
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.delegate = self
    for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      panel.standardWindowButton(button)?.isHidden = true
    }
    panel.onCopyKey = { [weak self] in self?.copyHighlighted() ?? false }
    panel.onInvertKey = { [weak self] in self?.invertMarks() ?? false }
    panel.onNavigate = { [weak self] step in self?.navigate(step) ?? false }
    panel.onSaveKey = { [weak self] in self?.saveHighlighted() ?? false }
    panel.onKeyAction = { [weak self] key, modifiers in self?.runKeyAction(key: key, modifiers: modifiers) ?? false }
    panel.onNumberKey = { [weak self] number in self?.chooseRow(number: number) ?? false }
    panel.onControlLetter = { [weak self] letter in self?.jumpToTab(letter: letter) ?? false }
    panel.onControlArrow = { [weak self] direction in self?.moveTab(by: direction) ?? false }

    let background = NSVisualEffectView()
    background.material = .hudWindow
    background.state = .active
    background.blendingMode = .behindWindow
    panel.contentView = background

    field.font = .systemFont(ofSize: 22, weight: .light)
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.delegate = self
    field.cell?.usesSingleLineMode = false
    field.cell?.wraps = true
    field.cell?.lineBreakMode = .byWordWrapping
    field.maximumNumberOfLines = Self.maxQueryLines
    field.preferredMaxLayoutWidth = width - 32
    fieldLineHeight = ceil(field.intrinsicContentSize.height)
    fieldHeight = field.heightAnchor.constraint(equalToConstant: fieldLineHeight)

    messageLabel.font = .systemFont(ofSize: 12)
    messageLabel.textColor = .secondaryLabelColor
    messageLabel.maximumNumberOfLines = 6
    messageLabel.isSelectable = true
    messageLabel.allowsEditingTextAttributes = true

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
    table.addTableColumn(column)
    table.headerView = nil
    table.rowHeight = rowHeight
    table.backgroundColor = .clear
    table.style = .plain
    table.intercellSpacing = .zero
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.doubleAction = #selector(choose as () -> Void)
    table.refusesFirstResponder = true

    scroll.documentView = table
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true

    tabStack.orientation = .horizontal
    tabStack.spacing = 4
    tabStack.translatesAutoresizingMaskIntoConstraints = false
    tabScroll.documentView = tabStack
    tabScroll.drawsBackground = false
    tabScroll.hasHorizontalScroller = false
    tabScroll.hasVerticalScroller = false
    tabScrollHeight = tabScroll.heightAnchor.constraint(equalToConstant: 0)

    for view in [field, messageLabel, tabScroll, scroll] as [NSView] {
      view.translatesAutoresizingMaskIntoConstraints = false
      background.addSubview(view)
    }
    NSLayoutConstraint.activate([
      field.topAnchor.constraint(equalTo: background.topAnchor, constant: 14),
      fieldHeight,
      field.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 16),
      field.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
      messageLabel.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 6),
      messageLabel.leadingAnchor.constraint(equalTo: field.leadingAnchor),
      messageLabel.trailingAnchor.constraint(equalTo: field.trailingAnchor),
      tabScroll.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 6),
      tabScroll.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: -4),
      tabScroll.trailingAnchor.constraint(equalTo: field.trailingAnchor),
      tabScrollHeight,
      tabStack.leadingAnchor.constraint(equalTo: tabScroll.contentView.leadingAnchor),
      tabStack.topAnchor.constraint(equalTo: tabScroll.contentView.topAnchor),
      tabStack.bottomAnchor.constraint(equalTo: tabScroll.contentView.bottomAnchor, constant: -6),
      scroll.topAnchor.constraint(equalTo: tabScroll.bottomAnchor),
      scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 6),
      scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -6),
      scroll.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -6),
    ])
  }

  /// Placeholder of the request shown, nil when the picker is closed.
  package var shownPlaceholder: String? {
    return request?.placeholder
  }

  /// The query typed in the request shown (the one put aside while searching the tabs), nil when the picker is closed.
  package var shownQuery: String? {
    return request == nil ? nil : queryBeforeTabSearch ?? field.stringValue
  }

  /// Called once a picker is shown, with its request, e.g. to start listening, see `PickerDictation.listening`.
  package var onShown: ((PickerRequest) -> Void)?
  /// Called when the picker shown closes or is replaced, before its `onChoose`.
  package var onClosed: (() -> Void)?
  /// Called when the query is typed into, not set by `setDictated`.
  package var onTyped: (() -> Void)?

  /// The id of the request shown when it takes dictation, nil when closed or opted out.
  package var dictationTarget: UUID? {
    guard let request, request.dictation != .off, queryBeforeTabSearch == nil else {
      return nil
    }
    return request.id
  }

  /// Sets the query of the request `id` to `query`, dictated, its rows read again; nothing once it is closed.
  package func setDictated(_ query: String, id: UUID) {
    guard request?.id == id, field.stringValue != query else {
      return
    }
    field.stringValue = query
    field.currentEditor()?.selectedRange = NSRange(location: (query as NSString).length, length: 0)
    fitQuery()
    update()
  }

  /// Shows `status` (e.g. that it is listening) above the message of the request `id`, nil hiding it.
  package func setDictationStatus(_ status: String?, id: UUID) {
    guard let request, request.id == id else {
      return
    }
    let message = [status, request.message].compactMap { $0 }.joined(separator: "\n")
    messageLabel.attributedStringValue = Self.linked(message, font: messageLabel.font)
    messageLabel.isHidden = message.isEmpty
    position()
  }

  /// Closes the picker as if cancelled.
  package func cancel() {
    close(with: nil)
  }

  /// Shows `request` on top of the picker shown, see `PickerRequest.stacksOnTop`.
  package func show(onTop request: PickerRequest) {
    var request = request
    request.stacksOnTop = true
    show(request)
  }

  /// Shows `request`, replacing the request shown, which is cancelled.
  package func show(_ request: PickerRequest) {
    if request.stacksOnTop, let current = self.request, !current.stacksOnTop, !closing {
      stacked.append(Visit(request: current, query: field.stringValue, highlighted: highlighted?.id, tab: tabIndex))
      self.request = nil
      onClosed?()
      hidePreview()
    }
    if !navigating {
      if self.request == nil, let chosen = chosenVisit, Date().timeIntervalSince(chosen.at) < Self.nextStepSeconds {
        backVisits.append(chosen)
      } else {
        backVisits = []
      }
      forwardVisits = []
    }
    chosenVisit = nil
    if let previous = self.request {
      self.request = nil
      onClosed?()
      previous.onChoose(nil, field.stringValue)
    }
    self.request = request
    lastHighlighted = nil
    marked = request.marked
    closing = false
    field.stringValue = request.query
    field.placeholderString = request.placeholder
    showMessage(request.message)
    queryBeforeTabSearch = nil
    chooseOnceSearched = nil
    rows = []
    table.reloadData()
    showTabs(request.tabs, selected: request.tab)
    position()
    panel.makeKeyAndOrderFront(nil)
    PromptMarker.set("picker", busy: true)
    panel.makeFirstResponder(field)
    field.currentEditor()?.selectedRange = NSRange(location: (request.query as NSString).length, length: 0)
    update()
    onShown?(request)
  }

  /// Shows `message` above the rows of the picker of the request `id`, nil hiding it, and reads its rows again,
  /// keeping the highlighted one, e.g. once data loaded in the background. Does nothing once that picker is closed or
  /// replaced.
  package func refresh(id: UUID, message: String?) {
    guard request?.id == id, !closing else {
      return
    }
    request?.message = message
    showMessage(message)
    position()
    update(keeping: table.selectedRow)
  }

  /// Shows `message` above the rows, with the keys going back to the picker before or forward again when there is
  /// one.
  private func showMessage(_ message: String?) {
    let keys = [backVisits.isEmpty ? nil : "⌘[ back", forwardVisits.isEmpty ? nil : "⌘] forward"].compactMap { $0 }
    let text = [message, keys.isEmpty ? nil : keys.joined(separator: " · ")].compactMap { $0 }.joined(separator: "\n")
    messageLabel.attributedStringValue = Self.linked(text, font: messageLabel.font)
    messageLabel.isHidden = text.isEmpty
  }

  /// Goes back (`step` -1) to the picker chosen from on the way to the one shown, or forward (1) to the one gone back
  /// from, as each was left, the one shown kept to come back to; returns whether there was one.
  private func navigate(_ step: Int) -> Bool {
    guard let request, !closing, let target = step < 0 ? backVisits.popLast() : forwardVisits.popLast() else {
      return false
    }
    let current = Visit(request: request, query: field.stringValue, highlighted: highlighted?.id, tab: tabIndex)
    if step < 0 {
      forwardVisits.append(current)
    } else {
      backVisits.append(current)
    }
    var shown = target.request
    shown.query = target.query
    shown.tab = target.tab
    self.request = nil
    hidePreview()
    navigating = true
    defer { navigating = false }
    highlightOnShow = target.highlighted
    show(shown)
    return true
  }

  private func position() {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    guard let frame = screen?.visibleFrame else {
      return
    }
    let height = fitHeight()
    panel.setFrame(
      NSRect(x: frame.midX - width / 2, y: frame.minY + frame.height * 0.72 - height, width: width, height: height),
      display: true)
  }

  /// Sizes the query field to show its whole text, then returns the picker's height that shows it, the message, the
  /// tabs and `maxVisibleRows` rows.
  private func fitHeight() -> CGFloat {
    let extra = queryExtraHeight()
    fieldHeight.constant = fieldLineHeight + extra
    let messageHeight: CGFloat = request?.message == nil ? 0 : min(110, messageLabel.intrinsicContentSize.height + 6)
    return 62 + extra + messageHeight + tabScrollHeight.constant + CGFloat(maxVisibleRows) * rowHeight
  }

  /// Returns the height the query takes beyond its first line, wrapped to the field's width, up to `maxQueryLines`.
  private func queryExtraHeight() -> CGFloat {
    guard let font = field.font else {
      return 0
    }
    let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
    // The field's cell insets its text by a few points on each side.
    let bounds = (field.stringValue as NSString).boundingRect(
      with: NSSize(width: field.preferredMaxLayoutWidth - 6, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
    let lines = min(Self.maxQueryLines, max(1, Int((bounds.height / lineHeight).rounded(.up))))
    return CGFloat(lines - 1) * lineHeight
  }

  /// Grows or shrinks the picker to show the whole query, its top kept where it is.
  private func fitQuery() {
    let height = fitHeight()
    guard abs(panel.frame.height - height) > 0.5 else {
      return
    }
    var frame = panel.frame
    frame.origin.y = frame.maxY - height
    frame.size.height = height
    panel.setFrame(frame, display: true)
  }

  private func showTabs(_ tabs: [String], selected: Int) {
    tabTitles = tabs
    for button in tabButtons {
      button.removeFromSuperview()
    }
    tabButtons = tabs.enumerated().map { index, title in
      let button = NSButton(title: title, target: self, action: #selector(clickTab(_:)))
      button.bezelStyle = .recessed
      button.setButtonType(.pushOnPushOff)
      button.showsBorderOnlyWhileMouseInside = true
      button.refusesFirstResponder = true
      button.tag = index
      tabStack.addArrangedSubview(button)
      return button
    }
    tabScroll.isHidden = tabs.isEmpty
    tabScrollHeight.constant = tabs.isEmpty ? 0 : tabsHeight
    selectTab(tabs.indices.contains(selected) ? selected : 0)
  }

  private func selectTab(_ index: Int) {
    tabIndex = index
    for button in tabButtons {
      button.state = button.tag == index ? .on : .off
      button.showsBorderOnlyWhileMouseInside = button.tag != index
    }
    guard index < tabButtons.count else {
      return
    }
    tabStack.layoutSubtreeIfNeeded()
    tabButtons[index].scrollToVisible(tabButtons[index].bounds)
  }

  /// Switches to the next tab starting with `letter`, see `PickerTabs.jump`, returning whether there is one.
  private func jumpToTab(letter: Character) -> Bool {
    guard queryBeforeTabSearch == nil, let index = PickerTabs.jump(tabTitles, letter: letter, from: tabIndex) else {
      return false
    }
    switchTab(to: index)
    return true
  }

  /// Switches to the tab `offset` away, cycling; returns false without tabs or while searching them.
  private func moveTab(by offset: Int) -> Bool {
    guard !tabButtons.isEmpty, queryBeforeTabSearch == nil else {
      return false
    }
    switchTab(to: PickerTabs.index(tabIndex, movedBy: offset, count: tabButtons.count))
    return true
  }

  private func switchTab(to index: Int) {
    selectTab(index)
    request?.onTab?(index)
    update()
  }

  /// Lists the tabs as the rows, searched by the query, until one is picked or escape goes back.
  private func searchTabs() {
    queryBeforeTabSearch = field.stringValue
    field.stringValue = ""
    field.placeholderString = tabSearchPlaceholder
    update()
  }

  /// Goes back to the rows, switching to the tab at `index` unless nil, with the query typed before.
  private func endTabSearch(choosing index: Int?) {
    field.stringValue = queryBeforeTabSearch ?? ""
    field.placeholderString = request?.placeholder
    queryBeforeTabSearch = nil
    if let index {
      switchTab(to: index)
    } else {
      update()
    }
  }

  @objc private func clickTab(_ sender: NSButton) {
    switchTab(to: sender.tag)
    panel.makeFirstResponder(field)
  }

  /// Reads the rows of the query again, highlighting the row at `index` when set, else the first one.
  private func update(keeping index: Int? = nil) {
    searches += 1
    searching = false
    if queryBeforeTabSearch != nil {
      show(
        rows: PickerTabs.matching(tabTitles, query: field.stringValue).map { PickerRow(text: tabTitles[$0], id: $0) })
    } else if let request, let search = request.search {
      searching = true
      let started = searches
      let work = search(field.stringValue)
      searchQueue.async {
        let found = work.rows()
        DispatchQueue.main.async { [weak self] in
          guard let self, self.searches == started, self.request?.id == request.id, !self.closing else {
            return
          }
          self.searching = false
          self.show(rows: work.finish(found), keeping: index)
          if let modifiers = self.chooseOnceSearched {
            self.chooseOnceSearched = nil
            self.choose(modifiers: modifiers)
          }
        }
      }
    } else {
      show(rows: request?.rows(field.stringValue) ?? [], keeping: index)
    }
  }

  private func show(rows: [PickerRow], keeping index: Int? = nil) {
    self.rows = rows
    table.reloadData()
    if !rows.isEmpty {
      let first = rows.firstIndex { !$0.isContext } ?? 0
      let restored = highlightOnShow.flatMap { id in rows.firstIndex { $0.id == id } }
      highlightOnShow = nil
      let highlighted = restored ?? index.map { $0 > 0 ? min($0, rows.count - 1) : first } ?? first
      table.selectRowIndexes(IndexSet(integer: highlighted), byExtendingSelection: false)
      table.scrollRowToVisible(highlighted)
    }
    updatePreview()
  }

  /// Shows the overlays of the highlighted row beside the picker, stacked: its header, its preview, then its details,
  /// the preview made shorter so they fit the screen, an overlay repeating the text of one above it left out.
  private func updatePreview() {
    let searching = queryBeforeTabSearch != nil
    var header = searching ? nil : request?.header.flatMap { header in highlighted.flatMap(header) }
    var preview = searching ? nil : request?.preview.flatMap { preview in highlighted.flatMap(preview) }
    var details = searching ? [] : request?.details.flatMap { details in highlighted.map(details) } ?? []
    let shown = PreviewPlacement.shown([header?.text, preview?.text] + details.map(\.text))
    if !shown[1] {
      preview = nil
    }
    details = zip(details, shown.dropFirst(2)).filter(\.1).map(\.0)
    if !shown[0] {
      header = nil
    }
    let screen = (panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero
    let maxWidth = PreviewPlacement.maxContentWidth(
      picker: panel.frame, screen: screen, maxWidth: previewMaxSize.width, padding: previewPadding, gap: previewGap)
    while detailsOverlays.count < details.count {
      detailsOverlays.append(PickerOverlay())
    }
    let headerSize = header.flatMap {
      headerOverlay.content($0, maxWidth: maxWidth, maxHeight: detailsMaxHeight, limit: previewMaxCharacters)
    }
    let sizes = zip(details, detailsOverlays).compactMap { detail, overlay in
      overlay.content(detail, maxWidth: maxWidth, maxHeight: detailsMaxHeight, limit: previewMaxCharacters)
    }
    let detailsHeight = (sizes + (headerSize.map { [$0] } ?? [])).reduce(0) {
      $0 + $1.height + 2 * previewPadding + previewGap
    }
    let previewMaxHeight = max(
      previewMinHeight, min(previewMaxSize.height, screen.height - detailsHeight - 2 * previewPadding))
    var previewFrame = preview.flatMap { preview in
      previewOverlay.content(preview, maxWidth: maxWidth, maxHeight: previewMaxHeight, limit: previewMaxCharacters)
        .flatMap { size in
          PreviewPlacement.frame(
            picker: panel.frame, imageSize: size, screen: screen,
            maxImageSize: CGSize(width: previewMaxSize.width, height: previewMaxHeight), padding: previewPadding,
            gap: previewGap)
        }
    }
    var headerFrame: CGRect?
    var detailsFrames: [CGRect] = []
    if previewFrame != nil || headerSize != nil || !sizes.isEmpty {
      let stacked = PreviewPlacement.stacked(
        header: headerSize, preview: previewFrame, details: sizes, picker: panel.frame, screen: screen,
        padding: previewPadding, gap: previewGap)
      headerFrame = stacked.header
      previewFrame = stacked.preview
      detailsFrames = stacked.details
    }
    headerOverlay.show(frame: headerFrame, padding: previewPadding, parent: panel)
    previewOverlay.show(frame: previewFrame, padding: previewPadding, parent: panel)
    for (index, overlay) in detailsOverlays.enumerated() {
      overlay.show(
        frame: index < detailsFrames.count ? detailsFrames[index] : nil, padding: previewPadding, parent: panel)
    }
    updateShortcuts(screen: screen)
  }

  /// Shows the keyboard shortcuts of the highlighted row in the overlay under the picker, as wide as it, above it
  /// when there is no room under it; hides it without any or while searching the tabs.
  private func updateShortcuts(screen: CGRect) {
    let text = queryBeforeTabSearch != nil ? nil : request?.shortcuts?(highlighted)
    guard let text,
      let size = shortcutsOverlay.content(
        .text(text), maxWidth: panel.frame.width - 2 * previewPadding, maxHeight: detailsMaxHeight,
        limit: previewMaxCharacters, monospaced: false)
    else {
      shortcutsOverlay.show(frame: nil, padding: previewPadding, parent: panel)
      return
    }
    let height = size.height + 2 * previewPadding
    var y = panel.frame.minY - previewGap - height
    if y < screen.minY {
      y = panel.frame.maxY + previewGap
    }
    let frame = CGRect(x: panel.frame.minX, y: y, width: panel.frame.width, height: height)
    shortcutsOverlay.show(frame: frame, padding: previewPadding, parent: panel)
  }

  private func hidePreview() {
    previewOverlay.show(frame: nil, padding: previewPadding, parent: panel)
    shortcutsOverlay.show(frame: nil, padding: previewPadding, parent: panel)
    headerOverlay.show(frame: nil, padding: previewPadding, parent: panel)
    for overlay in detailsOverlays {
      overlay.show(frame: nil, padding: previewPadding, parent: panel)
    }
  }

  package func tableViewSelectionDidChange(_ notification: Notification) {
    updatePreview()
    if let row = highlighted, row.id != lastHighlighted {
      lastHighlighted = row.id
      request?.onHighlight?(row)
    }
  }

  private func close(
    with row: PickerRow?, copy: Bool = false, save: Bool = false, modifiers: NSEvent.ModifierFlags = [],
    action: ((PickerRow) -> Void)? = nil
  ) {
    guard let request, !closing else {
      return
    }
    closing = true
    let query = field.stringValue
    if let row, action == nil, !copy, !save {
      chosenVisit = Visit(request: request, query: query, highlighted: row.id, tab: tabIndex)
    } else {
      chosenVisit = nil
      backVisits = []
      forwardVisits = []
    }
    self.request = nil
    onClosed?()
    hidePreview()
    panel.orderOut(nil)
    PromptMarker.set("picker", busy: false)
    DispatchQueue.main.async { [weak self] in
      defer { self?.showStacked() }
      if let action, let row {
        action(row)
        return
      }
      if copy, let row, let onCopy = request.onCopy {
        onCopy(row)
        return
      }
      if save, let row, let onSave = request.onSave {
        onSave(row)
        return
      }
      if !modifiers.isEmpty, let row, let onModifiedChoose = request.onModifiedChoose {
        onModifiedChoose(row, modifiers)
        return
      }
      request.onChoose(row, query)
    }
  }

  /// Shows the picker under the one closed again as it was left, unless another picker was shown meanwhile.
  private func showStacked() {
    guard request == nil, let under = stacked.popLast() else {
      return
    }
    var shown = under.request
    shown.query = under.query
    shown.tab = under.tab
    navigating = true
    defer { navigating = false }
    highlightOnShow = under.highlighted
    show(shown)
  }

  /// Returns `text` in the message's color, its URLs made links that open on a click, e.g. a ticket to look at before
  /// answering.
  private static func linked(_ text: String, font: NSFont?) -> NSAttributedString {
    let attributed = NSMutableAttributedString(
      string: text, attributes: [.font: font ?? .systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])
    for url in ContextLinks.urls(in: text) {
      guard let link = URL(string: url) else {
        continue
      }
      var start = text.startIndex
      while let range = text.range(of: url, range: start..<text.endIndex) {
        attributed.addAttribute(.link, value: link, range: NSRange(range, in: text))
        start = range.upperBound
      }
    }
    return attributed
  }

  /// The id of the row `onHighlight` was last called with.
  private var lastHighlighted: Int?

  private var highlighted: PickerRow? {
    let index = table.selectedRow
    return index >= 0 && index < rows.count ? rows[index] : nil
  }

  @objc private func choose() {
    choose(modifiers: NSApp.currentEvent?.modifierFlags.intersection([.command, .option]) ?? [])
  }

  private func choose(modifiers: NSEvent.ModifierFlags) {
    if searching {
      chooseOnceSearched = modifiers
      return
    }
    if queryBeforeTabSearch != nil {
      endTabSearch(choosing: highlighted?.id)
      return
    }
    if let request, let onChooseMany = request.onChooseMany {
      let all = request.rows("")
      let ids = PickerMarks.picked(all: all.map(\.id), marked: marked, highlighted: highlighted?.id)
      let picked = ids.compactMap { id in all.first { $0.id == id } }
      guard let first = picked.first else {
        return
      }
      close(with: first) { _ in onChooseMany(picked) }
      return
    }
    close(with: highlighted, modifiers: modifiers)
  }

  /// Marks the highlighted row of a multiselect, or unmarks it when marked, then highlights the row `offset` away.
  private func toggleMark(moving offset: Int) -> Bool {
    guard request?.onChooseMany != nil, queryBeforeTabSearch == nil, let row = highlighted else {
      return false
    }
    if marked.contains(row.id) {
      marked.remove(row.id)
    } else {
      marked.insert(row.id)
    }
    table.reloadData(forRowIndexes: IndexSet(integer: table.selectedRow), columnIndexes: IndexSet(integer: 0))
    move(by: offset)
    return true
  }

  /// Marks every shown row of a multiselect, or unmarks them when all are marked.
  private func toggleAllMarks() -> Bool {
    guard request?.onChooseMany != nil, queryBeforeTabSearch == nil else {
      return false
    }
    marked = Set(PickerModel.toggledAll(shown: rows.map(\.id), marked: Array(marked)))
    table.reloadData(forRowIndexes: IndexSet(integersIn: 0..<rows.count), columnIndexes: IndexSet(integer: 0))
    return true
  }

  /// Marks every shown row of a multiselect that is not, and unmarks those that are.
  private func invertMarks() -> Bool {
    guard request?.onChooseMany != nil, queryBeforeTabSearch == nil else {
      return false
    }
    marked = Set(PickerModel.inverted(shown: rows.map(\.id), marked: Array(marked)))
    table.reloadData(forRowIndexes: IndexSet(integersIn: 0..<rows.count), columnIndexes: IndexSet(integer: 0))
    return true
  }

  private func copyHighlighted() -> Bool {
    if queryBeforeTabSearch != nil {
      return false
    }
    if let editor = field.currentEditor(), editor.selectedRange.length > 0 {
      return false
    }
    guard request?.onCopy != nil, let row = highlighted else {
      return false
    }
    close(with: row, copy: true)
    return true
  }

  /// Picks the `number`th row, 1 being the first, as shown next to the first rows.
  private func chooseRow(number: Int) -> Bool {
    guard number <= rows.count else {
      return false
    }
    if queryBeforeTabSearch != nil {
      endTabSearch(choosing: rows[number - 1].id)
      return true
    }
    close(with: rows[number - 1])
    return true
  }

  /// Runs the key action of the request matching `key` and `modifiers` on the highlighted row, when it applies; with
  /// no row shown, one marked `withoutRow` runs on a row of id -1.
  private func runKeyAction(key: String, modifiers: NSEvent.ModifierFlags) -> Bool {
    let empty = PickerRow(text: "", id: -1)
    guard queryBeforeTabSearch == nil,
      let action = request?.keyActions.first(where: {
        $0.key == key && $0.modifiers == modifiers
          && (highlighted.map($0.applies) ?? ($0.withoutRow && $0.applies(empty)))
      })
    else {
      return false
    }
    let row = highlighted ?? empty
    if action.keepsOpen {
      action.run(row)
    } else {
      close(with: row, action: action.run)
    }
    return true
  }

  private func saveHighlighted() -> Bool {
    guard request?.onSave != nil, queryBeforeTabSearch == nil, let row = highlighted else {
      return false
    }
    close(with: row, save: true)
    return true
  }

  /// Deletes the highlighted row when the cursor is at the end of the query, where forward delete has nothing to
  /// delete, and keeps the same position in the rows read again.
  private func deleteHighlighted() -> Bool {
    guard let onDelete = request?.onDelete, queryBeforeTabSearch == nil, let row = highlighted,
      let editor = field.currentEditor(),
      editor.selectedRange.length == 0, editor.selectedRange.location == (field.stringValue as NSString).length
    else {
      return false
    }
    let index = table.selectedRow
    onDelete(row)
    update()
    if !rows.isEmpty {
      let kept = min(index, rows.count - 1)
      table.selectRowIndexes(IndexSet(integer: kept), byExtendingSelection: false)
      table.scrollRowToVisible(kept)
    }
    return true
  }

  private func move(by offset: Int) {
    if rows.isEmpty {
      return
    }
    let index = min(max(0, table.selectedRow + offset), rows.count - 1)
    table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    table.scrollRowToVisible(index)
  }

  package func controlTextDidChange(_ notification: Notification) {
    onTyped?()
    if let rewritten = request?.rewriteQuery?(field.stringValue) {
      field.stringValue = rewritten
      field.currentEditor()?.selectedRange = NSRange(location: (rewritten as NSString).length, length: 0)
    }
    fitQuery()
    update()
  }

  package func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.moveUp(_:)): move(by: -1)
    case #selector(NSResponder.moveDown(_:)): move(by: 1)
    case #selector(NSResponder.insertTab(_:)) where request?.onChooseMany != nil: return toggleMark(moving: 1)
    case #selector(NSResponder.insertBacktab(_:)) where request?.onChooseMany != nil: return toggleAllMarks()
    case #selector(NSResponder.insertTab(_:)) where !tabButtons.isEmpty:
      if queryBeforeTabSearch == nil {
        searchTabs()
      } else {
        endTabSearch(choosing: highlighted?.id)
      }
    case #selector(NSResponder.cancelOperation(_:)) where queryBeforeTabSearch != nil: endTabSearch(choosing: nil)
    case #selector(NSResponder.moveLeft(_:)): return moveTab(by: -1)
    case #selector(NSResponder.moveRight(_:)): return moveTab(by: 1)
    case #selector(NSResponder.pageUp(_:)), #selector(NSResponder.scrollPageUp(_:)): move(by: -maxVisibleRows)
    case #selector(NSResponder.pageDown(_:)), #selector(NSResponder.scrollPageDown(_:)): move(by: maxVisibleRows)
    case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
      textView.insertNewlineIgnoringFieldEditor(nil)
      fitQuery()
      return true
    case #selector(NSResponder.insertNewline(_:)):
      if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
        textView.insertNewlineIgnoringFieldEditor(nil)
        fitQuery()
        return true
      }
      choose()
    case #selector(NSResponder.cancelOperation(_:)): close(with: nil)
    case #selector(NSResponder.deleteForward(_:)): return deleteHighlighted()
    default: return false
    }
    return true
  }

  package func windowDidResignKey(_ notification: Notification) {
    close(with: nil)
  }

  package func numberOfRows(in tableView: NSTableView) -> Int {
    return rows.count
  }

  package func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let identifier = NSUserInterfaceItemIdentifier("cell")
    let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? PickerCell) ?? PickerCell()
    cell.identifier = identifier
    let multiple = request?.onChooseMany != nil
    cell.show(
      rows[row], shortcut: row < 9 ? "⌘\(row + 1)" : nil,
      mark: multiple ? (marked.contains(rows[row].id) ? "✓ " : "   ") : "")
    return cell
  }
}

/// A row with its text and, below, its sub text.
private final class PickerCell: NSTableCellView {
  private static let iconSize: CGFloat = 28

  private let icon = NSImageView()
  private let treeLines = PickerTreeLines()
  private var treeWidth: NSLayoutConstraint!
  private var textAfterTree: NSLayoutConstraint!
  private let title = NSTextField(labelWithString: "")
  private let subtitle = NSTextField(labelWithString: "")
  private let shortcut = NSTextField(labelWithString: "")
  private var textAfterIcon: NSLayoutConstraint!
  private var textAtEdge: NSLayoutConstraint!

  package init() {
    super.init(frame: .zero)
    title.font = .systemFont(ofSize: 14)
    subtitle.font = .systemFont(ofSize: 11)
    subtitle.textColor = .secondaryLabelColor
    shortcut.font = .systemFont(ofSize: 12)
    shortcut.textColor = .tertiaryLabelColor
    shortcut.alignment = .right
    shortcut.setContentHuggingPriority(.required, for: .horizontal)
    shortcut.setContentCompressionResistancePriority(.required, for: .horizontal)
    icon.imageScaling = .scaleProportionallyUpOrDown
    for view in [icon, treeLines, title, subtitle, shortcut] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    for label in [title, subtitle] {
      label.lineBreakMode = .byTruncatingTail
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    textAfterIcon = title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8)
    textAtEdge = title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10)
    treeWidth = treeLines.widthAnchor.constraint(equalToConstant: 0)
    textAfterTree = title.leadingAnchor.constraint(equalTo: treeLines.trailingAnchor, constant: 4)
    NSLayoutConstraint.activate([
      treeLines.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      treeLines.topAnchor.constraint(equalTo: topAnchor),
      treeLines.bottomAnchor.constraint(equalTo: bottomAnchor),
      treeWidth,
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
      icon.heightAnchor.constraint(equalToConstant: Self.iconSize),
      textAtEdge,
      title.topAnchor.constraint(equalTo: topAnchor, constant: 5),
      title.trailingAnchor.constraint(equalTo: shortcut.leadingAnchor, constant: -8),
      subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
      subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
      subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),
      shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      shortcut.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  package required init?(coder: NSCoder) {
    fatalError("not used")
  }

  /// Shows `row`, its texts on a single line, after its icon when it has one, and its `shortcut`, e.g. `⌘1`; `mark`
  /// starts the text, e.g. `✓ ` for a marked row of a multiselect.
  package func show(_ row: PickerRow, shortcut: String?, mark: String = "") {
    title.stringValue = mark + Picker.singleLine(row.text, limit: 300)
    subtitle.stringValue = Picker.singleLine(row.subText ?? "", limit: 300)
    self.shortcut.stringValue = shortcut ?? ""
    icon.image = row.icon
    icon.isHidden = row.icon == nil
    treeLines.guide = row.tree
    treeLines.isHidden = row.tree == nil
    treeWidth.constant = CGFloat(row.tree?.depth ?? 0) * PickerTreeLines.levelWidth
    textAtEdge.isActive = false
    textAfterIcon.isActive = false
    textAfterTree.isActive = false
    if row.tree != nil {
      textAfterTree.isActive = true
    } else if row.icon != nil {
      textAfterIcon.isActive = true
    } else {
      textAtEdge.isActive = true
    }
  }
}

/// The lines of a row in a tree, joining the rows above and below like `tree`: through each level whose ancestor has
/// more rows below, then an elbow to the row's title, going on down when more siblings follow.
private final class PickerTreeLines: NSView {
  static let levelWidth: CGFloat = 16
  /// Height, from the top, of the middle of the title, where the elbow turns.
  private static let elbowY: CGFloat = 14

  var guide: TreeGuide? {
    didSet { needsDisplay = true }
  }

  override var isFlipped: Bool {
    return true
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let guide else {
      return
    }
    let path = NSBezierPath()
    path.lineWidth = 1
    let x = { (level: Int) in CGFloat(level) * Self.levelWidth + 2.5 }
    for (level, continuing) in guide.continuing.enumerated() where continuing {
      path.move(to: NSPoint(x: x(level), y: 0))
      path.line(to: NSPoint(x: x(level), y: bounds.height))
    }
    let own = x(guide.depth - 1)
    path.move(to: NSPoint(x: own, y: 0))
    path.line(to: NSPoint(x: own, y: guide.last ? Self.elbowY : bounds.height))
    path.move(to: NSPoint(x: own, y: Self.elbowY))
    path.line(to: NSPoint(x: bounds.width, y: Self.elbowY))
    NSColor.tertiaryLabelColor.setStroke()
    path.stroke()
  }
}

extension Picker {
  /// Returns `text` with its whitespace runs collapsed, cut after `limit` characters.
  package static func singleLine(_ text: String, limit: Int) -> String {
    return DaemonStatus.menuTitle(text, limit: limit)
  }
}

/// A borderless overlay beside the picker showing an image or a text, e.g. the preview of the highlighted row, a
/// child of the picker's panel so it moves with it.
private final class PickerOverlay {
  private let panel = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
  private let imageView = NSImageView()
  private let textField = NSTextField(wrappingLabelWithString: "")

  package init() {
    panel.level = .modalPanel
    panel.hasShadow = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.appearance = NSAppearance(named: .darkAqua)
    let background = NSVisualEffectView()
    background.material = .hudWindow
    background.state = .active
    background.blendingMode = .behindWindow
    background.wantsLayer = true
    background.layer?.cornerRadius = 12
    background.layer?.masksToBounds = true
    panel.contentView = background
    imageView.imageScaling = .scaleProportionallyUpOrDown
    textField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    textField.textColor = .labelColor
    textField.lineBreakMode = .byCharWrapping
    textField.cell?.truncatesLastVisibleLine = true
    // Sized by frame: with constraints, the views' intrinsic size, e.g. a large image's, would resize the panel.
    for view in [imageView, textField] as [NSView] {
      view.autoresizingMask = [.width, .height]
      background.addSubview(view)
    }
  }

  /// Shows `preview` in its view and returns the size of its content, before scaling: an image's, or a text's, the
  /// first `limit` characters under its title, wrapped to `maxWidth` and cut to `maxHeight`, in a monospaced font
  /// unless `monospaced` is false.
  func content(
    _ preview: PickerPreview, maxWidth: CGFloat, maxHeight: CGFloat, limit: Int, monospaced: Bool = true
  ) -> CGSize? {
    switch preview {
    case .image(let image):
      imageView.image = image
      imageView.isHidden = false
      textField.isHidden = true
      return image.size
    case .text(let text, let title):
      let content = NSMutableAttributedString()
      if let title {
        content.append(
          NSAttributedString(
            string: title + "\n\n",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
      }
      content.append(
        NSAttributedString(
          string: String(text.prefix(limit)),
          attributes: [
            .font: monospaced
              ? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular) : NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.labelColor,
          ]))
      textField.attributedStringValue = content
      textField.lineBreakMode = monospaced ? .byCharWrapping : .byWordWrapping
      imageView.isHidden = true
      textField.isHidden = false
      guard let cell = textField.cell, maxWidth >= 1 else {
        return nil
      }
      let fitting = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: maxWidth, height: .greatestFiniteMagnitude))
      return CGSize(width: min(maxWidth, ceil(fitting.width)), height: min(maxHeight, ceil(fitting.height)))
    }
  }

  /// Shows the overlay at `frame`, its content `padding` inside, above `parent`; hides it when nil.
  package func show(frame: CGRect?, padding: CGFloat, parent: NSPanel) {
    guard let frame else {
      imageView.image = nil
      textField.stringValue = ""
      parent.removeChildWindow(panel)
      panel.orderOut(nil)
      return
    }
    panel.setFrame(frame, display: false)
    let content = NSRect(origin: .zero, size: frame.size).insetBy(dx: padding, dy: padding)
    imageView.frame = content
    textField.frame = content
    panel.display()
    if panel.parent == nil {
      parent.addChildWindow(panel, ordered: .above)
    }
  }
}
