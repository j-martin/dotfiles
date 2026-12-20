import Foundation

/// What `space intake` (`space from` before) and `space handoff` run: an agent in its own directory of the `intake` space
/// reading a request (a Slack thread, a URL or text), then making its ticket and its space, and the agent it hands the
/// work to in that space.
public enum SpaceIntake {
  /// The directory name of the undated space holding the intake agents, each in its own directory.
  public static let space = "intake"
  /// The name of the tab of the agent reading the request.
  public static let tabName = "intake"
  /// How the intake agent searches a clone: on `origin/HEAD` freshly fetched, never its checkout, which may be on an old
  /// or unrelated branch.
  static let searching =
    "Search each clone as it is on `origin/HEAD`, never its checkout (it may be on an old or unrelated branch): "
    + "`git -C <clone> fetch origin`, then `git -C <clone> grep <pattern> origin/HEAD` and "
    + "`git -C <clone> log origin/HEAD`."
  /// Returns how an agent finds the Slack threads about the tickets and PRs of a space and adds them to it as
  /// contexts, `command` being how it runs `space` and `space` the `--space` argument naming the space.
  public static func relatedThreads(command: String, space: String) -> String {
    return "Search Slack (the Slack MCP, `slack_search_public_and_private`) for each ticket key and each PR (its URL "
      + "and `<repository>#<number>`) for the threads discussing them; add each one not already a context of the space, "
      + "with a few words on why it matters: `\(command) contexts add <thread url> --note \"<why>\" --space \(space)`."
  }
  /// The first prompt of the agent `space handoff` starts.
  public static let handoffPrompt = "Read the Handoff in NOTES.md and do the work, following AGENTS.md"

  /// Returns the origin of `input`: the input itself when it is a single URL, nil for text.
  public static func origin(of input: String) -> String? {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.contains("://"), !trimmed.contains(where: \.isWhitespace),
      let url = URL(string: trimmed), url.scheme != nil, url.host != nil
    else {
      return nil
    }
    return trimmed
  }

  /// Returns the directory of the intake agent of `input` in the `intake` space, started at `date`:
  /// `<YYYYMMDD-HHmmss>-<slug>`, the slug of the text's first words, of a URL's host and last path part, else
  /// `request`.
  public static func directory(input: String?, date: Date, timeZone: TimeZone = .current) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    let trimmed = input?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var words = trimmed
    if let origin = origin(of: trimmed), let url = URL(string: origin) {
      words = (url.host?.split(separator: ".").first.map(String.init) ?? "") + " " + url.lastPathComponent
    }
    let slug = Slug.make(words, maxLength: 40)
    return formatter.string(from: date) + "-" + (slug.isEmpty ? "request" : slug)
  }

  /// Returns the brief of the agent reading the request `input`, quoted verbatim, with the `details` the user added,
  /// `command` being how it runs `space` (e.g. `nailgun space`). Without `input` (nil or blank), the agent first asks
  /// the user to write the request.
  /// Returns the Jira ticket the input is, its key or its URL (`…/browse/PLT-1`), nil for another input.
  public static func ticket(of input: String?) -> String? {
    let typed = SpaceName.typed(input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return typed.wholeMatch(of: /[A-Z][A-Z0-9]+-[0-9]+/) != nil ? typed : nil
  }

  /// Returns the agent `space create intake` and `space agents handoff` run: `preferred` (`$AGENT`) when it is one of
  /// `SpaceRun.agents`, else `opencode`.
  public static func agent(preferred: String?) -> String {
    return preferred.flatMap { SpaceRun.agents.contains($0) ? $0 : nil } ?? "opencode"
  }

  /// Returns the brief of the agent reading the request `input`, quoted verbatim, with the `details` the user added,
  /// `command` being how it runs `space` (e.g. `nailgun space`), and optional private `instructions` (from
  /// `spaces.intakeInstructions` in `~/.config/private/nailgun.yaml`) appended at the end. When `personal` is true,
  /// Jira and Slack steps are omitted. Without `input` (nil or blank), the agent first asks the user to write the
  /// request.
  public static func brief(
    input: String?, details: String? = nil, command: String, instructions: String? = nil, personal: Bool = false
  ) -> String {
    let trimmed = input?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if personal {
      return personalBrief(input: trimmed, details: details, command: command, instructions: instructions)
    }
    if let ticket = ticket(of: trimmed) {
      return ticketBrief(ticket, input: trimmed, details: details, command: command, instructions: instructions)
    }
    let urlReading =
      "A Slack URL: read the whole thread with the Slack MCP (`slack_read_thread`); the user's latest message in it "
      + "weighs most, it says what they want. Another URL: read it through its MCP (Atlassian for Jira and "
      + "Confluence, Granola, Google Drive or Docs, `gh` for GitHub), and ask for it when it is unavailable."
    let inputSection: String
    let reading: String
    let originOption: String
    let originLink: String
    if trimmed.isEmpty {
      inputSection = """
        No input was given: first ask the user to write the request (a Slack URL, a URL, or text of any length), \
        then STOP and wait. Their answer is the input.
        """
      reading = "Text is the request itself. " + urlReading
      originOption = "[ --origin <url>]"
      originLink = "and the origin link when there is one"
    } else {
      let origin = origin(of: trimmed)
      inputSection = "````\n\(trimmed)\n````"
      reading = origin == nil ? "The input is text: it is the request itself." : urlReading
      originOption = origin.map { " --origin \($0)" } ?? ""
      originLink = origin.map { "and the origin link (\($0))" } ?? "and that the work came from text, without origin"
    }
    let added = details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let detailsSection =
      added.isEmpty
      ? ""
      : "\n\n## Details\n\nWhat the user added about the request; it weighs most when it differs:\n\n````\n\(added)\n````"

    let originNote =
      trimmed.isEmpty ? " Pass `--origin <url>` only when the request is a single URL." : ""
    return """
      # Start work from a request

      You start a new piece of work from the request below, run by `\(command) create intake` in your own directory of the \
      `intake` space (`~/src/spaces/intake`), where you may keep notes. Your job ends once the work has its ticket and \
      its space: another agent does the work there. Do not change any code yourself.

      ## Input

      \(inputSection)\(detailsSection)

      ## Steps

      1. Read the input. \(reading)
      2. Find the repositories involved: search the clones in `~/src` for what the input names, and the repositories the input \
      mentions. \(searching) Propose the repositories (`org/repository`), one line each saying why, then STOP and wait for the \
      user to confirm or change them.
      3. Draft a ticket following any additional instructions below. Show the draft (title, type, description, \
      acceptance criteria), then STOP and wait for the user's OK before creating it. Create it once approved and give \
      its key.
      4. Create the space: `\(command) create <TICKET> --repository <org/repository>...\(originOption) --no-show`, one `--repository` per \
      confirmed repository.\(originNote) It prints the space's path.
      5. Find the related Slack threads, the origin aside: \(relatedThreads(command: command, space: "<space path>"))
      6. Write a `## Handoff` section in the new space's `NOTES.md` (create the file when missing) for the agent that \
      will do the work, standing on its own: the goal, what to do, the repositories and what changes in each, the \
      acceptance criteria, the open questions, the related threads found, \(originLink).
      7. Hand off: `\(command) agents handoff <space path> --close-caller` starts that agent in the new space and closes this \
      terminal, so it is your last action: sum up what you did in a few lines before running it.
      """ + extraInstructions(instructions)
  }

  /// Returns the personal-machine brief (no Jira or Slack): scope the request, propose repositories and a space name,
  /// create the space, write `NOTES.md`'s `## Handoff`, and hand off.
  private static func personalBrief(
    input trimmed: String, details: String?, command: String, instructions: String?
  ) -> String {
    let urlReading =
      "A URL: read it through `gh` for GitHub (issues, PRs, repositories) or fetch the page, and ask for it when it "
      + "is unavailable."
    let inputSection: String
    let reading: String
    let originOption: String
    let originLink: String
    if trimmed.isEmpty {
      inputSection = """
        No input was given: first ask the user to write the request (a URL or text of any length), \
        then STOP and wait. Their answer is the input.
        """
      reading = "Text is the request itself. " + urlReading
      originOption = "[ --origin <url>]"
      originLink = "and the origin link when there is one"
    } else {
      let origin = origin(of: trimmed)
      inputSection = "````\n\(trimmed)\n````"
      reading = origin == nil ? "The input is text: it is the request itself." : urlReading
      originOption = origin.map { " --origin \($0)" } ?? ""
      originLink = origin.map { "and the origin link (\($0))" } ?? "and that the work came from text, without origin"
    }
    let added = details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let detailsSection =
      added.isEmpty
      ? ""
      : "\n\n## Details\n\nWhat the user added about the request; it weighs most when it differs:\n\n````\n\(added)\n````"
    let originNote =
      trimmed.isEmpty ? " Pass `--origin <url>` only when the request is a single URL." : ""
    return """
      # Start work from a request

      You start a new piece of work from the request below, run by `\(command) create intake` in your own directory of the \
      `intake` space (`~/src/spaces/intake`), where you may keep notes. Your job ends once the work has its space: \
      another agent does the work there. Do not change any code yourself.

      ## Input

      \(inputSection)\(detailsSection)

      ## Steps

      1. Read the input. \(reading)
      2. Find the repositories involved: search the clones in `~/src` for what the input names, and the repositories the \
      input mentions. \(searching) Propose the repositories (`org/repository`, or none when no repository is needed) and \
      a short space name (`<slug>`), one line per repository saying why, then STOP and wait for the user to confirm or \
      change them.
      3. Create the space: `\(command) create <slug> --repository <org/repository>...\(originOption) --no-show` (or \
      `--no-repositories` when no repository is needed), one `--repository` per confirmed repository.\(originNote) It \
      prints the space's path.
      4. Write a `## Handoff` section in the new space's `NOTES.md` (create the file when missing) for the agent that \
      will do the work, standing on its own: the goal, what to do, the repositories and what changes in each, the \
      acceptance criteria, the open questions, \(originLink).
      5. Hand off: `\(command) agents handoff <space path> --close-caller` starts that agent in the new space and closes \
      this terminal, so it is your last action: sum up what you did in a few lines before running it.
      """ + extraInstructions(instructions)
  }

  /// Returns the brief of an intake of the Jira `ticket`: no ticket to draft, the space started on it once its repositories
  /// are confirmed, with optional private `instructions` appended.
  static func ticketBrief(
    _ ticket: String, input: String, details: String?, command: String, instructions: String? = nil
  ) -> String {
    let added = details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let detailsSection =
      added.isEmpty
      ? ""
      : "\n\n## Details\n\nWhat the user added about the ticket; it weighs most when it differs:\n\n````\n\(added)\n````"
    return """
      # Start work from a ticket

      You start a new piece of work from the Jira ticket \(ticket), run by `\(command) create intake` in your own directory of \
      the `intake` space (`~/src/spaces/intake`), where you may keep notes. The ticket exists: do not draft or create \
      one. Your job ends once the work has its space: another agent does the work there. Do not change any code \
      yourself.

      ## Input

      ````
      \(input)
      ````\(detailsSection)

      ## Steps

      1. Read \(ticket) with the Atlassian MCP (`getJiraIssue`, its description, comments and links), and the Slack \
      thread it links when it has one (Slack MCP, `slack_read_thread`).
      2. Find the repositories involved: search the clones in `~/src` for what the ticket names, and the repositories it mentions. \
      \(searching) Propose the repositories (`org/repository`), one line each saying why, then STOP and wait for the user to \
      confirm or change them.
      3. Create the space: `\(command) create \(ticket)-<short-title-slug> --type <type> --repository <org/repository>... \
      [--origin <slack thread url>] --no-show`, one `--repository` per confirmed repository, `--origin` only when the \
      ticket links a Slack thread. It prints the space's path.
      4. Find the related Slack threads, the one it links aside: \(relatedThreads(command: command, space: "<space path>"))
      5. Write a `## Handoff` section in the new space's `NOTES.md` (create the file when missing) for the agent that \
      will do the work, standing on its own: the goal, what to do, the repositories and what changes in each, the \
      acceptance criteria, the open questions, the related threads found, and the ticket.
      6. Hand off: `\(command) agents handoff <space path> --close-caller` starts that agent in the new space and closes this \
      terminal, so it is your last action: sum up what you did in a few lines before running it.
      """ + extraInstructions(instructions)
  }

  /// Returns the `## Additional instructions` section when `instructions` is non-empty, else `""`.
  private static func extraInstructions(_ instructions: String?) -> String {
    let trimmed = instructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !trimmed.isEmpty else {
      return ""
    }
    return "\n\n## Additional instructions\n\n\(trimmed)"
  }

  /// Returns the program of the `intake` tab: an interactive zsh starting `agent` (`$AGENT`, else `opencode`) here on
  /// `brief` (`_agent_run`, no agent picked nor prompt edited), then a zsh. The brief is an argument, never parsed as
  /// shell.
  public static func program(brief: String, agent: String = "opencode") -> [String] {
    if agent == "claude" {
      return [
        "env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "AGENT=claude", "__AGENT_PERMISSION_MODE=auto", "zsh", "-i",
        "-c", #"__agent_claude_trust_dirs "$PWD"; _agent_run claude "$1"; unset __AGENT_RUN_HERE; exec zsh -i"#, "zsh",
        brief,
      ]
    }
    return [
      "env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "AGENT=\(agent)", "zsh", "-i", "-c",
      "_agent_run \(agent) \"$1\"; unset __AGENT_RUN_HERE; exec zsh -i", "zsh", brief,
    ]
  }

  /// Returns the program of the tab `space agents handoff` opens at a space's root: an interactive zsh starting
  /// `agent` (`$AGENT`, else `opencode`) there with the space's context (`__space_agent_start`, as `msg` does) on
  /// `handoffPrompt`, then a zsh. Claude sessions are also named `name`.
  public static func handoffProgram(name: String, agent: String = "opencode") -> [String] {
    if agent == "claude" {
      return [
        "env", "__HOME_SYNC_QUIET=1", "AGENT=claude", "zsh", "-i", "-c",
        #"__space_agent_start claude here "$1" --name "$2"; exec zsh -i"#, "zsh", handoffPrompt, name,
      ]
    }
    return [
      "env", "__HOME_SYNC_QUIET=1", "AGENT=\(agent)", "zsh", "-i", "-c",
      "__space_agent_start \(agent) here \"$1\"; exec zsh -i", "zsh", handoffPrompt,
    ]
  }
}
