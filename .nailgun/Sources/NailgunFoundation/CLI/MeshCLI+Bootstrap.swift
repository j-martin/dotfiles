import Foundation

/// `mesh bootstrap`: puts a new machine in the mesh over ssh alone, no dotfiles there.
extension MeshCLI {
  /// Installs `nailgun-core` on the machine at `destination` (its ssh destination, `options` more ssh options), built
  /// here for it (`MeshBinaries`), then pairs with it as `pair` does, and prints the host to add to the mesh setting.
  /// ssh may ask for a password meanwhile, before the pairing gives it a key.
  static func bootstrap(_ arguments: [String], program: String) throws -> Int32 {
    guard let destination = arguments.first else {
      return fail("Usage: \(program) bootstrap <destination> [ssh options...]")
    }
    let options = Array(arguments.dropFirst())
    let ssh = { (command: String, input: Data?) throws -> String in
      let captured = try Shell.capture("ssh", options + [destination, command], input: input, timeout: 600)
      guard captured.status == 0 else {
        let errors = String(decoding: captured.errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        throw MeshFailure(description: "ssh \(destination) failed (\(captured.status)): \(errors)")
      }
      return String(decoding: captured.output, as: UTF8.self)
    }
    SpaceCLI.printError("Asking \(destination) what it runs…")
    let here = MeshBinaries.here(pending: false)
    guard
      var platform = MeshBinaries.Platform(
        probe: try ssh(Self.probeCommand, nil), commit: here.commit)
    else {
      return fail("\(destination) runs neither macOS nor Linux")
    }
    platform.pending = true
    if case .rebuild(let reason) = MeshBinaries.plan(
      for: platform, here: here, docker: Shell.has("docker"))
    {
      return fail("Cannot build nailgun for \(destination): \(reason)")
    }
    let path = try MeshBinaries.build(for: platform) { SpaceCLI.printError($0.trimmingCharacters(in: .newlines)) }
    let upload = ".local/state/nailgun/uploads/\(platform.buildName)"
    SpaceCLI.printError("Copying it to \(destination)…")
    _ = try ssh(
      "mkdir -p ~/.local/state/nailgun/uploads && cat > \(Shell.quote(upload))",
      try Data(contentsOf: URL(fileURLWithPath: path)))
    SpaceCLI.printError("Installing nailgun-core there…")
    _ = try ssh(MeshBinaries.installScript(build: upload, linux: platform.os == "linux", app: false), nil)
    SpaceCLI.printError("Installed ~/bin/nailgun-core on \(destination). Pairing with it…")
    let name = try pairRemote(destination, options: options, program: program)
    print(
      """

      \(destination) is paired as \(name). Add it to the `mesh` setting of the private nailgun.yaml here:

        mesh:
          hosts:
            - name: \(name)
              destination: \(destination)\(options.isEmpty ? "" : "\n          options: \(options)")

      """)
    if platform.os == "macos" {
      print("For the whole app there, sync the dotfiles to it, then run `mise run dot:nailgun:install`.")
    }
    return 0
  }

  /// Runs `pair` on `destination`, listening there, reads the code it shows, and joins it from here; returns the
  /// machine's name in the mesh.
  private static func pairRemote(_ destination: String, options: [String], program: String) throws -> String {
    let process = Process()
    guard let ssh = Shell.which("ssh") else {
      throw MeshFailure(description: "ssh not found")
    }
    process.executableURL = URL(fileURLWithPath: ssh)
    process.arguments = options + [destination, "~/bin/nailgun-core mesh pair"]
    let errors = Pipe()
    process.standardError = errors
    process.standardOutput = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    try process.run()
    defer {
      if process.isRunning {
        process.terminate()
      }
    }
    var buffer = ""
    var code: String?
    let reader = errors.fileHandleForReading
    while code == nil {
      let data = reader.availableData
      guard !data.isEmpty else {
        break
      }
      buffer += String(decoding: data, as: UTF8.self)
      code = pairingCode(in: buffer)
    }
    guard let code else {
      throw MeshFailure(description: "\(destination) showed no pairing code: \(buffer)")
    }
    let joined = try MeshPair().join(destination: destination, code: code, options: options)
    for key in [SSHHostKey(host: destination, options: options)] {
      try key.ensure(prompter: TerminalPrompter())
    }
    process.waitUntilExit()
    return joined.reply.name
  }
}

extension MeshCLI {
  /// Returns the code `pair` shows while listening, in what it printed so far (`Pairing code: K7QM-2XHD-9PWA`), nil
  /// before its line is whole.
  static func pairingCode(in text: String) -> String? {
    let marker = "Pairing code: "
    guard let start = text.range(of: marker)?.upperBound, let end = text[start...].firstIndex(of: "\n") else {
      return nil
    }
    return MeshPairing.normalized(String(text[start..<end]))
  }
}

extension MeshCLI {
  /// Prints the OS, the architecture and, on Linux, the version of glibc: from `ldd`, else from running libc itself,
  /// for a machine without `ldd` (e.g. a Synology NAS).
  static let probeCommand = """
    uname -s; uname -m; { ldd --version 2> /dev/null \\
      || for libc in /lib64/libc.so.6 /lib/*-linux-gnu/libc.so.6; do [ -x "$libc" ] && "$libc" && break; done; } \\
      | head -1; true
    """
}

extension MeshBinaries.Platform {
  /// Reads what `MeshCLI.probeCommand` printed on a machine, at `commit`; nil for another OS than macOS and Linux.
  init?(probe: String, commit: String) {
    let lines = probe.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    guard lines.count >= 2 else {
      return nil
    }
    let os: String
    switch lines[0] {
    case "Darwin": os = "macos"
    case "Linux": os = "linux"
    default: return nil
    }
    let glibc =
      os == "linux" && lines.count > 2
      ? lines[2].split(separator: " ").last.map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
      : nil
    self.init(pending: false, os: os, arch: lines[1], commit: commit, glibc: glibc)
  }
}
