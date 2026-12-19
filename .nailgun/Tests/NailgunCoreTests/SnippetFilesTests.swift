import Foundation
import Testing

@testable import NailgunCore

@Suite struct PromptTests {
  @Test func rowsOfferTheTypedTextAfterTheMatchingChoices() {
    let prompt = SnippetPrompt(
      name: "repository", choices: [SnippetChoice(text: "nailgun"), SnippetChoice(text: "dotfiles")])
    #expect(SnippetPrompts.rows(prompt, query: "nail").map(\.text) == ["nailgun", "nail"])
  }

  @Test func rowsDoNotOfferTheTypedTextWhenAChoiceIsExactlyIt() {
    let prompt = SnippetPrompt(name: "repository", choices: [SnippetChoice(text: "dotfiles")])
    #expect(SnippetPrompts.rows(prompt, query: "dotfiles").map(\.text) == ["dotfiles"])
  }

  @Test func rowsOfAStrictPromptOnlyOfferChoices() {
    let prompt = SnippetPrompt(name: "format", choices: [SnippetChoice(text: "URL")], strict: true)
    #expect(SnippetPrompts.rows(prompt, query: "x").isEmpty)
  }

  @Test func rowsOfAPromptWithoutChoicesOfferTheTypedTextEvenEmpty() {
    #expect(SnippetPrompts.rows(SnippetPrompt(name: "number"), query: "").map(\.text) == [""])
  }

  @Test func fillReplacesThePlaceholdersAndKeepsUnknownOnes() {
    #expect(
      SnippetPrompts.fill(
        "{{ repository }}#{{number}} {{ .Values.x }} {{ other }}", values: ["repository": "a/b", "number": "1"])
        == "a/b#1 {{ .Values.x }} {{ other }}")
  }

  @Test func textKeepsThePlaceholdersOfASnippetWithoutPrompts() {
    #expect(
      SnippetPrompts.text(of: Snippet(text: "{{ repository }}"), values: ["repository": "x"]) == "{{ repository }}")
  }

  @Test func answerFillsAChoiceTemplateWithThePreviousAnswers() {
    let choice = SnippetChoice(text: "URL", value: "https://github.com/{{ repository }}/pull/{{ number }}")
    #expect(
      SnippetPrompts.answer(choice, values: ["repository": "a/b", "number": "3"]) == "https://github.com/a/b/pull/3")
  }

  @Test func placeholderCountsThePrompts() {
    let prompt = SnippetPrompt(name: "repository", label: "Repository")
    #expect(SnippetPrompts.placeholder(prompt, index: 1, count: 2) == "Repository (1/2)")
    #expect(SnippetPrompts.placeholder(prompt, index: 1, count: 1) == "Repository")
  }
}

@Suite struct LoaderTests {
  @Test func parsesAGroup() throws {
    let yaml = """
      name: GitHub
      aliases: [gh]
      prefix: gh
      suffix: sentence
      snippets:
        - {trigger: lgtm, text: Looks good, suffix: [" ", "."]}
        - text: |-
            a
            b
      """
    let (group, errors) = try SnippetLoader.parse(yaml, source: "github.yaml")
    #expect(errors.isEmpty)
    #expect(
      group.name == "GitHub" && group.aliases == ["gh"] && group.prefix == "gh" && group.suffix == .one("sentence"))
    #expect(
      group.snippets == [
        Snippet(trigger: "lgtm", text: "Looks good", suffix: .any([" ", "."])), Snippet(text: "a\nb"),
      ])
  }

  @Test func namesAListAfterItsFile() throws {
    let (group, _) = try SnippetLoader.parse("- {text: a}", source: "/x/github-coworkers.yaml")
    #expect(group.name == "Github Coworkers")
  }

  @Test func readsGeneratedJson() throws {
    let (group, errors) = try SnippetLoader.parse(
      #"{"name": "Email", "snippets": [{"description": "A", "text": "a@b.c"}]}"#, source: "e.json")
    #expect(errors.isEmpty && group.name == "Email" && group.snippets == [Snippet(text: "a@b.c", description: "A")])
  }

  @Test func reportsInvalidSnippetsAndKeepsTheValidOnes() throws {
    let (group, errors) = try SnippetLoader.parse(
      "- {text: a}\n- {description: no text}\n- {text: ''}\n", source: "s.yaml")
    #expect(group.snippets.map(\.text) == ["a"])
    #expect(errors.count == 2)
  }

  @Test func reportsContentThatIsNeitherAGroupNorAList() throws {
    #expect(try SnippetLoader.parse("just text", source: "s.yaml").1.count == 1)
  }

  @Test func loadsDirectoriesInOrderWithFileSnippets() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root + "/code", withIntermediateDirectories: true)
    try "name: Code\nsnippets: []\n".write(toFile: root + "/code.yaml", atomically: true, encoding: .utf8)
    try "#!/bin/sh\n# {\"trigger\":\"hsh\"}\necho\n".write(
      toFile: root + "/code/a.sh", atomically: true, encoding: .utf8)
    try "- {text: b}\n".write(toFile: root + "/b.yml", atomically: true, encoding: .utf8)
    try "ignored".write(toFile: root + "/notes.txt", atomically: true, encoding: .utf8)
    let loaded = SnippetLoader.load(directories: [root, root + "/missing"])
    #expect(loaded.errors.isEmpty)
    #expect(loaded.groups.map(\.name) == ["B", "Code"])
    #expect(
      loaded.groups[1].snippets == [Snippet(trigger: "hsh", text: "#!/bin/sh\necho\n", source: root + "/code/a.sh")])
    #expect(loaded.groups[0].snippets.map(\.sourceIndex) == [0])
  }
}

@Suite struct WriterTests {
  private let tricky = [
    "plain text", "yes", "123", "a: b", "# not a comment", "it's \"quoted\"", "trailing ", " leading",
    "multi\nline", "multi\nline\n", "two\nnewlines\n\n", "\nstarts with a newline", "tab\there", "emoji 🙂",
    "{cursor}", "back\\slash", "[brackets], {braces}", "line with trailing \nspace", "  indented\nblock", "",
  ]

  @Test func listDocumentRoundTripsTrickyTexts() throws {
    let snippets = tricky.filter { !$0.isEmpty }.map { Snippet(trigger: $0, text: $0, description: $0) }
    let yaml = try SnippetWriter.listDocument(snippets)
    #expect(try SnippetLoader.parse(yaml, source: "x.yaml").0.snippets == snippets)
  }

  @Test func keepsEmojisAsTyped() throws {
    #expect(try SnippetWriter.listDocument([Snippet(text: "🙂")]).contains("🙂"))
  }

  @Test func writesLongSingleLineSnippetsAsFoldedMultilineYAMLAndRoundTrips() throws {
    let long =
      "@Claude create new PLT tickets per item above. Set the `classification` field to N/A (does not affect "
      + "production). Link this thread in the description and define acceptance criteria."
    let yaml = try SnippetWriter.listDocument([Snippet(text: long, description: "Jira")])
    #expect(yaml.contains("text: >-\n"))
    #expect(try SnippetLoader.parse(yaml, source: "x.yaml").0.snippets.map(\.text) == [long])
    let withDoubleSpace =
      String(repeating: "word ", count: 15) + "two  spaces " + String(repeating: "word ", count: 15) + "end"
    let yamlDouble = try SnippetWriter.listDocument([Snippet(text: withDoubleSpace)])
    #expect(yamlDouble.contains("text: >-\n"))
    #expect(try SnippetLoader.parse(yamlDouble, source: "x.yaml").0.snippets.map(\.text) == [withDoubleSpace])
    let unbreakable = "https://example.com/" + String(repeating: "a", count: 120)
    let yamlURL = try SnippetWriter.listDocument([Snippet(text: unbreakable)])
    #expect(!yamlURL.contains("text: >-\n"))
    #expect(try SnippetLoader.parse(yamlURL, source: "x.yaml").0.snippets.map(\.text) == [unbreakable])
  }

  @Test func documentRoundTripsAGroupWithPrompts() throws {
    let group = SnippetGroup(
      name: "GitHub", aliases: ["gh"], prefix: "gh", suffix: .any([" ", "."]),
      snippets: [
        Snippet(
          trigger: "pr", text: "{{ format }}",
          prompts: [
            SnippetPrompt(name: "repository", label: "Repository, owner/name"),
            SnippetPrompt(
              name: "format",
              choices: [
                SnippetChoice(text: "URL", value: "https://x/{{ repository }}\nsecond line"),
                SnippetChoice(text: "Raw"),
              ],
              strict: true),
          ], description: "Pull request", prefix: "", skipVocabulary: true)
      ])
    let yaml = try SnippetWriter.document(group)
    #expect(try SnippetLoader.parse(yaml, source: "x.yaml").0 == group)
  }

  @Test func appendAddsToAListAndCreatesMissingFiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    let path = root + "/private/new.yaml"
    try SnippetWriter.append(Snippet(text: "first"), to: path)
    try SnippetWriter.append(Snippet(text: "second\nline", description: "Second"), to: path)
    #expect(try SnippetLoader.loadFile(path: path).0.snippets.map(\.text) == ["first", "second\nline"])
  }

  @Test func newGroupFileIsAKebabCaseListFileReadBackAsTheName() {
    #expect(SnippetWriter.newGroupFile(named: " Work  Notes! ", in: "/s") == "/s/work-notes.yaml")
    #expect(SnippetLoader.groupName(file: "work-notes.yaml") == "Work Notes")
    #expect(SnippetWriter.newGroupFile(named: "?!", in: "/s") == nil)
  }

  @Test func appendAddsToAGroupFileKeepingItsComments() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    let path = root + "/a.yaml"
    try "# Header\n\nname: A\nprefix: ''\nsnippets:\n  # First\n  - trigger: a\n    text: A\n".write(
      toFile: path, atomically: true, encoding: .utf8)
    try SnippetWriter.append(Snippet(text: "B", description: "Bee"), to: path)
    let content = try String(contentsOfFile: path, encoding: .utf8)
    #expect(content.hasPrefix("# Header\n\nname: A\n"))
    #expect(content.contains("# First"))
    let group = try SnippetLoader.loadFile(path: path).0
    #expect(group.name == "A")
    #expect(group.snippets.map(\.text) == ["A", "B"])
    #expect(SnippetWriter.targetFiles(defaultFile: root + "/new.yaml") == [path])
    try SnippetWriter.append(Snippet(text: "C"), to: root + "/z-new.yaml")
    #expect(SnippetWriter.targetFiles(defaultFile: root + "/z-new.yaml") == [root + "/z-new.yaml", path])
  }

  @Test func appendRefusesAFileWithoutASnippetsList() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    try "name: A\nsnippets: x\n".write(toFile: root + "/a.yaml", atomically: true, encoding: .utf8)
    #expect(throws: SnippetWriter.WriteError.self) {
      try SnippetWriter.append(Snippet(text: "x"), to: root + "/a.yaml")
    }
    #expect(SnippetWriter.targetFiles(defaultFile: root + "/new.yaml").isEmpty)
  }
}

@Suite struct SnippetsConfigTests {
  @Test func readsTheSnippetsClipboardAndLogKeysOfNailgunYAML() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    let yaml = """
      editor:
        default: emacs
      snippets:
        prefix: ','
        sound: Basso
        directories: [snippets, /abs]
      clipboard:
        size: 5
        path: clips.yaml
      logFiles: [logs.jsonl]
      """
    try yaml.write(toFile: root + "/nailgun.yaml", atomically: true, encoding: .utf8)
    let config = try SnippetsConfig.read(path: root + "/nailgun.yaml")
    #expect(config.prefix == ",")
    #expect(config.sound == "Basso")
    #expect(config.directories == [root + "/snippets", "/abs"])
    #expect(config.clipboard.size == 5)
    #expect(config.clipboard.path == root + "/clips.yaml")
    #expect(config.logFiles == [root + "/logs.jsonl"])
  }

  @Test func usesTheDefaultsWithoutTheKeys() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    try "editor:\n  default: emacs\n".write(toFile: root + "/nailgun.yaml", atomically: true, encoding: .utf8)
    let config = try SnippetsConfig.read(path: root + "/nailgun.yaml")
    #expect(config.prefix == SnippetsConfig().prefix)
    #expect(config.clipboard.size == SnippetsConfig().clipboard.size)
  }
}

@Suite struct VocabularyTests {
  private let snippets = [
    Snippet(trigger: ":)", text: "🙂", description: "smiling emoji"),
    Snippet(trigger: ":x:", text: "x"),
    Snippet(trigger: ":s:", text: "s", description: "skipped", skipVocabulary: true),
  ]

  @Test func buildsWordsFromDescribedSnippets() {
    let document = Vocabulary.build(existing: nil, snippets: snippets, now: "2026-01-01T00:00:00Z")
    let words = document["customWords"] as? [[String: Any]]
    #expect(words?.count == 1)
    #expect(words?.first?["word"] as? String == "smiling emoji")
    #expect(words?.first?["isEnabled"] as? Bool == true)
  }

  @Test func keepsTheCreationDateEnabledStateAndOtherFields() {
    let existing: [String: Any] = [
      "exportedAt": "x",
      "customWords": [["word": "smiling emoji", "replacement": "🙂", "isEnabled": false, "createdAt": "old"]],
    ]
    let document = Vocabulary.build(existing: existing, snippets: snippets, now: "new")
    let word = (document["customWords"] as? [[String: Any]])?.first
    #expect(word?["createdAt"] as? String == "old" && word?["isEnabled"] as? Bool == false)
    #expect(document["exportedAt"] as? String == "x")
    #expect(!Vocabulary.hasChanged(existing: existing, updated: document))
    #expect(Vocabulary.hasChanged(existing: nil, updated: document))
  }

  @Test func appendsAnchorWordsWithoutReplacement() {
    let existing: [String: Any] = [
      "customWords": [["word": "mise", "isEnabled": false, "createdAt": "old"]]
    ]
    let document = Vocabulary.build(
      existing: existing,
      snippets: snippets,
      words: ["mise", "  Herdr  ", "", "MISE", "smiling emoji"],
      now: "2026-01-01T00:00:00Z")
    let words = document["customWords"] as? [[String: Any]]
    #expect(words?.count == 3)
    #expect(words?[1]["word"] as? String == "mise")
    #expect(words?[1]["replacement"] == nil)
    #expect(words?[1]["isEnabled"] as? Bool == false)
    #expect(words?[1]["createdAt"] as? String == "old")
    #expect(words?[2]["word"] as? String == "Herdr")
    #expect(words?[2]["replacement"] == nil)
    #expect(words?[2]["isEnabled"] as? Bool == true)
  }

  @Test func encodesKeysInAStableOrderWithEscapes() {
    let encoded = Vocabulary.encode(["version": 1, "schema": "s", "customWords": [["word": "a\"\\\n"]]])
    #expect(
      encoded
        == "{\n  \"schema\": \"s\",\n  \"version\": 1,\n  \"customWords\": [\n    {\n      \"word\": \"a\\\"\\\\\\n\"\n    }\n  ]\n}\n"
    )
  }
}

@Suite struct VocabularyErrorTests {
  @Test func reportsMissingDescriptionsAndDuplicates() {
    let errors = Vocabulary.errors(
      [
        Snippet(trigger: ":a:", text: "a", description: "a emoji", aliases: [":b:"]),
        Snippet(trigger: ":b:", text: "b", description: "a emoji"),
        Snippet(trigger: ":c:", text: "c"),
      ], source: "emojis.yaml")
    #expect(
      errors == [
        "emojis.yaml: duplicate trigger :b:", "emojis.yaml: duplicate description a emoji",
        "emojis.yaml: snippet 3 needs a trigger and a description",
      ])
  }
}
