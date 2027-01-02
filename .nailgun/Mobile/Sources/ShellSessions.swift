import MeshCore
import SwiftUI

/// A shell of the app, kept running once left, until closed: its machine, the command it runs (an `hc attach`, a new
/// Herdr terminal, else the login shell), its terminal and what it tells.
@Observable @MainActor final class OpenShell: Identifiable, Hashable {
  nonisolated static func == (lhs: OpenShell, rhs: OpenShell) -> Bool {
    return lhs.id == rhs.id
  }

  nonisolated func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }

  let id = UUID()
  let machine: String
  let command: String?
  let title: String
  /// Whether it is a new shell of the machine: the Macs put its Herdr terminal in a pane (`herdr.putBack`), and quitting
  /// it ends that terminal.
  let isNew: Bool
  let terminal = ShellTerminal()
  var state = "Finding the way…"
  private(set) var started = false
  private(set) var ended = false

  init(machine: String, command: String?, title: String, isNew: Bool) {
    self.machine = machine
    self.command = command
    self.title = title
    self.isNew = isNew
  }

  /// Opens it through the mesh the first time it shows.
  func start(client: MeshClient) async {
    guard !started else {
      return
    }
    started = true
    if client.reachedMachines.isEmpty {
      state = "Waiting for the mesh…"
      guard await client.waitUntilLinked(within: 30) else {
        state = "The mesh is out of reach"
        return
      }
    }
    guard let key = client.shellKey else {
      state = "This device has no key"
      return
    }
    client.shellHops(to: machine) { [self] result in
      switch result {
      case .failure(let failure):
        state = failure.description
      case .success(let hops):
        state = hops.count > 1 ? "Via " + hops.dropLast().map(\.name).joined(separator: " › ") : "Direct"
        terminal.open(hops: hops, key: key, knownHosts: client.knownHosts, command: command) { [self] reason in
          state = reason ?? "Ended"
          ended = true
        }
        if isNew {
          // Once the shell started its Herdr terminal there.
          Task {
            try? await Task.sleep(for: .seconds(3))
            client.send("herdr.putBack", arguments: [])
          }
        }
      }
    }
  }

  /// Ends the connection; a Herdr terminal it attached to keeps running on the machine.
  func close() {
    terminal.close()
    ended = true
  }

  /// Ends its shell, typing `exit`, then the connection: a new shell's Herdr terminal ends with it.
  func quit() {
    terminal.type("exit\r")
    Task {
      try? await Task.sleep(for: .milliseconds(500))
      close()
    }
  }
}

/// The shells open in the app, the latest first, kept while the app runs so leaving one does not end it.
@Observable @MainActor final class ShellSessions {
  private(set) var sessions: [OpenShell] = []

  /// The open shell running `command` on `machine`, else a new one; a new shell of the machine is always new.
  func session(machine: String, command: String?, title: String, isNew: Bool = false) -> OpenShell {
    if !isNew, let open = sessions.first(where: { $0.machine == machine && $0.command == command && !$0.ended }) {
      return open
    }
    let session = OpenShell(machine: machine, command: command, title: title, isNew: isNew)
    sessions.insert(session, at: 0)
    return session
  }

  /// Closes `session` and forgets it.
  func remove(_ session: OpenShell) {
    session.close()
    sessions.removeAll { $0.id == session.id }
  }
}

/// A shell shown: its terminal and key row, a menu detaching or quitting it, and a sidebar, hidden until asked, to go
/// to another open shell or a pane of the machine's Herdr window by space and tab.
struct SessionView: View {
  @State var session: OpenShell
  @Environment(MeshClient.self) private var client
  @Environment(ShellSessions.self) private var sessions
  @Environment(\.dismiss) private var dismiss
  @State private var sidebar = false
  @State private var panes: [HerdrPanes.Pane] = []

  var body: some View {
    VStack(spacing: 0) {
      TerminalRepresentable(terminal: session.terminal).id(session.id)
      TerminalKeyRow(
        ctrlArmed: Binding(get: { session.terminal.ctrlArmed }, set: { session.terminal.ctrlArmed = $0 }),
        keyboardShown: session.terminal.keyboardShown, toggleKeyboard: { session.terminal.toggleKeyboard() },
        send: { session.terminal.type($0) })
    }
    .overlay(alignment: .leading) {
      if sidebar {
        ShellSidebar(current: session, panes: panes) { picked in
          session = picked
          withAnimation { sidebar = false }
        }
        .transition(.move(edge: .leading))
      }
    }
    .navigationTitle(session.title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .status) { Text(session.state).font(.caption).foregroundStyle(.secondary) }
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          withAnimation { sidebar.toggle() }
        } label: {
          Label("Spaces, Tabs and Panes", systemImage: "sidebar.left")
        }
      }
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button {
            sessions.remove(session)
            dismiss()
          } label: {
            Label(session.isNew ? "Detach, Keeping It Running in Herdr" : "Detach", systemImage: "eject")
          }
          if session.isNew {
            Button(role: .destructive) {
              session.quit()
              sessions.remove(session)
              dismiss()
            } label: {
              Label("Quit the Shell", systemImage: "xmark.circle")
            }
          }
        } label: {
          Label("Close", systemImage: "xmark")
        }
      }
    }
    .task(id: session.id) { await session.start(client: client) }
    .task(id: sidebar) {
      if sidebar {
        panes = await client.panes(of: session.machine)
      }
    }
  }
}

/// The sidebar of a shell: the open shells, then the panes of its machine's Herdr window by `space › tab`, the one
/// tapped shown in its place.
private struct ShellSidebar: View {
  let current: OpenShell
  let panes: [HerdrPanes.Pane]
  let pick: (OpenShell) -> Void
  @Environment(ShellSessions.self) private var sessions

  var body: some View {
    List {
      Section("Open") {
        ForEach(sessions.sessions) { session in
          Button {
            pick(session)
          } label: {
            row(session.title, "\(session.machine) · \(session.state)", selected: session.id == current.id)
          }
        }
      }
      ForEach(groups, id: \.title) { group in
        Section(group.title) {
          ForEach(group.panes, id: \.self) { pane in
            Button {
              pick(
                sessions.session(
                  machine: pane.machine, command: pane.agent.attachCommand, title: "\(pane.space) › \(pane.title)"))
            } label: {
              row(
                pane.title, "\(pane.terminal) · \(pane.status)", selected: current.command == pane.agent.attachCommand)
            }
          }
        }
      }
      if panes.isEmpty {
        Text("Asking \(current.machine)…").foregroundStyle(.secondary)
      }
    }
    .listStyle(.sidebar)
    .frame(width: 300)
    .background(.regularMaterial)
  }

  private func row(_ title: String, _ detail: String, selected: Bool) -> some View {
    VStack(alignment: .leading) {
      Text(title).lineLimit(1).fontWeight(selected ? .semibold : .regular)
      Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }
  }

  /// The panes by `space › tab`, in the order the machine told them.
  private var groups: [(title: String, panes: [HerdrPanes.Pane])] {
    var groups: [(title: String, panes: [HerdrPanes.Pane])] = []
    for pane in panes {
      let title = "\(pane.space) › \(pane.tab)"
      if let index = groups.firstIndex(where: { $0.title == title }) {
        groups[index].panes.append(pane)
      } else {
        groups.append((title, [pane]))
      }
    }
    return groups
  }
}
