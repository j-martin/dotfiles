import AppKit
import NailgunCore
import NailgunKit
import StaplerCore

/// The mesh's actions: its status in an alert, reconnecting, and adding the machines to Herdr or removing them.
package final class MeshModule: Module {
  package static let name = "mesh"
  private let context: ModuleContext
  private let herdrQueue = DispatchQueue(label: "mesh.herdr")
  private let herdrSync = HerdrMeshSync { Output.log($0, level: "info", logger: "mesh") }
  private var herdrTimer: Timer?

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
    context.automation.register("mesh.herdr") { _ in Self.pickHerdrMachines() }
    if Shell.has("hc") {
      herdrTimer = Timer.scheduledTimer(withTimeInterval: HerdrMeshSync.checkSeconds, repeats: true) { [weak self] _ in
        self?.syncHerdr()
      }
    }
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

  /// Keeps the Herdr machines of the mesh to those it reaches, in the background (`HerdrMeshSync`).
  private func syncHerdr() {
    guard let status = context.mesh.status() else {
      return
    }
    herdrQueue.async { [herdrSync] in
      do {
        try herdrSync.check(status)
      } catch {
        Output.log("Could not check the Herdr machines: \(error)", level: "error", logger: "mesh")
      }
    }
  }

  /// Picks Herdr machines to add or remove (`daemon mesh herdr`) in the picker, the unreachable ones removed first,
  /// ⌘D deleting the highlighted one then picking again, `notes` shown above, then shows what was done.
  private static func pickHerdrMachines(notes earlier: [String] = []) {
    let machines = HerdrMachines()
    DispatchQueue.global(qos: .userInitiated).async {
      let found = Result { () -> (removed: [String], rows: [HerdrMachines.Row]) in
        let removed = try machines.removeUnreachable()
        return (removed, try machines.rows(reach: (try? MeshCLI.fullStatus())?.reach ?? [:]))
      }
      DispatchQueue.main.async {
        switch found {
        case .failure(let error):
          Alert.show("Herdr machines - \(error)", seconds: 6)
        case .success(let found):
          let notes =
            earlier + found.removed.map { "Removed the machine \($0), unreachable: pick it to add it back." }
          guard !found.rows.isEmpty else {
            Alert.show((["Herdr machines - None to add or remove"] + notes).joined(separator: "\n"), seconds: 6)
            return
          }
          let lines = HerdrMachines.lines(found.rows)
          let rows = lines.indices.map { PickerRow(text: lines[$0], id: $0) }
          var picker = PickerRequest(
            placeholder: "Herdr machines to add or remove",
            rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
            onChoose: { row, _ in toggle(row.map { [found.rows[$0.id]] } ?? [], machines: machines) },
            message: (notes + [
              "⇥ marks or unmarks, ⇧⇥ marks all or none, ⌘R inverts, ⏎ picks the marked ones, ⌘D deletes for good"
            ]).joined(separator: "\n"))
          picker.onChooseMany = { picked in toggle(picked.map { found.rows[$0.id] }, machines: machines) }
          picker.keyActions = [
            PickerKeyAction(
              key: MeshCLI.herdrDeleteKey.key, modifiers: .command, applies: { _ in true },
              run: { row in delete(found.rows[row.id], machines: machines) })
          ]
          Picker.shared.show(picker)
        }
      }
    }
  }

  /// Deletes the machine of `row` in the background, then picks again.
  private static func delete(_ row: HerdrMachines.Row, machines: HerdrMachines) {
    DispatchQueue.global(qos: .userInitiated).async {
      let note: String
      do {
        note = try machines.delete(row)
      } catch {
        note = "Could not delete the machine \(row.name): \(error)"
      }
      DispatchQueue.main.async { pickHerdrMachines(notes: [note]) }
    }
  }

  /// Adds the machines of `rows` to Herdr or removes them in the background, then shows what was done.
  private static func toggle(_ rows: [HerdrMachines.Row], machines: HerdrMachines) {
    guard !rows.isEmpty else {
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      var lines: [String] = []
      for row in rows {
        do {
          lines.append(try machines.toggle(row))
        } catch {
          lines.append("Could not add or remove the machine \(row.name): \(error)")
        }
      }
      DispatchQueue.main.async { Alert.show("Herdr machines\n" + lines.joined(separator: "\n"), seconds: 8) }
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
