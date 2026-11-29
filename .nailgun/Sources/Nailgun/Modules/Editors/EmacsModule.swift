import AppKit
import NailgunCore

/// Emacs actions through the Emacs server socket, like `emacsclient`, the org-protocol capture of what the focused window shows, and the Emacs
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

  private static var socketPath: String {
    return EmacsServer.socketPath(temporaryDirectory: NSTemporaryDirectory(), uid: getuid())
  }

  /// Sends `request`, see `EmacsServer`, to the Emacs server and returns its answer. Blocks: not on the main thread.
  private static func send(_ request: String, timeout: Int) throws -> EmacsServer.Answer {
    let response = try UnixSocket.exchange(path: socketPath, payload: Data(request.utf8), timeout: timeout)
    return EmacsServer.answer(String(decoding: response, as: UTF8.self))
  }

  private func eval(_ sexp: String) {
    send(EmacsServer.evalRequest(sexp, wait: false))
  }

  /// Sends `request` in the background, logging a failure, and brings Emacs forward.
  private func send(_ request: String) {
    DispatchQueue.global().async { [context] in
      do {
        if case .error(let error) = try Self.send(request, timeout: 5) {
          context.log("Emacs failed: \(error)", level: "warning", logger: Self.name)
        }
      } catch {
        context.log("The Emacs server did not answer, is Emacs running? \(error)", level: "warning", logger: Self.name)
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
      self?.send(EmacsServer.visitRequest(protocolURL))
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
    let answer: EmacsServer.Answer
    do {
      answer = try Self.send(EmacsServer.evalRequest(sexp, wait: true), timeout: 1)
    } catch {
      context.log("Could not get the Emacs buffer context: \(error)", level: "warning", logger: Self.name)
      return nil
    }
    guard case .value(let output) = answer, let buffer = EmacsBuffer.parse(output: output) else {
      context.log("Could not get the Emacs buffer context: \(answer)", level: "warning", logger: Self.name)
      return nil
    }
    return buffer
  }
}
