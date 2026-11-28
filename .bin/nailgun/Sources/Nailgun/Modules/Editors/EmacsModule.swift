import AppKit
import NailgunCore

/// Emacs actions through `~/.bin/editor`, the org-protocol capture of what the focused window shows, and the Emacs
/// buffer context.
final class EmacsModule: Module {
  static let name = "emacs"

  static let appName = "Emacs"
  static let bundleID = "org.gnu.Emacs"

  private let context: ModuleContext

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    let actions: [(String, String)] = [
      ("emacs.helmBuffers", "(helm-mini)"),
      ("emacs.inbox", "(jm/open-inbox)"),
      ("emacs.references", "(jm/open-references)"),
      ("emacs.orgRifle", "(helm-org-rifle)"),
      ("emacs.workInbox", "(jm/open-inbox)"),
      ("emacs.agenda", "(org-agenda-list)"),
    ]
    for (name, sexp) in actions {
      context.automation.register(name) { [weak self] _ in self?.eval(sexp) }
    }
    context.automation.register("emacs.capture") { [weak self] arguments in
      self?.capture(template: arguments.first?.string)
    }
    context.contexts.register(bundleID: Self.bundleID) { [weak self] _, _ in
      guard let buffer = self?.buffer() else {
        return nil
      }
      return AppContext(
        title: buffer.buffer, url: buffer.url, path: buffer.file, line: buffer.start.map { Int($0) },
        endLine: buffer.end.map { Int($0) }, details: buffer.details, selection: buffer.region ?? "")
    }
  }

  private func eval(_ sexp: String) {
    run(["--eval", sexp])
  }

  private func run(_ arguments: [String]) {
    ProcessRunner.start(Paths.expand("~/.bin/editor"), ["--quiet", "--suppress-output"] + arguments) {
      [context] result in
      if !result.succeeded {
        context.log("editor failed: \(result.stdout) \(result.stderr)", level: "warning", logger: Self.name)
      }
    }
    AppSwitcher.launchOrFocus(Self.appName)
  }

  /// Captures the focused window, its link and selected text, with org-protocol, or the current buffer with
  /// `org-capture` when Emacs is focused.
  func capture(template: String?) {
    guard let window = Window.focused() else {
      return
    }
    if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleID {
      eval("(with-current-buffer (window-buffer (selected-window)) (org-capture))")
      return
    }
    let app = NSRunningApplication(processIdentifier: window.pid)
    let appContext = context.contexts.context(of: window)
    let title = appContext?.title ?? (window.title + " - " + (app?.localizedName ?? ""))
    let url = appContext?.url ?? app?.bundleURL?.path ?? ""
    let finish = { [weak self] (body: String) in
      let protocolURL = EmacsCapture.protocolURL(title: title, url: url, body: body, template: template)
      self?.context.log("URL: \(protocolURL)", level: "debug", logger: Self.name)
      self?.run([protocolURL])
    }
    if let selection = appContext?.selection {
      finish(selection)
    } else {
      Selection.text(completion: finish)
    }
  }

  /// Returns the current buffer, its file and selected lines, org heading, and active region, nil when Emacs does not
  /// answer.
  func buffer() -> EmacsBuffer? {
    let sexp = EmacsBuffer.sexp.split(separator: "\n").joined(separator: " ")
    let result = ProcessRunner.run("emacsclient", ["--eval", sexp], timeout: 1)
    guard result.succeeded, let buffer = EmacsBuffer.parse(output: result.stdout) else {
      context.log("Could not get the Emacs buffer context: \(result.stdout)", level: "warning", logger: Self.name)
      return nil
    }
    return buffer
  }
}
