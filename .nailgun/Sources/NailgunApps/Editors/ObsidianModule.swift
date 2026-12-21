import AppKit
import NailgunCore
import NailgunKit

/// Message drafts in Obsidian, named after what the focused window shows, with a link to it when it has a URL, and the
/// context of the active note.
package final class ObsidianModule: Module {
  package static let name = "obsidian"

  static let bundleID = "md.obsidian"
  static let appName = "Obsidian"

  private static let activeFileCode = """
    (() => {
      const f = app.workspace.getActiveFile();
      const e = app.workspace.activeEditor?.editor;
      return JSON.stringify(f && {
        title: f.basename,
        path: app.vault.adapter.basePath + '/' + f.path,
        line: e ? e.getCursor('from').line + 1 : null,
        endLine: e ? e.getCursor('to').line + 1 : null,
      });
    })()
    """

  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("obsidian.newDraft") { [weak self] _ in self?.newDraft() }
    context.contexts.register(bundleID: Self.bundleID) { [weak self] _, _ in
      guard let file = self?.activeFile() else {
        return nil
      }
      return AppContext(title: file.title, path: file.path, line: file.line, endLine: file.endLine)
    }
  }

  /// Creates and opens a draft in the directory of the setting `obsidianDraftsFolder` of the vault
  /// `obsidianDraftsVault`, named after the focused window.
  func newDraft() {
    let vault = context.settings.value("obsidianDraftsVault", as: String.self) ?? "Work"
    let directory =
      context.settings.value("obsidianDraftsDirectory", as: String.self)
      ?? context.settings.value("obsidianDraftsFolder", as: String.self) ?? "Message Drafts"
    let window = Window.focused()
    let appContext = window.map { context.contexts.windowContext(of: $0) }
    let path = directory + "/" + ObsidianDraft.fileName(time: Date(), title: appContext?.title ?? "")
    let content = ObsidianDraft.content(title: appContext?.title, url: appContext?.url)
    guard let url = ObsidianDraft.newNoteURL(vault: vault, path: path, content: content) else {
      context.log("Could not build the URL creating \(path)", level: "error", logger: Self.name)
      return
    }
    NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { [context] _, error in
      guard let error else {
        return
      }
      DispatchQueue.main.async {
        context.log("Failed to create \(path): \(error)", level: "error", logger: Self.name)
        Alert.show("Obsidian: failed to create the draft, see logs", seconds: 5)
      }
    }
  }

  /// Returns the active note with the selected lines, or the cursor line, nil when Obsidian does not answer.
  func activeFile() -> ObsidianFile? {
    let result = ProcessRunner.run("obsidian", ["eval", "code=" + Self.activeFileCode], timeout: 2)
    guard let file = ObsidianFile.parse(output: result.stdout) else {
      context.log("Failed to get the active file: \(result.stdout) \(result.stderr)", level: "error", logger: Self.name)
      return nil
    }
    return file
  }
}
