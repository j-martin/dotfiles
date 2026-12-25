import NIOSSH
import SwiftTerm
import SwiftUI
import UIKit

/// The machines of the mesh a shell may open on, the one tapped opened in a terminal.
struct ShellsView: View {
  @Environment(MeshClient.self) private var client

  var body: some View {
    List(client.shellMachines, id: \.self) { machine in
      NavigationLink(machine) { ShellView(machine: machine) }
    }
    .overlay {
      if client.shellMachines.isEmpty {
        ContentUnavailableView("No Machine", systemImage: "terminal", description: Text("Add a host in Settings."))
      }
    }
    .navigationTitle("Shells")
  }
}

/// A shell on `machine`, through the tunnels of the mesh when the device does not link to it (`SSHShell`).
struct ShellView: View {
  let machine: String
  @Environment(MeshClient.self) private var client
  @State private var state = "Finding the way…"
  @State private var terminal = ShellTerminal()

  var body: some View {
    TerminalRepresentable(terminal: terminal)
      .ignoresSafeArea(.container, edges: .bottom)
      .navigationTitle(machine)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .status) { Text(state).font(.caption).foregroundStyle(.secondary) }
      }
      .task { open() }
      .onDisappear { terminal.close() }
  }

  private func open() {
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
        terminal.open(hops: hops, key: key, knownHosts: client.knownHosts) { reason in
          state = reason ?? "Ended"
        }
      }
    }
  }
}

/// The terminal of a shell: what it prints fed to SwiftTerm, what is typed sent to it.
@MainActor final class ShellTerminal: NSObject, TerminalViewDelegate {
  let view = TerminalView(frame: .zero)
  private var shell: SSHShell?
  /// The size the view last told, sent to the shell as it opens.
  private var columns = 80
  private var rows = 24

  override init() {
    super.init()
    view.terminalDelegate = self
  }

  func open(
    hops: [SSHShell.Hop], key: NIOSSHPrivateKey, knownHosts: KnownHosts,
    ended: @escaping @MainActor (String?) -> Void
  ) {
    let view = view
    shell = SSHShell(
      hops: hops, key: key, knownHosts: knownHosts, columns: columns, rows: rows,
      output: { data in
        Task { @MainActor in view.feed(byteArray: ArraySlice(data)) }
      },
      ended: { reason in
        Task { @MainActor in ended(reason) }
      })
    view.becomeFirstResponder()
  }

  func close() {
    shell?.close()
  }

  nonisolated func send(source: TerminalView, data: ArraySlice<UInt8>) {
    let bytes = Data(data)
    Task { @MainActor in self.shell?.write(bytes) }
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
