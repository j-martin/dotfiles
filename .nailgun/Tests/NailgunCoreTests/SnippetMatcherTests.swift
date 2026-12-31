import Testing

@testable import NailgunCore

private let snippets = [
  Snippet(trigger: ";sig", text: "Signature"),
  Snippet(trigger: ";signoff", text: "Cheers"),
  Snippet(trigger: ";shrug", text: "¯\\_(ツ)_/¯"),
]

private let noValues = SnippetValues(date: "", time: "", clipboard: "")

private func wrapped(_ trigger: String, prefix: String = ";", suffix: SnippetSuffix = .one(" ")) -> [Snippet] {
  return SnippetMatcher.withSeparators([Snippet(trigger: trigger, text: "x")], prefix: prefix, suffix: suffix)
}

@Suite struct FindMatchTests {
  @Test func returnsTheSnippetWhoseTriggerEndsTheBuffer() {
    #expect(SnippetMatcher.findMatch("hello ;shrug", in: snippets)?.snippet.text == "¯\\_(ツ)_/¯")
  }

  @Test func prefersTheLongestTrigger() {
    #expect(SnippetMatcher.findMatch("x ;signoff", in: snippets)?.snippet.text == "Cheers")
  }

  @Test func matchesATriggerAtTheStartOfTheBuffer() {
    #expect(SnippetMatcher.findMatch(":)", in: [Snippet(trigger: ":)", text: "🙂")]) != nil)
  }

  @Test func matchesATriggerAfterANewline() {
    #expect(SnippetMatcher.findMatch("ok\n:)", in: [Snippet(trigger: ":)", text: "🙂")]) != nil)
  }

  @Test func ignoresATriggerGluedToThePreviousWord() {
    #expect(SnippetMatcher.findMatch("https:/", in: [Snippet(trigger: ":/", text: "😕")]) == nil)
  }

  @Test func matchesAnAliasAndReturnsIt() {
    let sweat = [Snippet(trigger: ":sweat_smile:", text: "😅", aliases: [":ss:"])]
    #expect(SnippetMatcher.findMatch("oops :ss:", in: sweat)?.trigger == ":ss:")
  }

  @Test func returnsNilWhenNoTriggerEndsTheBuffer() {
    #expect(SnippetMatcher.findMatch(";sig ", in: snippets) == nil)
  }

  @Test func treatsTriggersLiterally() {
    #expect(SnippetMatcher.findMatch("xd", in: [Snippet(trigger: ".d", text: "dot")]) == nil)
  }

  @Test func expandsASeparatedTriggerOnceTheSpaceIsTyped() {
    #expect(SnippetMatcher.findMatch("ok ;x", in: wrapped("x")) == nil)
    #expect(SnippetMatcher.findMatch("ok ;x ", in: wrapped("x")) != nil)
  }

  @Test func expandsAfterAVimInsertCommandOnlyInVimApps() {
    #expect(SnippetMatcher.findMatch("kkC;x ", in: wrapped("x"), vim: true) != nil)
    #expect(SnippetMatcher.findMatch("jjciw;x ", in: wrapped("x"), vim: true) != nil)
    #expect(SnippetMatcher.findMatch("kkC;x ", in: wrapped("x")) == nil)
  }

  @Test func needsAVimInsertCommandBeforeAGluedTrigger() {
    #expect(SnippetMatcher.findMatch("kkx;x ", in: wrapped("x"), vim: true) == nil)
  }

  @Test func expandsAfterAVisualModeChange() {
    #expect(SnippetMatcher.findMatch("Vjjc;x ", in: wrapped("x"), vim: true) != nil)
    #expect(SnippetMatcher.findMatch("V}S;x ", in: wrapped("x"), vim: true) != nil)
    #expect(SnippetMatcher.findMatch("v$c;x ", in: wrapped("x"), vim: true) != nil)
    #expect(SnippetMatcher.findMatch("Vjjd;x ", in: wrapped("x"), vim: true) == nil)
  }

  @Test func needsAWordStartWithSentenceSuffixes() {
    let suod = wrapped("suod", prefix: "", suffix: .any([" ", "."]))
    #expect(SnippetMatcher.findMatch("xsuod ", in: suod) == nil)
    #expect(SnippetMatcher.findMatch("(suod ", in: suod) != nil)
    #expect(SnippetMatcher.findMatch("ésuod ", in: suod) == nil)
  }
}

@Suite struct SeparatorTests {
  @Test func wrapsTheTriggerAndAliases() {
    let snippet = SnippetMatcher.withSeparators(
      [Snippet(trigger: "lgtm", text: "Looks good", aliases: ["lg"])], prefix: ";", suffix: .one(" "))[0]
    #expect(snippet.trigger == ";lgtm ")
    #expect(snippet.aliases == [";lg "])
  }

  @Test func keepsTheTextDescriptionAndPrompts() {
    let prompts = [SnippetPrompt(name: "number")]
    let snippet = SnippetMatcher.withSeparators(
      [Snippet(trigger: "pr", text: "PR", prompts: prompts, description: "Pull request")], prefix: ";",
      suffix: .one(" "))[0]
    #expect(snippet.text == "PR" && snippet.description == "Pull request" && snippet.prompts == prompts)
  }

  @Test func addsBackAWhitespaceSuffix() {
    let snippet = wrapped("lgtm")[0]
    #expect(SnippetMatcher.appendFor(snippet, trigger: snippet.trigger!) == " ")
  }

  @Test func doesNotAddBackASuffixThatIsNotWhitespace() {
    let snippet = wrapped("lgtm", suffix: .one(";"))[0]
    #expect(SnippetMatcher.appendFor(snippet, trigger: snippet.trigger!) == "")
  }

  @Test func addsNothingBackForALongerWhitespaceSuffix() {
    let snippet = wrapped("np", prefix: "", suffix: .one("  "))[0]
    #expect(SnippetMatcher.appendFor(snippet, trigger: snippet.trigger!) == "")
  }

  @Test func acceptsAnySentenceSuffixAndAddsBackTheOneTyped() {
    let list = wrapped("suod", prefix: "", suffix: .any([" ", ".", ","]))
    let match = SnippetMatcher.findMatch("use suod.", in: list)
    #expect(match.map { SnippetMatcher.appendFor($0.snippet, trigger: $0.trigger) } == ".")
    #expect(match?.snippet.shown == ["suod "])
  }

  @Test func replacesASuffixNameWithItsList() {
    let match = SnippetMatcher.findMatch("use suod!", in: wrapped("suod", prefix: "", suffix: .one("sentence")))
    #expect(match?.trigger == "suod!")
    #expect(match.map { SnippetMatcher.appendFor($0.snippet, trigger: $0.trigger) } == "!")
  }
}

@Suite struct FlattenTests {
  @Test func wrapsEachGroupWithItsOwnPrefixAndSuffix() {
    let flat = SnippetMatcher.flatten(
      [
        SnippetGroup(prefix: "m", suffix: .one("  "), snippets: [Snippet(trigger: "1", text: "one")]),
        SnippetGroup(snippets: [Snippet(trigger: "lgtm", text: "Looks good")]),
      ], prefix: ";", suffix: " ")
    #expect(flat.map(\.trigger) == ["m1  ", ";lgtm "])
  }

  @Test func letsASnippetOverrideItsGroupSeparatorsWithEmptyStrings() {
    let snippet = SnippetMatcher.flatten(
      [
        SnippetGroup(
          prefix: "gh", suffix: .one(" "),
          snippets: [Snippet(trigger: "lgtm", text: "Looks good", prefix: "", suffix: .one(""))])
      ], prefix: ";", suffix: " ")[0]
    #expect(snippet.trigger == "lgtm")
    #expect(SnippetMatcher.appendFor(snippet, trigger: "lgtm") == "")
  }

  @Test func keepsTheFileOfTheSnippets() {
    let snippet = SnippetMatcher.flatten(
      [SnippetGroup(snippets: [Snippet(trigger: "sig", text: "S", source: "/s/base.yaml", sourceIndex: 3)])],
      prefix: ";", suffix: " ")[0]
    #expect(snippet.source == "/s/base.yaml")
    #expect(snippet.sourceIndex == 3)
  }

  @Test func keepsTheSnippetsWithTheSameTrigger() {
    let flat = SnippetMatcher.flatten(
      [
        SnippetGroup(snippets: [Snippet(trigger: "sig", text: "Public")]),
        SnippetGroup(snippets: [Snippet(trigger: "sig", text: "Private")]),
      ], prefix: ";", suffix: " ")
    #expect(SnippetMatcher.findMatches("ok ;sig ", in: flat)?.snippets.map(\.text) == ["Public", "Private"])
  }

  @Test func matchesTheSnippetsWithAnAliasOfTheTrigger() {
    let snippets = [
      Snippet(trigger: ";a ", text: "A"), Snippet(trigger: ";b ", text: "B", aliases: [";a "]),
      Snippet(trigger: ";c ", text: "C"),
    ]
    #expect(SnippetMatcher.findMatches(";a ", in: snippets)?.snippets.map(\.text) == ["A", "B"])
  }

  @Test func keepsSnippetsWithoutATriggerThatNeverMatch() {
    let flat = SnippetMatcher.flatten(
      [SnippetGroup(snippets: [Snippet(text: "a"), Snippet(text: "b")])], prefix: ";", suffix: " ")
    #expect(flat.count == 2)
    #expect(SnippetMatcher.findMatch("a ", in: flat) == nil)
    #expect(SnippetMatcher.maxTriggerLength(flat) == 0)
  }
}

@Suite struct BufferTests {
  @Test func maxTriggerLengthIncludesAliases() {
    #expect(
      SnippetMatcher.maxTriggerLength([Snippet(trigger: ":a:", text: "a", aliases: [":a_very_long_alias:"])]) == 19)
  }

  @Test func bufferLengthKeepsRoomForTheCharacterBeforeTheLongestTrigger() {
    #expect(SnippetMatcher.bufferLength(snippets) == 9)
  }

  @Test func pushKeepsOnlyTheLastCharacters() {
    #expect(SnippetMatcher.push(";sh", "r", maxLength: 10) == ";shr")
    #expect(SnippetMatcher.push("abcde", "f", maxLength: 3) == "def")
    #expect(SnippetMatcher.push("aé", "ç", maxLength: 2) == "éç")
  }

  @Test func popRemovesTheLastCharacter() {
    #expect(SnippetMatcher.pop(";shé") == ";sh")
    #expect(SnippetMatcher.pop("") == "")
  }
}

@Suite struct RenderTests {
  @Test func replacesThePlaceholders() {
    let values = SnippetValues(date: "2026-11-14", time: "08:52", clipboard: "x")
    let rendered = SnippetMatcher.render("{date:short} {time:short} `{clipboard}` ${HOME}", values: values)
    #expect(rendered == RenderedSnippet(text: "2026-11-14 08:52 `x` ${HOME}", cursorBack: 0, trailing: ""))
  }

  @Test func replacesTheClipsOfTheClipboardHistoryByPosition() {
    let values = SnippetValues(date: "", time: "", clipboard: "x", clips: ["latest", "previous"])
    #expect(
      SnippetMatcher.render("{clipboard:1}|{clipboard:2}|{clipboard:3}", values: values).text == "latest|previous|")
    #expect(SnippetMatcher.render("{clipboard:0}", values: values).text == "{clipboard:0}")
  }

  @Test func quotesEveryLineOfTheClipboard() {
    let values = SnippetValues(date: "", time: "", clipboard: "a\r\n\nb\n\n")
    #expect(SnippetMatcher.render("{clipboard:quote}", values: values).text == "> a\n>\n> b")
  }

  @Test func wrapsTheClipboardInCode() {
    let values = SnippetValues(date: "", time: "", clipboard: "a`b")
    #expect(SnippetMatcher.render("{clipboard:code}", values: values).text == "```\na`b\n```")
    #expect(SnippetMatcher.render("{clipboard:inline}", values: values).text == "``a`b``")
    #expect(SnippetMatcher.render("{clipboard:inline}", values: values).html == nil)
  }

  @Test func pastesCodeAsRichTextFollowedByAPlainSpace() {
    let values = SnippetValues(date: "", time: "", clipboard: "a<b", richText: true)
    let inline = SnippetMatcher.render("{clipboard:inline}", values: values)
    #expect(inline.text == "`a<b`")
    #expect(inline.html == "<code style=\"font-family: monospace\">a&lt;b</code><span>&nbsp;</span>")
    #expect(
      SnippetMatcher.render("{clipboard:code}", values: values).html
        == "<pre style=\"font-family: monospace\"><code>a&lt;b</code></pre><span>&nbsp;</span>")
    #expect(SnippetMatcher.render("{clipboard:quote}", values: values).html == nil)
  }

  @Test func collapsesTheClipboardItsSummaryAtTheCursor() {
    let rendered = SnippetMatcher.render(
      "{clipboard:details}", values: SnippetValues(date: "", time: "", clipboard: "a"))
    #expect(rendered.text == "<details>\n<summary></summary>\n\na\n\n</details>")
    #expect(rendered.cursorBack == "</summary>\n\na\n\n</details>".count)
  }

  @Test func replacesTheClipboardLinkWithItsMetadata() {
    let values = SnippetValues(date: "", time: "", clipboard: "https://e.com", clipboardLink: "[A page](https://e.com)")
    #expect(SnippetMatcher.render("{clipboard:link}", values: values).text == "[A page](https://e.com)")
  }

  @Test func linksTheClipboardWithTheCursorInTheTitleWithoutMetadata() {
    let values = SnippetValues(date: "", time: "", clipboard: "https://e.com")
    #expect(
      SnippetMatcher.render("{clipboard:link}", values: values)
        == RenderedSnippet(text: "[](https://e.com)", cursorBack: 16, trailing: ""))
  }

  @Test func removesTheCursorAndCountsTheCharactersAfterIt() {
    #expect(SnippetMatcher.render("use {cursor}?é", values: noValues).cursorBack == 2)
  }

  @Test func removesTheTrailingLines() {
    #expect(SnippetMatcher.render("a  \nb\n\n  \n", values: noValues).text == "a  \nb")
  }

  @Test func returnsTheTrailingSpacesApart() {
    #expect(
      SnippetMatcher.render("a \t\n", values: noValues) == RenderedSnippet(text: "a", cursorBack: 0, trailing: " \t"))
  }

  @Test func countsTheTrailingSpacesAfterTheCursor() {
    #expect(SnippetMatcher.render("[{cursor}](x) ", values: noValues).cursorBack == 5)
  }

  @Test func keepsTheCursorInTheTrailingSpaces() {
    #expect(
      SnippetMatcher.render("a {cursor} ", values: noValues)
        == RenderedSnippet(text: "a", cursorBack: 1, trailing: "  "))
  }

  @Test func countsTheCharactersAfterTheCursorWithoutTheTrailingLines() {
    #expect(SnippetMatcher.render("cat <<EOF > {cursor}\n\nEOF\n\n", values: noValues).cursorBack == 5)
  }

  @Test func keepsTheCursorAtTheEndWhenItIsInTheTrailingLines() {
    #expect(
      SnippetMatcher.render("a\n{cursor}\n", values: noValues)
        == RenderedSnippet(text: "a", cursorBack: 0, trailing: ""))
  }
}

@Suite struct HeaderTests {
  @Test func findsTheHeaderOnTheFirstLine() {
    #expect(SnippetMatcher.splitHeader("# {\"trigger\":\"x\"}\nbody\n")! == ("{\"trigger\":\"x\"}", "body\n"))
  }

  @Test func findsTheHeaderAnywhereInTheTopCommentBlock() {
    let content = "#!/usr/bin/env python3\n# -*- coding: utf-8 -*-\n# {\"trigger\":\"hpython\"}\nprint()\n"
    let split = SnippetMatcher.splitHeader(content)!
    #expect(split.header == "{\"trigger\":\"hpython\"}")
    #expect(split.text == "#!/usr/bin/env python3\n# -*- coding: utf-8 -*-\nprint()\n")
  }

  @Test func handlesAHeaderOnTheLastLineWithoutANewline() {
    #expect(SnippetMatcher.splitHeader("#!/bin/sh\n# {\"trigger\":\"x\"}")?.text == "#!/bin/sh\n")
  }

  @Test func ignoresAHeaderAfterTheTopCommentBlock() {
    #expect(SnippetMatcher.splitHeader("#!/bin/sh\necho\n# {\"trigger\":\"x\"}\n") == nil)
  }
}

@Suite struct PickerTests {
  private let groups = SnippetMatcher.groups([
    Snippet(text: "a", group: "GitHub", keywords: ["gh"]),
    Snippet(text: "b", group: "Email"),
    Snippet(text: "c", group: "GitHub", keywords: ["gh"]),
  ])

  @Test func labelsSnippetsWithTheirGroupName() {
    let snippet = Snippet(text: "Can you review?", description: "Re-review", group: "GitHub")
    #expect(SnippetMatcher.label(snippet) == "GitHub - Re-review")
    #expect(SnippetMatcher.label(snippet, withoutGroup: true) == "Re-review")
  }

  @Test func labelUsesTheTextOnASingleLineWithoutADescription() {
    #expect(
      SnippetMatcher.label(Snippet(text: "#!/usr/bin/env python3\n# coding\n")) == "#!/usr/bin/env python3 # coding")
  }

  @Test func matchesQueryNeedsEveryWordIncludingGroupAliases() {
    let snippet = Snippet(text: "Can you?", description: "Re-review", group: "GitHub", keywords: ["gh"])
    #expect(SnippetMatcher.matchesQuery(snippet, query: "GH review"))
    #expect(!SnippetMatcher.matchesQuery(snippet, query: "gh merge"))
  }

  @Test func matchingTiersPutTheSnippetsNamedAfterTheQueryFirst() {
    let snippets = [
      Snippet(text: "Just a long reminder about the review"),
      Snippet(text: "ask the jira bot", description: "Bot"),
      Snippet(text: "@Jira summarize the thread", description: "Prompt - Jira New Ticket"),
    ]
    #expect(SnippetMatcher.matchingTiers(snippets, query: "jira") == [[2], [1], [0]])
  }

  @Test func groupsListsTheNamesInOrderOfFirstAppearanceWithCounts() {
    #expect(
      groups == [
        SnippetGroupSummary(name: "GitHub", count: 2, keywords: ["gh"]),
        SnippetGroupSummary(name: "Email", count: 1, keywords: []),
      ])
  }

  @Test func groupsPutsSnippetsWithoutAGroupInTheUngroupedGroup() {
    #expect(SnippetMatcher.groups([Snippet(text: "a")]).first?.name == SnippetMatcher.ungrouped)
  }

  @Test func inGroupReturnsTheSnippetsOfTheGroup() {
    let list = [Snippet(text: "a", group: "GitHub"), Snippet(text: "b"), Snippet(text: "c", group: "GitHub")]
    #expect(SnippetMatcher.inGroup(list, name: "GitHub").map(\.text) == ["a", "c"])
    #expect(SnippetMatcher.inGroup(list, name: SnippetMatcher.ungrouped).map(\.text) == ["b"])
  }

  @Test func tabsStartWithAllThenTheGroups() {
    let list = [Snippet(text: "a", group: "GitHub"), Snippet(text: "b"), Snippet(text: "c", group: "Email")]
    #expect(SnippetMatcher.tabs(list) == ["All", "GitHub", SnippetMatcher.ungrouped, "Email"])
  }

  @Test func inTabListsEverySnippetForAllAndTheGroupsOtherwise() {
    let list = [Snippet(text: "a", group: "GitHub"), Snippet(text: "b"), Snippet(text: "c", group: "GitHub")]
    #expect(SnippetMatcher.inTab(list, tab: SnippetMatcher.allTab).map(\.text) == ["a", "b", "c"])
    #expect(SnippetMatcher.inTab(list, tab: "GitHub").map(\.text) == ["a", "c"])
  }
}

@Suite struct SnippetMatcherExpandedTests {
  private let snippet = Snippet(
    trigger: ";sig", text: "Secret text", description: "Signature", group: "Mail", source: "/a/b/mail.yaml")

  @Test func alertsTheTriggerAndTheLabel() {
    #expect(SnippetMatcher.expandedAlert(snippet, trigger: ";sig ") == "Snippets - ;sig → Mail - Signature")
  }

  @Test func logsTheTriggerGroupAndFileWithoutTheText() {
    #expect(SnippetMatcher.expandedLog(snippet, trigger: ";sig ") == "Expanded ;sig of Mail from mail.yaml")
  }
}
