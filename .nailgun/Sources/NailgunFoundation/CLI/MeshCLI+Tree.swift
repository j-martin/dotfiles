import Foundation

extension MeshCLI {
  /// The `mesh` commands, their aliases, summaries and `--help`, as `space`'s (`SpaceCLI.commandTree`).
  public static let commandTree = CommandTree(
    nodes: [
      .init(
        name: "status", aliases: ["st"],
        summary: "Print everything known of the machines of the mesh, as YAML",
        detail: """
          [--output|-o json|yaml] [--short] [--watch]

          Print, as YAML (JSON with --json), each machine of the mesh, this one and the hosts of the setting: up or
          down and why, its links, its ssh destinations, the addresses it told, how it is reached through its tunnel
          open here, its Herdr state, its OS, architecture and nailgun commit, whether a rebuild is pending there, and
          the events it handles; then the sshr tunnels open here. --short prints the links, hosts down and tunnels in
          a few lines instead; --watch prints those again every 500 ms on a cleared screen (a JSON line each change
          with --json), until ⌃C.
          """, passThrough: true),
      .init(
        name: "list", aliases: ["ls", "l"], summary: "List the machines of the mesh and their links",
        detail: """


          List the machines of the mesh, this one marked, each with its links, then the hosts down.
          """, passThrough: true),
      .init(
        name: "list-event-types", aliases: ["events", "ev"],
        summary: "List the events the machines handle, then each machine's values, e.g. its jobs",
        detail: """


          List the events the machines handle in a table, at once: each one's scope (`global`, or `per machine` when
          it takes a value each machine lists), arguments, machines and summary; then a table of the values each
          machine lists as it answers, e.g. its jobs for jobs.run, its scenes, audio devices or agents.
          """, passThrough: true),
      .init(
        name: "rsync", aliases: ["rs"], summary: "Copy files between the machines of the mesh with rsync",
        detail: """
          [rsync options...] <source>... <destination>

          Run rsync, each `<machine>:<path>` of a machine of the mesh reached as `<machine>.mesh` (see `ssh`), even
          one behind a reverse tunnel on another machine, e.g. `rsync -av pi:~/notes/ ./notes/`.
          """, passThrough: true),
      .init(
        name: "rsync-live", aliases: ["rl"],
        summary: "Keep this repository synced to a machine of the mesh, restarting a command there on each change",
        detail: """
          [--dry-run|-n] [--directory|-d <path>] <machine> [--] <command...>

          Edit here, run there: copy the repository holding the current directory (the directory itself outside one)
          to <machine>, in ~/src/mesh-rsync-live/<name> (or --directory), with rsync over the mesh: the files git does not
          ignore, .git left out, those gone here deleted there, every change put in place together once all arrived
          (--delay-updates). Then run <command> there, in the same subdirectory, through a login shell, and on each
          change here (FSEvents on macOS, polling elsewhere) sync again and restart it, until ⌃C; --dry-run tells what
          would be copied and run. e.g. `mesh rsync-live a-pve -- swift test`.
          """, passThrough: true),
      .init(
        name: "private", aliases: ["pv"], summary: "Share ~/.config/private with the machines of the same kind",
        detail: """
          [--dry-run] [<machine>...]

          Sync ~/.config/private with the machines of the mesh (every one without <machine>) whose machineEnv is this
          machine's, work with work and personal with personal, the others skipped: both ways with rsync --update,
          the newer copy of each file winning, nothing deleted. The rsync patterns of its .mesh-sync-ignore stay on
          each machine, and so do the parts of a file marked by comments: the line after `mesh-private: skip-next`,
          the lines between `mesh-private: skip-begin` and `mesh-private: skip-end` (any comment syntax, e.g.
          `# mesh-private: skip-next`). --dry-run tells what would change.
          """),
      .init(
        name: "herdr", aliases: ["hd"], summary: "Add machines of the mesh to Herdr or remove them",
        detail: """
          [names...]

          Add machines to Herdr or remove them (their terminals keep running there), picked among those added, those
          removed here and the machines of the mesh whose tunnel opens here (`hc machine add <user>@localhost:<port>
          --name <machine>`), ⌃D deleting the highlighted one, no longer kept (the node adds the machines of the mesh
          whose tunnel opens here by itself, even one removed); the unreachable ones removed first.
          """, passThrough: true),
      .init(
        name: "send", aliases: ["s"], summary: "Send an event to every machine, or to one",
        detail: """
          [--machine|-m <machine>] <event> [args...]

          Send an event to every machine, this one included, e.g. media.pause; with --machine, only to that machine
          (its name, or a part matching only it), e.g. `send --machine mac screen.lock`.
          """, passThrough: true),
      .init(
        name: "sync", aliases: ["sy"], summary: "Sync the dotfiles here, then on each other machine",
        detail: """
          [--others] [git sync options]

          Sync the dotfiles here (`daemon sync`, unless --others), then on each other machine in turn, its output
          shown and its questions asked here, again until no machine pushed after another synced (3 rounds at most);
          a machine that pulled nailgun changes then installs a build made here (its Mac app signed again with its
          own identity) rather than building it, else rebuilds.
          """, passThrough: true),
      .init(
        name: "pair", aliases: ["p"], summary: "Pair with another machine, or the iOS app, without passwords",
        detail: """
          [<destination> <code> [ssh options...] | --machine|-m <machine>]

          Pair with another machine, or the iOS app, without passwords: alone, listen on port \(MeshPairing.port) for
          \(MeshPairing.listenSeconds / 60) min and show a one-time code, and a QR code the iOS app scans; with a
          destination and that code, on the other machine, give it the key reaching it, trust its ssh host keys and
          let its user come back. With --machine, a machine already in the mesh, even behind its tunnels: ask it
          over the mesh, and once its user confirms there (within \(MeshPairInvite.confirmSeconds) s), exchange the
          keys over the mesh, then add it to the mesh hosts at its first address answering ssh.
          """, passThrough: true),
      .init(
        name: "bootstrap", aliases: ["bs"], summary: "Put a new machine in the mesh over ssh alone",
        detail: """
          <destination> [ssh options...]

          Put a new machine in the mesh over ssh alone: install nailgun-core there, built here for its OS and
          architecture (Linux in Docker), pair with it, then print the host to add to the mesh setting.
          """, passThrough: true),
      .init(
        name: "name", aliases: ["nm"], summary: "Print or set this machine's name in the mesh",
        detail: """
          [<name>]

          Print this machine's name in the mesh, or make <name> its name: kept in the mesh-name document, unless the
          mesh.name setting names it. `mesh bootstrap` renames a new machine so when another machine of the mesh has
          its name.
          """),
      .init(
        name: "input", aliases: ["in"], summary: "Share the keyboard and mouse with the Macs beside this one",
        detail: """
          [on|off|place [<machine> <side>]]

          Share the keyboard and mouse with the Macs beside this one: pushing the pointer against the edge a Mac sits
          beyond lends it the keyboard and mouse, until the pointer comes back, it is used there, or ⌃⌥⇧⎋; `place`
          puts a Mac beyond an edge (left, right, top, bottom, or none to take it away), picked in nailgun without
          arguments, and tells it to put this one across, winning over the `\(MeshInputSettings.settingKey)`
          setting's `neighbors`; on by default, `off` until `on`, kept across restarts; alone, print how it is (the
          full nailgun only).
          """, passThrough: true),
      .init(
        name: "ssh", aliases: ["sh"], summary: "Open a shell on another machine of the mesh",
        detail: """
          [<machine> [command...]]

          Open a shell on another machine of the mesh, picked without one, or run the command there: through its
          tunnel open here when its node has one (its link's reverse port, ssh jm@127.0.0.1 -p <port>), else, for a
          host of the setting, through its destination with the key of the mesh, else as <machine>.mesh, the alias
          the node writes in ~/.local/share/nailgun/mesh-ssh-config (included by ~/.ssh/config), jumping through the
          machine its tunnel opens on.
          """, passThrough: true),
      .init(
        name: "clipboard", aliases: ["cb"], summary: "Paste the clipboard of the Mac last shared with",
        detail: """


          Paste here the clipboard of the Mac the keyboard and mouse were last shared with, asking first between a
          work and a personal Mac (the full nailgun only).
          """, passThrough: true),
      .init(
        name: "start", aliases: ["on"], summary: "Start this machine's node, and keep it running",
        detail: """


          Start this machine's node, and keep it running from now on, as it does by default.
          """, passThrough: true),
      .init(
        name: "stop", aliases: ["off"], summary: "Stop this machine's node until `start`",
        detail: """


          Stop this machine's node, its links and tunnels, until `start`: a restart of the daemon or the machine
          keeps it stopped.
          """, passThrough: true),
      .init(
        name: "serve", aliases: ["sv"],
        summary: "Bridge stdin and stdout to this machine's node: what ssh runs for another node",
        detail: "\n\nBridge stdin and stdout to this machine's node: what ssh runs for another node.", passThrough: true
      ),
      .init(
        name: "run", aliases: ["daemon", "rn"], summary: "Run this machine's node, where nailgun's daemon does not",
        detail: """


          Run this machine's node, where nailgun's daemon does not (e.g. on Linux): it answers `sync` only.
          """, passThrough: true),
    ],
    footer: """
      The hosts are the `mesh` setting of the private nailgun.yaml: `name` (this machine's, its short host name by
      default) and `hosts`, each `name` (that machine's), `destination` (its ssh destination, `name` by default; a
      list of its host names or addresses tried in turn while the link fails), `options` (more ssh options), `command`
      (`\(MeshSettings.Host.defaultCommand)` by default) and `reversePort` (the port the link opens there for the way
      back here); and `sshPort`, where the reverse ports lead: the node's own ssh server, on
      127.0.0.1:\(MeshSSHD.defaultPort) by default (keys of ~/.ssh/authorized_keys only, no Remote Login needed), the
      system's with 22. Pair with each host once, no password needed: `pair` there, then `pair <destination> <code>`
      here.

      Run `<command> --help` for details on a command.
      """)
}
