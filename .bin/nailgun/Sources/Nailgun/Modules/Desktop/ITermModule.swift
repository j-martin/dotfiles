import AppKit
import NailgunCore

/// The iTerm2 context, its Open Quickly window and its working directory.
final class ITermModule: Module {
  static let name = "iTerm2"

  static let bundleID = "com.googlecode.iterm2"

  private let context: ModuleContext

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("iterm.omni") { _ in
      AppSwitcher.launchOrCycleFocus(Self.name) { ok in
        if ok {
          KeyPoster.press(31, flags: .maskCommand)  // O
        }
      }
    }
    context.contexts.register(bundleID: Self.bundleID) { _, _ in
      guard let session = Self.session() else {
        return nil
      }
      return AppContext(title: session.title, url: session.path, details: session.details)
    }
  }

  /// Returns the current session, nil when iTerm2 does not answer.
  static func session() -> ITermSession? {
    guard let values = try? AppsCommand.itermSession() else {
      return nil
    }
    return ITermSession(
      name: values["name"] ?? "", autoName: values["autoName"] ?? "", path: values["path"] ?? "",
      hostname: values["hostname"] ?? "", username: values["username"] ?? "", jobName: values["jobName"] ?? "",
      commandLine: values["commandLine"] ?? "")
  }

  /// Returns the working directory of the current session.
  static func workdir() -> String? {
    return session()?.workingDirectory
  }
}
