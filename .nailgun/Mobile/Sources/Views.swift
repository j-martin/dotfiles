import MeshCore
import SwiftUI

/// The machines linked and reachable, and why the others are not.
struct MeshView: View {
  @Environment(MeshClient.self) private var client

  var body: some View {
    List {
      Section("Linked") {
        if client.status.links.isEmpty {
          Text("No link yet").foregroundStyle(.secondary)
        }
        ForEach(client.status.links, id: \.self) { Text($0) }
      }
      Section("Reachable") {
        ForEach(client.machines, id: \.self) { machine in
          VStack(alignment: .leading) {
            Text(machine)
            let path = client.status.machines[machine] ?? []
            if path.count > 2 {
              Text("via " + path.dropFirst().dropLast().joined(separator: " › "))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
      if !client.status.down.isEmpty {
        Section("Down") {
          ForEach(client.status.down.sorted(by: { $0.key < $1.key }), id: \.key) { name, reason in
            VStack(alignment: .leading) {
              Text(name)
              Text(reason).font(.caption).foregroundStyle(.secondary)
              if let host = client.hosts.first(where: { $0.name == name }) {
                SignInButton(host: host)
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
}

/// Sends an event, or a request whose replies it shows, to every machine or one.
struct SendView: View {
  @Environment(MeshClient.self) private var client
  @State private var event = ""
  @State private var arguments = ""
  @State private var machine = ""
  @State private var replies: [MeshRouter.Reply]?
  @State private var waiting = false

  var body: some View {
    Form {
      Section {
        TextField("Event, e.g. audio.pause", text: $event)
        TextField("Arguments, one a line", text: $arguments, axis: .vertical)
        Picker("To", selection: $machine) {
          Text("Every machine").tag("")
          ForEach(client.machines, id: \.self) { Text($0).tag($0) }
        }
      }
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      Section {
        Button("Send") { client.send(trimmedEvent, arguments: argumentList) }
          .disabled(trimmedEvent.isEmpty || !machine.isEmpty)
        Button("Request and Wait for the Replies") { request() }
          .disabled(trimmedEvent.isEmpty || waiting)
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
  }

  private var trimmedEvent: String {
    return event.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var argumentList: [String] {
    return arguments.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
  }

  private func request() {
    waiting = true
    replies = nil
    client.request(trimmedEvent, arguments: argumentList, to: machine.isEmpty ? nil : machine) { replies in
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
    @Bindable var client = client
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
      Section("Hosts") {
        ForEach($client.hosts) { $host in
          NavigationLink(host.name.isEmpty ? "New Host" : host.name) {
            HostView(host: $host)
          }
        }
        .onDelete { client.hosts.remove(atOffsets: $0) }
        Button("Add a Host") {
          client.hosts.append(MeshHost(name: "", address: "", user: ""))
        }
      }
    }
    .navigationTitle("Settings")
    .onAppear { name = client.name }
  }
}

/// A host's settings, saved as they are left.
struct HostView: View {
  @Environment(MeshClient.self) private var client
  @Binding var host: MeshHost
  @State private var draft = MeshHost(name: "", address: "", user: "")

  var body: some View {
    Form {
      Section {
        TextField("Name in the mesh", text: $draft.name)
        TextField("Address", text: $draft.address)
        TextField("Port", value: $draft.port, format: .number.grouping(.never))
          .keyboardType(.numberPad)
        TextField("User", text: $draft.user)
        TextField("Command", text: $draft.command, axis: .vertical)
      }
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      Section {
        SignInButton(host: draft)
          .disabled(!draft.isComplete)
      } footer: {
        Text(
          "Signs in with your password, used this once and never kept, to add this device's key to ~/.ssh/authorized_keys there."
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
    }
    .navigationTitle(draft.name.isEmpty ? "New Host" : draft.name)
    .onAppear { draft = host }
    .onDisappear {
      if draft != host {
        host = draft
      }
    }
  }
}

/// Asks for a user and password of `host`, then signs in with them to install the device's key there.
struct SignInButton: View {
  @Environment(MeshClient.self) private var client
  let host: MeshHost
  @State private var asking = false
  @State private var user = ""
  @State private var password = ""
  @State private var installing = false
  @State private var result: String?

  var body: some View {
    Button {
      user = host.user
      password = ""
      asking = true
    } label: {
      if installing {
        ProgressView()
      } else {
        Text("Sign In to Install This Device's Key…")
      }
    }
    .disabled(installing)
    .alert("Sign In to \(host.name)", isPresented: $asking) {
      TextField("User", text: $user)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textContentType(.username)
      SecureField("Password", text: $password)
        .textContentType(.password)
      Button("Install the Key") { install() }
        .disabled(user.isEmpty || password.isEmpty)
      Button("Cancel", role: .cancel) { password = "" }
    } message: {
      Text("The password signs in to \(host.address) once to add this device's key, and is never kept.")
    }
    .alert(
      "Device Key", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } }),
      presenting: result
    ) { _ in
      Button("OK") { result = nil }
    } message: { text in
      Text(text)
    }
  }

  private func install() {
    let user = user.trimmingCharacters(in: .whitespaces)
    let password = password
    self.password = ""
    installing = true
    Task {
      do {
        try await client.installKey(on: host, user: user, password: password)
        result = "This device's key is installed for \(user) on \(host.name)."
      } catch {
        result = "\(error)"
      }
      installing = false
    }
  }
}
