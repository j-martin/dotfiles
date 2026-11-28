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
}
