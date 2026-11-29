import Foundation
import Testing

@testable import NailgunCore

@Suite struct SnippetFormatterTests {
  @Test func expandsFlowMappingsWithTwoSpaceIndents() throws {
    let content = """
      # Header
      name: Emoji
      prefix: ""
      snippets:
      - {trigger: ':joy:', aliases: [X)], description: laughing, text: '😂'}

      """
    let expected = """
      # Header

      name: Emoji
      prefix: ""
      snippets:
        - trigger: ':joy:'
          aliases:
            - X)
          description: laughing
          text: '😂'

      """
    #expect(try SnippetFormatter.format(content, source: "emoji.yaml") == expected)
  }

  @Test func keepsCommentsBeforeTheirSnippetAndAfterTheLast() throws {
    let content = """
      - {trigger: a, text: A}
      # - {trigger: b, text: B}
      - {trigger: c, text: C}
      # end

      """
    let expected = """
      - trigger: a
        text: A
      # - trigger: b
      #   text: B
      - trigger: c
        text: C
      # end

      """
    #expect(try SnippetFormatter.format(content, source: "list.yaml") == expected)
  }

  @Test func formattingTwiceChangesNothing() throws {
    let content = """
      - trigger: p
        prompts:
        - {name: who, choices: [a, {text: b, value: B}]}
        text: '{{ who }}'

      """
    let once = try SnippetFormatter.format(content, source: "prompts.yaml")
    #expect(try SnippetFormatter.format(once, source: "prompts.yaml") == once)
    #expect(!once.contains("{name"))
  }
}

@Suite struct SnippetFormatterEmptyListTests {
  @Test func keepsEmptyLists() throws {
    let content = "name: Code\naliases: []\nsnippets: []\n"
    #expect(try SnippetFormatter.format(content, source: "code.yaml") == content)
  }

  @Test func formatFilesRewritesOnlyTheFilesNotFormatted() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    try "- {trigger: a, text: A}\n".write(toFile: root + "/messy.yaml", atomically: true, encoding: .utf8)
    try "- trigger: b\n  text: B\n".write(toFile: root + "/clean.yaml", atomically: true, encoding: .utf8)
    try "- [unclosed\n".write(toFile: root + "/broken.yaml", atomically: true, encoding: .utf8)
    let files = SnippetFormatter.yamlFiles(in: [root])
    #expect(SnippetFormatter.formatFiles(files, checkOnly: true).changed == [root + "/messy.yaml"])
    let result = SnippetFormatter.formatFiles(files)
    #expect(result.changed == [root + "/messy.yaml"])
    #expect(result.failures.count == 1 && result.failures[0].hasPrefix(root + "/broken.yaml"))
    #expect(try String(contentsOfFile: root + "/messy.yaml", encoding: .utf8) == "- trigger: a\n  text: A\n")
    #expect(SnippetFormatter.formatFiles(files).changed.isEmpty)
  }
}
