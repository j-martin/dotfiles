# Snippet library

Snippets are expanded by `nailgun daemon` (`~/.nailgun`, Swift), running from `Nailgun.app`.
Its settings are under `snippets` in `~/.config/nailgun/nailgun.yaml`, whose `directories` lists the snippet directories loaded in order: this library, the generated snippets, then the private ones.
Snippets sharing a trigger or alias are all kept: typing it shows a menu at the text cursor listing them, `1`–`9` or a click expanding one, escape keeping the typed trigger.

The daemon reloads when a file changes: adding or editing a snippet needs no rebuild.
Run `mise run check` in `~/.nailgun` (or `nailgun snippets check`) to list the invalid snippets.

## Snippet files

Every `*.yaml` or `*.yml` file of a snippet directory is a group (`*.json` is still read, JSON being YAML too, but write YAML), either:

- a mapping with `name`, `aliases` (searched in the picker), `prefix`, `suffix` and `snippets`, e.g. `github.yaml`, or
- a list of snippets, named after the file in title case, e.g. `git-aliases.yaml` is `Git Aliases`.

Snippet fields, see `Snippet` in `~/.nailgun/Sources/NailgunCore/Snippets/Snippet.swift`:

- `text`, required.
  Placeholders: `{cursor}`, `{date:short}`, `{time:short}`, `{clipboard}`, `{clipboard:quote}` (the clipboard as a Markdown quote), `{clipboard:code}` (as a code block), `{clipboard:inline}` (as inline code, as is over several lines; both pasted as rich code, a plain space after it, in the apps of `snippets.richTextApps`, e.g. Gmail), `{clipboard:details}` (in a collapsible `<details>` block, its summary at the cursor), the same as the clipboard picker's ⌘M (`Markdown` in `NailgunCore/Text`), `{clipboard:link}` (the Markdown link of the clipboard, titled from the clipboard history's metadata of
  a copy of it, the latest knowing its title, like ⌘M in the clipboard picker, else `[{cursor}](clipboard)`), `{clipboard:N}` (the Nth latest text clip of the clipboard history, up to 20, e.g. `clips.yaml`'s `;c2`).
- `trigger`, typed between the group `prefix` and `suffix` to expand it, none for snippets only in the picker.
- `description`, the label in the picker, also the spoken word of the emojis in the dictation vocabulary (`snippets.vocabulary` in `nailgun.yaml`), replaced by the snippet's text.
- `aliases`, other triggers, `spoken`, other spoken words of the dictation vocabulary replaced by the text (e.g. `winking emoji` besides the `wink emoji` description), `prefix` and `suffix` overriding the group ones, `skipVocabulary`.
- `suffix` is a string, a list of strings, any of them ending the trigger, or `sentence`, any punctuation ending a word in a sentence.
  The one typed is added back after the text, except a whitespace one longer than a character.

Snippets are block mappings, never `{...}` flow mappings, with 2-space indents and their keys in the order `trigger`, `aliases`, `description`, `spoken`, `prefix`, `suffix`, `skipVocabulary`, `prompts`, `text`.
Multiline texts are `|-` literal blocks.
Quote values starting with a special character, e.g. `trigger: ':)'`.
Run `nailgun snippets fmt` (also run by `mise run dot:fmt` in `~`) after editing: it rewrites every snippet file in that style, commented-out snippets included, keeps the comments, and checks the snippets read back the same.
`nailgun snippets fmt --check` lists the files to format.

## Prompted snippets

The answers of `prompts` replace the `{{ name }}` placeholders of `text`.
Placeholders of no prompt are kept, e.g. `{{ .Values.x }}`, and so are all of them without `prompts`.
Each prompt is a picker, in order, taking the typed text and/or predefined `choices`, strings or `{ text, subText, value }`.
`strict: true` only accepts the choices.
Escape cancels and keeps the typed trigger.

The `value` of a choice is a template too, filled with the previous answers, so the choice of a format can hold the whole text.
Example, `github.yaml`:

```yaml
- trigger: pr
  description: Pull request link
  prompts:
    - name: repository
      label: 'Repository, owner/name'
    - name: format
      strict: true
      choices:
        - text: Markdown
          value: '[{{ repository }}](https://github.com/{{ repository }})'
        - text: URL
          value: 'https://github.com/{{ repository }}'
  text: '{{ format }}'
```

## File snippets

Long snippets are files in `<category>/`, next to `<category>.yaml`, which must exist even with an empty `snippets` list.
Any file type works, e.g. `code/hbash.sh`.
Files starting with `.` are ignored.

The header is a `#` comment holding a single-line YAML flow mapping with the snippet fields, except `text`.
Quote values with spaces or `,:[]{}#`:

```sh
# {trigger: hbashm, description: "Common bash (minimal)"}
```

- It is any line of the `#` comment block that starts the file, the first one holding `{...}`.
  This keeps the file valid, e.g. after a shebang (`#!`) or Python's coding line, which must come first.
- The header line is removed, everything else is the snippet `text`, including the shebang.
- The group `prefix` and `suffix` of `<category>.yaml` apply unless the header overrides them.

## Private and added snippets

Private snippets live in `~/.config/private/snippets/*.yaml`. ⌘S in the clipboard picker appends the highlighted clip, and the `snippets.addFromSelection` action the selected text (or the clipboard when nothing is selected), asking a description and an optional trigger (warning when other snippets already expand from it, empty for a snippet only in the picker), to `snippets.newSnippetsFile` of `~/.config/nailgun/nailgun.yaml`, another list file of its directory, or a new group's file.

The snippet pickers show whether a snippet is `Public` (this library) or `Private`, and ⌘P moves the highlighted snippet to the file of the same name in the other directory, created with the same group header when missing (see `SnippetMover`).
File snippets and generated snippets cannot be moved.

## Generated snippets

Generated snippets live outside the repository, in `~/.local/share/nailgun/snippets`: every `*.yaml` file there is a group, e.g. `name: GitHub - Coworkers` with `snippets: [{description: Jane Doe, text: jdoe}]`. nailgun's schedules module runs `nailgun snippets generate` every 12 hours, and on load when the directory has no YAML files.
Keep source discovery in Swift (`~/.nailgun/Sources/NailgunCore/Generator`); the schedule only passes the output directory.
When `gh` is logged in, the generator calls GitHub's API with its token, discovers all organizations of the user, and writes their repositories, teams, and coworker logins and work emails, deduplicating snippet texts.
No GitHub organization setting is needed.
When `gcloud` is installed, it also generates the GCP organizations, billing accounts, a file of projects per organization, and the regions and zones of Canada and the US.
