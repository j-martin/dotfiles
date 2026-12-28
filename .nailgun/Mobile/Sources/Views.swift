import MeshCore
import SwiftUI
import UIKit

/// The mesh as a node graph, then every machine of it, how each is reached, and those not reachable now.
struct MeshView: View {
  @Environment(MeshClient.self) private var client

  var body: some View {
    List {
      Section {
        MeshDiagramView(diagram: MeshDiagram(status: client.status, unreachable: client.unreachableMachines))
      }
      Section("Machines") {
        if client.machines.isEmpty {
          Text("No machine reachable yet").foregroundStyle(.secondary)
        }
        ForEach(client.machines, id: \.self) { machine in
          VStack(alignment: .leading) {
            Text(machine)
            Text(reach(machine)).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      if !client.unreachableMachines.isEmpty {
        Section("Not Reachable") {
          ForEach(client.unreachableMachines, id: \.self) { machine in
            VStack(alignment: .leading) {
              Text(machine)
              Text(client.status.down[machine] ?? "Not linked to a machine reachable")
                .font(.caption).foregroundStyle(.secondary)
              if let host = client.hosts.first(where: { $0.name == machine }) {
                PairButton(host: host)
              }
            }
          }
        }
      }
      Section("Log") {
        ForEach(client.log) { line in
          Text("\(line.date.formatted(date: .omitted, time: .standard)) \(line.text)")
            .font(.caption.monospaced())
            .foregroundStyle(line.level == "error" ? .red : .primary)
        }
      }
    }
    .navigationTitle(client.name)
    .refreshable { client.relink() }
  }

  private func reach(_ machine: String) -> String {
    guard let route = client.route(to: machine) else {
      return "Reachable"
    }
    return route.isEmpty ? "Linked" : "Via " + route.joined(separator: " › ")
  }
}

/// Sends an event the machines describe, with its arguments, or any event, to every machine or one, waiting for the
/// replies when asked.
struct SendView: View {
  @Environment(MeshClient.self) private var client
  /// The event picked, empty for another one, typed.
  @State private var picked = ""
  @State private var typedEvent = ""
  @State private var typedArguments = ""
  @State private var values: [String] = []
  /// The lines listing the values of each argument that has a listing event, by its index, see `listValues`.
  @State private var listed: [Int: [String]] = [:]
  @State private var machine = ""
  @State private var replies: [MeshRouter.Reply]?
  @State private var waiting = false

  var body: some View {
    Form {
      quickMenus
      Section {
        Picker("Event", selection: $picked) {
          ForEach(client.events) { option in
            Text(option.info.event).tag(option.info.event)
          }
          Text("Another Event…").tag("")
        }
        .onChange(of: picked) {
          values = Array(repeating: "", count: option?.info.arguments.count ?? 0)
          listValues()
        }
        if let option {
          Text(option.info.summary).font(.callout).foregroundStyle(.secondary)
        } else {
          TextField("Event", text: $typedEvent)
        }
      } footer: {
        if client.loadingEvents {
          Text("Asking the machines which events they handle…")
        } else if client.events.isEmpty {
          Text("No machine described the events it handles: type one.")
        }
      }
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      arguments
      Section {
        Picker("To", selection: $machine) {
          Text("Every machine").tag("")
          ForEach(targets, id: \.self) { Text($0).tag($0) }
        }
        .onChange(of: machine) { listValues() }
      } footer: {
        if let option {
          Text("Handled by " + option.machines.joined(separator: ", ") + ".")
        }
      }
      Section {
        Button("Send") { client.send(event, arguments: argumentList, to: machine.isEmpty ? nil : machine) }
          .disabled(event.isEmpty)
        Button("Request and Wait for the Replies") { request() }
          .disabled(event.isEmpty || waiting)
      } footer: {
        if let reply = option?.info.reply {
          Text("It replies: \(reply).")
        }
      }
      if waiting {
        Section { ProgressView() }
      }
      if let replies {
        Section("Replies") {
          if replies.isEmpty {
            Text("No reply").foregroundStyle(.secondary)
          }
          ForEach(Array(replies.enumerated()), id: \.offset) { _, reply in
            VStack(alignment: .leading) {
              Text(reply.from).font(.headline)
              Text(reply.arguments.joined(separator: "\n")).font(.caption.monospaced())
            }
          }
        }
      }
    }
    .navigationTitle("Send")
    .dismissesKeyboard()
    .task { load() }
    .refreshable { load() }
  }

  /// A section per machine, of a menu per event of `MeshClient.listedEvents` it lists values for, sending the one
  /// tapped to that machine at once: the jobs, scenes and devices are each machine's own.
  @ViewBuilder private var quickMenus: some View {
    let options = client.listedEvents
    let machines = Set(options.flatMap { (client.listings[$0.info.event] ?? [:]).keys }).sorted()
    ForEach(machines, id: \.self) { machine in
      Section(machine) {
        ForEach(options) { option in
          if let lines = client.listings[option.info.event]?[machine], !lines.isEmpty {
            Menu(option.info.event) { values(lines, of: option.info.event, to: machine) }
          }
        }
      }
    }
  }

  @ViewBuilder private func values(_ lines: [String], of event: String, to machine: String) -> some View {
    ForEach(lines, id: \.self) { line in
      Button(line) {
        client.send(event, arguments: [MeshEventInfo.Argument.value(ofListed: line)], to: machine)
      }
    }
  }

  @ViewBuilder private var arguments: some View {
    if let option {
      if !option.info.arguments.isEmpty {
        Section("Arguments") {
          ForEach(Array(option.info.arguments.enumerated()), id: \.offset) { index, argument in
            if index < values.count {
              VStack(alignment: .leading) {
                if let lines = listed[index] {
                  Picker(argument.name, selection: $values[index]) {
                    Text(argument.optional ? "None" : "Pick one").tag("")
                    ForEach(lines, id: \.self) { Text($0).tag(MeshEventInfo.Argument.value(ofListed: $0)) }
                  }
                } else if let choices = argument.values {
                  Picker(argument.name, selection: $values[index]) {
                    if argument.optional {
                      Text("None").tag("")
                    }
                    ForEach(choices, id: \.self) { Text($0).tag($0) }
                  }
                } else {
                  TextField(
                    argument.name + (argument.optional ? " (optional)" : ""), text: $values[index], axis: .vertical)
                }
                Text(argument.summary).font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
    } else {
      Section("Arguments") {
        TextField("One a line", text: $typedArguments, axis: .vertical)
      }
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
    }
  }

  private var option: MeshClient.EventOption? {
    return client.events.first { $0.info.event == picked }
  }

  /// The machines to send to: those handling the event picked, else every machine reachable.
  private var targets: [String] {
    return option?.machines ?? client.machines
  }

  private var event: String {
    return option?.info.event ?? typedEvent.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var argumentList: [String] {
    guard let option else {
      return typedArguments.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
    var list = values
    while let last = list.last, last.isEmpty, list.count > option.info.arguments.filter({ !$0.optional }).count {
      list.removeLast()
    }
    return list
  }

  private func load() {
    client.loadEvents()
  }

  /// Asks the machine picked, else every machine, for the values of each argument that has a listing event (e.g.
  /// `jobs.list`), the lines of every machine answering kept once each.
  private func listValues() {
    listed = [:]
    guard let option else {
      return
    }
    let event = option.info.event
    for (index, argument) in option.info.arguments.enumerated() {
      guard let listing = argument.listedBy else {
        continue
      }
      client.request(listing, arguments: argument.listedWith ?? [], to: machine.isEmpty ? nil : machine) { replies in
        guard picked == event else {
          return
        }
        var seen = Set<String>()
        listed[index] = replies.flatMap(\.arguments).filter { seen.insert($0).inserted }
      }
    }
  }

  private func request() {
    waiting = true
    replies = nil
    client.request(event, arguments: argumentList, to: machine.isEmpty ? nil : machine) { replies in
      self.replies = replies
      waiting = false
    }
  }
}

/// The events the other machines sent the device, newest first.
struct EventsView: View {
  @Environment(MeshClient.self) private var client

  var body: some View {
    List(client.received) { item in
      VStack(alignment: .leading) {
        Text(([item.event] + item.arguments).joined(separator: " ")).font(.body.monospaced())
        Text("\(item.from), \(item.date.formatted(date: .omitted, time: .standard))")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .overlay {
      if client.received.isEmpty {
        ContentUnavailableView("No Event", systemImage: "tray")
      }
    }
    .navigationTitle("Events")
  }
}

/// The device's name and key, and the hosts it links to.
struct SettingsView: View {
  @Environment(MeshClient.self) private var client
  @State private var name = ""

  var body: some View {
    Form {
      Section("Device") {
        TextField("Name in the mesh", text: $name)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .onSubmit { client.name = name.trimmingCharacters(in: .whitespaces) }
      }
      Section {
        if let key = client.authorizedKey {
          Text(key).font(.caption.monospaced()).textSelection(.enabled)
          ShareLink(item: key)
          Button("Copy") { UIPasteboard.general.string = key }
        } else {
          Text(client.keyFailure ?? "No key").foregroundStyle(.red)
        }
      } header: {
        Text("SSH Key")
      } footer: {
        Text("Sign in to a host from its settings to add it to ~/.ssh/authorized_keys there, or add it yourself.")
      }
      Section {
        NavigationLink {
          EventsView()
        } label: {
          Label("Events", systemImage: "tray")
        }
      }
      Section("Hosts") {
        ForEach(client.hosts) { host in
          NavigationLink(host.name) { HostView(host: host, isNew: false) }
        }
        .onDelete { offsets in offsets.map { client.hosts[$0] }.forEach(client.delete) }
        NavigationLink("Add a Host") {
          HostView(host: MeshHost(name: "", address: "", user: ""), isNew: true)
        }
        .foregroundStyle(.tint)
        ScanPairingButton()
        MeshPairingButton()
      }
    }
    .navigationTitle("Settings")
    .toolbar { EditButton() }
    .dismissesKeyboard()
    .onAppear { name = client.name }
  }
}

/// A host's settings, saved with Save, and tested as they are with Test.
struct HostView: View {
  @Environment(MeshClient.self) private var client
  @Environment(\.dismiss) private var dismiss
  let host: MeshHost
  let isNew: Bool
  @State private var draft = MeshHost(name: "", address: "", user: "")
  @State private var testing = false
  @State private var testResult: (passed: Bool, text: String)?
  @State private var deleting = false

  var body: some View {
    Form {
      Section {
        LabeledContent("Name") { TextField("Its name in the mesh", text: $draft.name) }
        LabeledContent("Address") { TextField("Host name or IP address", text: $draft.address) }
        LabeledContent("Port") {
          TextField("22", value: $draft.port, format: .number.grouping(.never)).keyboardType(.numberPad)
        }
        LabeledContent("User") { TextField("User", text: $draft.user) }
        DisclosureGroup("Advanced") {
          LabeledContent("Other Addresses") {
            TextField(
              "One a line, tried in turn",
              text: Binding(
                get: { draft.alternatives.joined(separator: "\n") },
                set: { draft.alternatives = $0.components(separatedBy: "\n") }),
              axis: .vertical)
          }
          LabeledContent("Command") { TextField(MeshHost.defaultCommand, text: $draft.command, axis: .vertical) }
        }
      }
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      Section {
        Button {
          test()
        } label: {
          if testing {
            ProgressView()
          } else {
            Text("Test")
          }
        }
        .disabled(!draft.isComplete || testing)
        if let testResult {
          Label(testResult.text, systemImage: testResult.passed ? "checkmark.circle" : "xmark.circle")
            .foregroundStyle(testResult.passed ? .green : .red)
            .font(.callout)
        }
      } footer: {
        Text("Signs in with this device's key, as these settings say, and checks the command is there.")
      }
      Section {
        PairButton(host: draft) { draft = $0 }
          .disabled(draft.address.trimmingCharacters(in: .whitespaces).isEmpty)
      } footer: {
        Text(
          "Run `nailgun mesh pair` on the machine (or its menu's Pair a Machine or the iOS App…), then type the"
            + " code it shows: it adds this device's key and gives its user and host keys. No password."
        )
      }
      Section {
        if let key = client.knownHosts.key(for: draft.endpoint) {
          Text(key).font(.caption.monospaced()).textSelection(.enabled)
        }
        Button("Forget Its Host Key", role: .destructive) { client.forgetHostKey(of: draft) }
      } header: {
        Text("Host Key")
      } footer: {
        Text("Trusted the first time it links, then required to match.")
      }
      if !isNew {
        Section {
          Button("Delete This Host", role: .destructive) { deleting = true }
            .confirmationDialog(
              "Delete \(host.name)?", isPresented: $deleting, titleVisibility: .visible
            ) {
              Button("Delete", role: .destructive) {
                client.delete(host)
                dismiss()
              }
            } message: {
              Text("Its link closes and its host keys are forgotten; pair with it again to add it back.")
            }
        }
      }
    }
    .navigationTitle(isNew ? "New Host" : host.name)
    .dismissesKeyboard()
    .toolbar(.hidden, for: .tabBar)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {
          client.save(draft)
          dismiss()
        }
        .disabled(!draft.isComplete || (!isNew && draft == host))
      }
    }
    .onAppear { draft = host }
    .onChange(of: draft) { testResult = nil }
  }

  private func test() {
    testing = true
    testResult = nil
    let tested = draft
    Task {
      do {
        try await client.test(tested)
        testResult = (true, "Signed in to \(tested.address) as \(tested.user) with this device's key.")
      } catch {
        testResult = (false, "\(error)")
      }
      testing = false
    }
  }
}

/// Asks for the code `host` shows while it pairs (`mesh pair`), then pairs with it.
struct PairButton: View {
  @Environment(MeshClient.self) private var client
  let host: MeshHost
  /// Called with the host paired, its user and name filled.
  var paired: (MeshHost) -> Void = { _ in }
  @State private var asking = false
  @State private var code = ""
  @State private var pairing = false
  @State private var result: String?

  var body: some View {
    Button {
      code = ""
      asking = true
    } label: {
      if pairing {
        ProgressView()
      } else {
        Text("Pair With a Code…")
      }
    }
    .disabled(pairing)
    .alert("Pair With \(host.name.isEmpty ? host.address : host.name)", isPresented: $asking) {
      TextField("Code", text: $code)
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
      Button("Pair") { pair() }
        .disabled(MeshPairing.normalized(code) == nil)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("The code `mesh pair` shows on \(host.address).")
    }
    .alert(
      "Pairing", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } }),
      presenting: result
    ) { _ in
      Button("OK") { result = nil }
    } message: { text in
      Text(text)
    }
  }

  private func pair() {
    let code = code
    pairing = true
    Task {
      do {
        let host = try await client.pair(host, code: code)
        paired(host)
        result = "Paired with \(host.name): this device signs in as \(host.user) with its key."
      } catch {
        result = "\(error)"
      }
      pairing = false
    }
  }
}

extension View {
  /// Lets the keyboard go, which Return does not in a multi-line field (the arguments, one a line): a Done button above
  /// it, and dragging the form down, so the tabs under it are reachable again.
  func dismissesKeyboard() -> some View {
    scrollDismissesKeyboard(.interactively)
      .toolbar {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
          }
        }
      }
  }
}
