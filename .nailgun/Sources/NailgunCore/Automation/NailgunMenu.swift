/// An entry of a menu bar layout, see `NailgunMenu.layout`.
public indirect enum MenuEntry: Equatable, Sendable {
  /// Runs the named action of `hotkeys.yaml`'s actions, its hotkey shown beside its title.
  case action(String, name: String)
  /// An item the daemon makes itself, by this id, e.g. a toggle with its state or a command run in the background.
  case item(String)
  case submenu(String, [MenuEntry])
  case separator
}

/// The menu bar's layout of the `nailgun` CLI's groups, one submenu per group in the CLI's order (`NailgunCLI.tree`),
/// before Spaces (`SpaceMenu`), Open, Daemon and Mesh (`meshEntries`), as the CLI's `mesh` group comes after `daemon`.
public enum NailgunMenu {
  /// The submenus of the CLI groups.
  public static let layout: [MenuEntry] = [
    .submenu("Apps", [.action("Home Automation…", name: "home.pick")]),
    .submenu(
      "Media",
      [
        .action("Show the Media Sessions", name: "media.sessions"),
        .action("Pause Every Player Here", name: "media.pauseHere"),
        .action("Resume Here", name: "media.resumeHere"),
        .separator,
        .action("Pause Every Player Everywhere", name: "media.pauseAll"),
        .action("Resume on the Machine That Paused Last", name: "media.resume"),
        .separator,
        .action("Favorite Current Song", name: "media.favorite"),
        .item("media.agentFocusPause"),
        .item("media.lockPause"),
      ]),
    .submenu(
      "Snippets",
      [
        .action("Pick Snippet…", name: "snippets.pick"),
        .action("Pick Emoji…", name: "snippets.pickEmoji"),
        .action("Add a Snippet From the Selection…", name: "snippets.addFromSelection"),
        .separator,
        .item("snippets.pauseExpansion"),
      ]),
    .submenu(
      "Reminders",
      [
        .action("Add a Reminder…", name: "reminders.add"),
        .action("Add the Browser's Page as a Reminder…", name: "reminders.addPage"),
        .action("Tag the Reminders With Their #Words", name: "reminders.tags"),
      ]),
    .submenu(
      "Todo",
      [.action("Add a Dotfiles Todo…", name: "reminders.addTodo"), .item("todo.installReminderImages")]),
    .submenu("Sync", [.action("Sync Reminders and Spaces", name: "schedules.syncAll")]),
    .submenu(
      "Clipboard",
      [
        .action("Clipboard History…", name: "clipboard.pick"),
        .action("Scan Clipboard for Secrets…", name: "clipboard.scan"),
        .action("Convert Clipboard to CSV", name: "clipboard.toCSV"),
        .action("Convert Clipboard to Markdown", name: "clipboard.toMarkdown"),
        .separator,
        .item("clipboard.pauseRecording"),
        .item("clipboard.copySelections"),
      ]),
    .submenu(
      "Dictation",
      [
        .action("Confirm the Last Dictation Was Right", name: "dictation.confirmLast"),
        .action("Correct Last Dictation…", name: "dictation.correctLast"),
        .action("Dictations…", name: "dictation.pick"),
        .action("Vocabulary…", name: "dictation.vocabulary"),
        .action("Options…", name: "dictation.options"),
        .action("Show the Input Device", name: "dictation.input"),
        .separator,
        .item("dictation.fineTune"),
        .item("dictation.import"),
      ]),
    .submenu(
      "Utils",
      [
        .action("Run Job…", name: "jobs.pick"), .action("Check Secure Input", name: "secureInput"),
        .action("Lock the Screen", name: "screen.lock"),
        .action("List the App Intents", name: "appIntents.list"),
        .item("utils.machine"),
        .submenu(
          "Secrets",
          [
            .action("List the Keychain Secrets Linked to 1Password", name: "secrets.list"),
            .action("Copy a Keychain Secret to 1Password…", name: "secrets.to-1password"),
            .action("Copy a 1Password Secret to the Keychain…", name: "secrets.to-keychain"),
            .action("Store a File as a Secret, Then Shred It…", name: "secrets.store-file"),
          ]),
        .action("Replace the SSH Keys, Their Passphrases in the Keychain…", name: "ssh.rotate"),
      ]
    ),
  ]

  /// The Mesh submenu, after Daemon, shown only once the mesh has hosts.
  public static let mesh = MenuEntry.submenu(
    "Mesh",
    [
      .action("Mesh Status", name: "mesh.status"), .action("Reconnect the Mesh", name: "mesh.reconnect"),
      .action("Pull the Dotfiles on the Other Machines", name: "mesh.syncOthers"),
      .action("Share the Private Settings With the Machines of the Same Kind…", name: "mesh.private"),
      .action("Add or Remove Machines in Herdr…", name: "mesh.herdr"),
      .action("Open a Shell on Another Machine…", name: "mesh.ssh"),
      .action("Pair a Machine or the iOS App…", name: "mesh.pair"),
      .action("Pair With a Machine of the Mesh…", name: "mesh.pairWith"),
      .action("Start the Mesh Here", name: "mesh.start"), .action("Stop the Mesh Here", name: "mesh.stop"),
      .separator,
      .action("Place a Mac Beside This One…", name: "mesh.input.place"),
      .action("Share the Keyboard and Mouse", name: "mesh.input.on"),
      .action("Stop Sharing the Keyboard and Mouse", name: "mesh.input.off"),
      .action("Paste the Other Mac's Clipboard", name: "mesh.clipboard.pull"),
      .separator,
      .action("Lock Every Mac", name: "screen.lockEverywhere"),
    ])

  /// Returns the entries after the Daemon submenu: the Mesh submenu once `meshHosts`, a machine with no host to link to
  /// having no use for it.
  public static func meshEntries(meshHosts: Bool) -> [MenuEntry] {
    return meshHosts ? [mesh] : []
  }

  /// Returns the action names `entries` run, in order.
  public static func actionNames(_ entries: [MenuEntry] = layout) -> [String] {
    return entries.flatMap { entry -> [String] in
      switch entry {
      case .action(_, let name): return [name]
      case .submenu(_, let children): return actionNames(children)
      case .item, .separator: return []
      }
    }
  }

  /// Returns the ids of the items `entries` asks the daemon for, in order.
  public static func itemIds(_ entries: [MenuEntry] = layout) -> [String] {
    return entries.flatMap { entry -> [String] in
      switch entry {
      case .item(let id): return [id]
      case .submenu(_, let children): return itemIds(children)
      case .action, .separator: return []
      }
    }
  }
}
