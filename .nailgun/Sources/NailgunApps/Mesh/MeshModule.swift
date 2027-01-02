import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// The mesh's actions: its status in an alert, reconnecting, and adding the machines to Herdr or removing them.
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
    context.mesh.handleSession(MeshAuthorize.info) { session in
      Output.log("Accepting the key of \(session.from) from the tunnels", level: "info", logger: "mesh")
      MeshAuthorize.handle(session)
    }
    context.mesh.handleSession(MeshPairInvite.info) { session in
      DispatchQueue.main.async { Self.confirmPairing(session) }
    }
    context.mesh.handleSession(MeshAddresses.info) { session in
      MeshAddresses.handle(session, settings: (try? MeshSettings.load()) ?? nil)
    }
    context.mesh.handleSession(MeshHomeSync.rebuildInfo) { session in
      Output.log("Rebuilding nailgun if a sync left it pending, for \(session.from)", level: "info", logger: "mesh")
      MeshHomeSync.handleRebuild(session)
    }
    let handlers: [String: (MeshSession) -> Void] = [
      MeshBinaries.pendingEvent: MeshBinaries.handlePending, MeshBinaries.uploadEvent: MeshBinaries.handleUpload,
      MeshBinaries.installEvent: { session in
        Output.log("Installing the build of nailgun from \(session.from)", level: "info", logger: "mesh")
        MeshBinaries.handleInstall(session)
      },
    ]
    for info in MeshBinaries.infos {
      if let handler = handlers[info.event] {
        context.mesh.handleSession(info, handler)
      }
    }
    context.mesh.start()
    context.automation.register("mesh.syncOthers") { _ in Self.syncOthers() }
    context.automation.register("mesh.private") { _ in Self.syncPrivate() }
    context.automation.register("mesh.status") { [weak self] _ in self?.showStatus() }
    context.automation.register(ScreenLock.action) { _ in Self.lockScreen() }
    // The other machines first: once this screen is locked, nothing more runs until it is unlocked.
    context.automation.register("screen.lockEverywhere") { [weak self] _ in
      self?.context.mesh.send(ScreenLock.action)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Self.lockScreen() }
    }
    context.automation.register("mesh.herdr") { _ in Self.pickHerdrMachines() }
    context.automation.register("mesh.ssh") { _ in Self.pickShell() }
    context.automation.register("mesh.pair") { _ in Self.pair() }
    context.automation.register("mesh.pairWith") { _ in Self.pickPairing() }
    context.automation.register("mesh.start") { [weak self] _ in self?.switchNode(stopped: false) }
    context.automation.register("mesh.stop") { [weak self] _ in self?.switchNode(stopped: true) }
    context.automation.register("mesh.reconnect") { [weak self] _ in
      self?.context.mesh.restart(force: true)
      Alert.show("Mesh - Reconnecting")
    }
  }

  /// Stops the node here until started again, or starts it, kept so after a restart (`mesh stop`, `start`).
  private func switchNode(stopped: Bool) {
    do {
      try context.mesh.set(stopped: stopped)
      Alert.show(stopped ? "Mesh - Stopped here, until started again" : "Mesh - Started here")
    } catch {
      Alert.show("Mesh - Could not \(stopped ? "stop" : "start") the node: \(error)", seconds: 6)
    }
  }

  /// Pulls the dotfiles on the other machines (`mesh sync --others --pull-only`) in the background, then shows
  /// how it went.
  private static func syncOthers() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    Alert.show("Mesh - Pulling the dotfiles on the other machines…")
    ProcessRunner.start(
      binary, ["mesh", "sync", "--others", "--pull-only"], timeout: MeshNode.commandRequestSeconds + 30
    ) { result in
      let output = (result.stdout + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
      Output.log("mesh sync --others: \(output)", level: result.succeeded ? "info" : "error", logger: "mesh")
      Alert.show("Mesh - " + (output.isEmpty ? "No other machine" : output), seconds: 8)
    }
  }

  /// Listens for a machine or the iOS app pairing (`mesh pair`) in the background, its code shown meanwhile,
  /// then shows how it went.
  private static func pair() {
    let code = MeshPairing.newCode()
    let pairing = MeshPair()
    let join = MeshPair.joinCommand(program: "nailgun mesh", code: code)
    Pasteboard.write(join, record: false)
    var lines = [
      "Mesh - Pairing code: \(code)",
      "On the other machine: \(join) (copied), or Pair in the iOS app",
      "Listening for \(MeshPairing.listenSeconds / 60) min",
    ]
    if !MeshPair.sshServerAnswers() {
      lines.append("⚠️ No ssh server answers on port 22: turn Remote Login on for the link to work")
    }
    let alert = Alert.show(lines.joined(separator: "\n"), seconds: TimeInterval(MeshPairing.listenSeconds))
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try pairing.listen(code: code) { Output.log($0, level: "warning", logger: "mesh") } }
      DispatchQueue.main.async {
        alert.close()
        switch result {
        case .success(let request?):
          Alert.show("Mesh - Paired with \(request.name): its key may sign in here", seconds: 6)
        case .success(nil):
          Alert.show("Mesh - No machine paired", seconds: 4)
        case .failure(let error):
          Alert.show("Mesh - Could not pair: \(error)", seconds: 6)
        }
      }
    }
  }

  /// Asks whether to pair with the machine of `session` (`mesh pair --machine` there), then listens for it, refusing
  /// once cancelled or after `MeshPairInvite.confirmSeconds`.
  private static func confirmPairing(_ session: MeshSession) {
    var answered = false
    let rows = [PickerRow(text: "Pair with \(session.from)", id: 0), PickerRow(text: "Refuse", id: 1)]
    Picker.shared.show(
      PickerRequest(
        placeholder: "\(session.from) asks to pair with this machine: its keys may then sign in here",
        rows: { _ in rows },
        onChoose: { row, _ in
          guard !answered else {
            return
          }
          answered = true
          guard row?.id == 0 else {
            MeshPairInvite.refuse(session, "its user refused")
            return
          }
          acceptPairing(session)
        }))
    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(MeshPairInvite.confirmSeconds)) {
      if !answered {
        answered = true
        MeshPairInvite.refuse(session, "no one confirmed within \(MeshPairInvite.confirmSeconds) s")
      }
    }
  }

  private static func acceptPairing(_ session: MeshSession) {
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try MeshPairInvite.accept(session, settings: (try? MeshSettings.load()) ?? nil) }
      DispatchQueue.main.async {
        switch result {
        case .success:
          Alert.show("Mesh - Paired with \(session.from): its key may sign in here", seconds: 6)
        case .failure(let error):
          Alert.show("Mesh - Could not pair with \(session.from): \(error)", seconds: 6)
        }
      }
    }
  }

  /// Picks a machine of the mesh, then pairs with it (`mesh pair --machine <machine>`) in the background, its user
  /// confirming there.
  private static func pickPairing() {
    DispatchQueue.global(qos: .userInitiated).async {
      let found = Result { try MeshCLI.fullStatus() }
      DispatchQueue.main.async {
        guard case .success(let status) = found else {
          if case .failure(let error) = found {
            Alert.show("Mesh - \(error)", seconds: 6)
          }
          return
        }
        let machines = status.machines.keys.filter { $0 != status.name }.sorted()
        let rows = machines.indices.map { PickerRow(text: machines[$0], id: $0) }
        Picker.shared.show(
          PickerRequest(
            placeholder: "Pair with (confirmed there)",
            rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
            onChoose: { row, _ in
              if let row {
                pairWith(machines[row.id])
              }
            }))
      }
    }
  }

  /// Runs `mesh pair --machine <machine>` in a new Herdr tab of `catchall`, where making its key may ask a
  /// passphrase.
  private static func pairWith(_ machine: String) {
    DispatchQueue.global(qos: .userInitiated).async {
      let command = "~/bin/nailgun-core mesh pair --machine \(Shell.quote(machine)); exec zsh -i"
      let opened = Result {
        let catchall = try SpaceStore(root: SpacesSettings.load().root).ensureCatchall()
        return try LiveHerdr().open(
          catchall, directory: Paths.expand("~"), argv: ["/bin/zsh", "-ic", command], tabName: "pair \(machine)",
          window: nil)
      }
      if case .failure(let error) = opened {
        DispatchQueue.main.async { Alert.show("Mesh - Could not pair with \(machine): \(error)", seconds: 6) }
      }
    }
  }

  /// Picks a machine of the mesh in the picker, then opens a shell on it (`mesh ssh <machine>`) in a new Herdr tab of
  /// `catchall`.
  private static func pickShell() {
    DispatchQueue.global(qos: .userInitiated).async {
      let found = Result { try MeshCLI.sshTargets() }
      DispatchQueue.main.async {
        switch found {
        case .failure(let error):
          Alert.show("Mesh - \(error)", seconds: 6)
        case .success(let targets) where targets.isEmpty:
          Alert.show("Mesh - No other machine to open a shell on", seconds: 6)
        case .success(let targets):
          let rows = targets.indices.map { PickerRow(text: targets[$0].label, id: $0) }
          Picker.shared.show(
            PickerRequest(
              placeholder: "Open a shell on",
              rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
              onChoose: { row, _ in
                if let row {
                  openShell(on: targets[row.id].machine)
                }
              }))
        }
      }
    }
  }

  /// Runs `mesh private` in a new Herdr tab of `catchall`, to read what it shared, a shell left once it ends.
  private static func syncPrivate() {
    DispatchQueue.global(qos: .userInitiated).async {
      let opened = Result {
        let catchall = try SpaceStore(root: SpacesSettings.load().root).ensureCatchall()
        return try LiveHerdr().open(
          catchall, directory: Paths.expand("~"),
          argv: ["/bin/zsh", "-ic", "~/bin/nailgun-core mesh private; exec zsh -i"],
          tabName: "private", window: nil)
      }
      if case .failure(let error) = opened {
        DispatchQueue.main.async { Alert.show("Mesh - Could not share the private settings: \(error)", seconds: 6) }
      }
    }
  }

  /// Opens `mesh ssh <machine>` in a new Herdr tab of `catchall`, named after the machine, a shell here left once it
  /// ends.
  private static func openShell(on machine: String) {
    DispatchQueue.global(qos: .userInitiated).async {
      let command = "~/bin/nailgun-core mesh ssh \(Shell.quote(machine)); exec zsh -i"
      let opened = Result {
        let catchall = try SpaceStore(root: SpacesSettings.load().root).ensureCatchall()
        return try LiveHerdr().open(
          catchall, directory: Paths.expand("~"), argv: ["/bin/zsh", "-ic", command], tabName: machine, window: nil)
      }
      if case .failure(let error) = opened {
        DispatchQueue.main.async { Alert.show("Mesh - Could not open a shell on \(machine): \(error)", seconds: 6) }
      }
    }
  }

  /// Picks Herdr machines to add or remove (`mesh herdr`) in the picker, the unreachable ones removed first,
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
              "⇥ marks or unmarks, ⇧⇥ marks all or none, ⌘R inverts, ⏎ picks the marked ones, ⌘D deletes it"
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

  /// Locks this Mac's screen, logging why it could not.
  private static func lockScreen() {
    do {
      try ScreenLock.lock()
    } catch {
      Output.log("Could not lock the screen: \(error)", level: "error")
      Alert.show("Could not lock the screen")
    }
  }
}
