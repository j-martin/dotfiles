import MeshCore
import NIOSSH
import SwiftTerm
import SwiftUI
import UIKit

/// The agents running in Herdr on the machines of the mesh, those needing the user first (`MeshAgent.board`), the one
/// tapped attached in a terminal (`hc attach`); then the machines a shell may open on.
struct ShellsView: View {
  @Environment(MeshClient.self) private var client

  var body: some View {
    @Bindable var client = client
    List {
      Section("Agents") {
        ForEach(client.agents, id: \.self) { agent in
          NavigationLink(value: agent) { AgentRow(agent: agent) }
        }
        if client.agents.isEmpty {
          Text(client.loadingAgents ? "Asking the machines…" : "No agent").foregroundStyle(.secondary)
        }
      }
      Section("Machines") {
        ForEach(client.shellMachines, id: \.self) { machine in
          NavigationLink(machine) { MachinePanesView(machine: machine) }
        }
        if client.shellMachines.isEmpty {
          Text("Add a host in Settings.").foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle("Shells")
    .refreshable { await client.reloadAgents() }
    .navigationDestination(for: MeshAgent.self) { agent in AgentShellView(agent: agent) }
    .navigationDestination(item: $client.openAgent) { agent in AgentShellView(agent: agent) }
  }
}

/// The panes of a machine's Herdr window by space and tab (`HerdrPanes`), the one tapped attached, the one held
/// previewed; and a new shell.
private struct MachinePanesView: View {
  let machine: String
  @Environment(MeshClient.self) private var client
  @State private var panes: [HerdrPanes.Pane] = []
  @State private var loading = true

  var body: some View {
    List {
      Section {
        NavigationLink {
          ShellView(machine: machine, command: MeshAgent.newShellCommand, putBack: true)
        } label: {
          Label("New Shell", systemImage: "plus.rectangle")
        }
      }
      ForEach(groups, id: \.title) { group in
        Section(group.title) {
          ForEach(group.panes, id: \.self) { pane in
            NavigationLink(value: pane.agent) {
              VStack(alignment: .leading) {
                Text(pane.title).lineLimit(1)
                Text("\(pane.terminal) · \(pane.status)").font(.caption).foregroundStyle(.secondary)
              }
            }
            .contextMenu {
              Button {
                client.openAgent = pane.agent
              } label: {
                Label("Attach", systemImage: "terminal")
              }
            } preview: {
              PanePreview(pane: pane, client: client)
            }
          }
        }
      }
      if panes.isEmpty {
        Text(loading ? "Asking \(machine)…" : "No Herdr pane").foregroundStyle(.secondary)
      }
    }
    .navigationTitle(machine)
    .refreshable { await load() }
    .task { await load() }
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

  private func load() async {
    loading = true
    panes = await client.panes(of: machine)
    loading = false
  }
}

/// The last lines of a pane's screen, shown while it is held: given the client, as a context menu's preview is drawn
/// outside the view's environment.
private struct PanePreview: View {
  let pane: HerdrPanes.Pane
  let client: MeshClient
  @State private var lines: [String]?

  var body: some View {
    ScrollView {
      Text(lines?.joined(separator: "\n") ?? "Reading \(pane.terminal)…")
        .font(.system(size: 10, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }
    .defaultScrollAnchor(.bottom)
    .frame(width: 360, height: 420)
    .background(.black)
    .foregroundStyle(.white)
    .task { lines = await client.screen(of: pane) }
  }
}

/// The live terminal of an agent: `hc attach` on its machine.
private struct AgentShellView: View {
  let agent: MeshAgent

  var body: some View {
    ShellView(machine: agent.machine, command: agent.attachCommand, title: agent.space)
  }
}

/// An agent of the board: its status as a colour, as herdrup shows it, its space, program and machine.
private struct AgentRow: View {
  let agent: MeshAgent

  var body: some View {
    HStack {
      Circle().fill(color).frame(width: 10, height: 10)
      VStack(alignment: .leading) {
        Text(agent.space).lineLimit(1)
        Text("\(agent.app) · \(agent.status) · \(agent.machine)").font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var color: SwiftUI.Color {
    switch agent.status {
    case "blocked": return .orange
    case "working": return .blue
    case "done": return .green
    default: return .gray
    }
  }
}

/// A shell on `machine`, through the tunnels of the mesh when the device does not link to it (`SSHShell`).
struct ShellView: View {
  let machine: String
  /// Run instead of the login shell, e.g. `hc attach t7`.
  var command: String?
  var title: String?
  /// Whether the Macs put its terminal, in no pane, in their Herdr window once it runs (`herdr.putBack`).
  var putBack = false
  @Environment(MeshClient.self) private var client
  @State private var state = "Finding the way…"
  @State private var terminal = ShellTerminal()

  var body: some View {
    VStack(spacing: 0) {
      TerminalRepresentable(terminal: terminal)
      TerminalKeyRow(
        ctrlArmed: Binding(get: { terminal.ctrlArmed }, set: { terminal.ctrlArmed = $0 }),
        keyboardShown: terminal.keyboardShown, toggleKeyboard: { terminal.toggleKeyboard() },
        send: { terminal.type($0) })
    }
    .navigationTitle(title ?? machine)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .status) { Text(state).font(.caption).foregroundStyle(.secondary) }
    }
    .task { await open() }
    .onDisappear { terminal.close() }
  }

  private func open() async {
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
    client.shellHops(to: machine) { result in
      switch result {
      case .failure(let failure):
        state = failure.description
      case .success(let hops):
        state = hops.count > 1 ? "Via " + hops.dropLast().map(\.name).joined(separator: " › ") : "Direct"
        terminal.open(hops: hops, key: key, knownHosts: client.knownHosts, command: command) { reason in
          state = reason ?? "Ended"
        }
        if putBack {
          // Once the shell started its Herdr terminal there.
          Task {
            try? await Task.sleep(for: .seconds(3))
            client.send("herdr.putBack", arguments: [])
          }
        }
      }
    }
  }
}

/// The terminal of a shell: what it prints fed to SwiftTerm, what is typed sent to it.
@Observable @MainActor final class ShellTerminal: NSObject, TerminalViewDelegate {
  @ObservationIgnored let view = TerminalView(frame: .zero)
  /// The next key typed is sent as its control byte, e.g. `c` as ^C.
  var ctrlArmed = false
  /// Whether the keyboard shows, as the system tells it, e.g. once the terminal is tapped.
  var keyboardShown = false
  @ObservationIgnored private var shell: SSHShell?
  /// The size the view last told, sent to the shell as it opens.
  @ObservationIgnored private var columns = 80
  @ObservationIgnored private var rows = 24

  override init() {
    super.init()
    view.terminalDelegate = self
    // The key row under the terminal (`TerminalKeyRow`) replaces SwiftTerm's own above the keyboard.
    view.inputAccessoryView = nil
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(keyboardDidShow), name: UIResponder.keyboardDidShowNotification, object: nil)
    center.addObserver(
      self, selector: #selector(keyboardDidHide), name: UIResponder.keyboardDidHideNotification, object: nil)
  }

  @objc private func keyboardDidShow() {
    keyboardShown = true
  }

  @objc private func keyboardDidHide() {
    keyboardShown = false
  }

  /// Hides the keyboard when it shows, else shows it, the terminal keeping what it shows either way.
  func toggleKeyboard() {
    if view.isFirstResponder {
      view.resignFirstResponder()
    } else {
      view.becomeFirstResponder()
    }
  }

  func open(
    hops: [SSHShell.Hop], key: NIOSSHPrivateKey, knownHosts: KnownHosts, command: String? = nil,
    ended: @escaping @MainActor (String?) -> Void
  ) {
    let view = view
    shell = SSHShell(
      hops: hops, key: key, knownHosts: knownHosts, columns: columns, rows: rows, command: command,
      output: { data in
        Task { @MainActor in view.feed(byteArray: ArraySlice(data)) }
      },
      ended: { reason in
        Task { @MainActor in ended(reason) }
      })
    view.becomeFirstResponder()
  }

  /// Types `text` into the shell, as the key row does.
  func type(_ text: String) {
    shell?.write(Data(text.utf8))
  }

  func close() {
    shell?.close()
  }

  nonisolated func send(source: TerminalView, data: ArraySlice<UInt8>) {
    let bytes = Data(data)
    Task { @MainActor in
      var bytes = bytes
      if self.ctrlArmed, bytes.count == 1, let byte = bytes.first, (0x40...0x7f).contains(byte | 0x20) {
        bytes = Data([byte & 0x1f])
        self.ctrlArmed = false
      }
      self.shell?.write(bytes)
    }
  }

  nonisolated func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
    Task { @MainActor in
      self.columns = newCols
      self.rows = newRows
      self.shell?.resize(columns: newCols, rows: newRows)
    }
  }

  nonisolated func setTerminalTitle(source: TerminalView, title: String) {}
  nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
  nonisolated func scrolled(source: TerminalView, position: Double) {}
  nonisolated func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
    guard let url = URL(string: link) else {
      return
    }
    Task { @MainActor in UIApplication.shared.open(url) }
  }
  nonisolated func bell(source: TerminalView) {}
  nonisolated func clipboardCopy(source: TerminalView, content: Data) {
    let text = String(decoding: content, as: UTF8.self)
    Task { @MainActor in UIPasteboard.general.string = text }
  }
  nonisolated func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
  nonisolated func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

private struct TerminalRepresentable: UIViewRepresentable {
  let terminal: ShellTerminal

  func makeUIView(context: Context) -> TerminalView {
    return terminal.view
  }

  func updateUIView(_ view: TerminalView, context: Context) {}
}
