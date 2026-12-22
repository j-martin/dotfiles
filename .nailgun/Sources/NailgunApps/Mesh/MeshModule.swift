import AppKit
import NailgunCore
import NailgunKit
import StaplerCore

/// The mesh's actions: its status in an alert, and reconnecting.
package final class MeshModule: Module {
  package static let name = "mesh"
  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.mesh.handleSession(MeshHomeSync.info) { session in
      Output.log("Syncing the dotfiles for \(session.from)", level: "info", logger: "mesh")
      MeshHomeSync.handle(session)
    }
    context.mesh.handleSession(MeshHomeSync.rebuildInfo) { session in
      Output.log("Rebuilding nailgun if a sync left it pending, for \(session.from)", level: "info", logger: "mesh")
      MeshHomeSync.handleRebuild(session)
    }
    context.mesh.start()
    context.automation.register("mesh.syncOthers") { _ in Self.syncOthers() }
    context.automation.register("mesh.status") { [weak self] _ in self?.showStatus() }
    context.automation.register("mesh.reconnect") { [weak self] _ in
      self?.context.mesh.restart(force: true)
      Alert.show("Mesh - Reconnecting")
    }
  }

  /// Pulls the dotfiles on the other machines (`daemon mesh sync --others --pull-only`) in the background, then shows
  /// how it went.
  private static func syncOthers() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    Alert.show("Mesh - Pulling the dotfiles on the other machines…")
    ProcessRunner.start(
      binary, ["daemon", "mesh", "sync", "--others", "--pull-only"], timeout: MeshNode.commandRequestSeconds + 30
    ) { result in
      let output = (result.stdout + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
      Output.log("mesh sync --others: \(output)", level: result.succeeded ? "info" : "error", logger: "mesh")
      Alert.show("Mesh - " + (output.isEmpty ? "No other machine" : output), seconds: 8)
    }
  }

  private func showStatus() {
    guard context.mesh.status() != nil else {
      Alert.show("Mesh - No `mesh` setting in nailgun.yaml", seconds: 4)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      guard let status = try? MeshCLI.fullStatus() else {
        DispatchQueue.main.async { Alert.show("Mesh - No answer from the mesh node", seconds: 4) }
        return
      }
      DispatchQueue.main.async { Alert.show("Mesh\n" + status.text(), seconds: 8) }
    }
  }
}
