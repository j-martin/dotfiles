package main

import (
	"flag"
	"slices"
	"testing"
	"time"
)

const meeting = `---
title: Standup
---

### Updates

- Shipped the release. My mother is sick! Back tomorrow.
Me: I moved to a new house. We closed the deal. The API is done.
`

var now = time.Date(2026, 12, 4, 20, 4, 54, 0, time.UTC)

func TestSentencesSkipsFrontmatterBlankLinesAndHeadings(t *testing.T) {
	var texts []string
	for _, s := range parseDocument(meeting).sentences() {
		texts = append(texts, s.text)
	}
	want := []string{"Shipped the release.", "My mother is sick!", "Back tomorrow.", "Me: I moved to a new house.", "We closed the deal.", "The API is done."}
	if !slices.Equal(texts, want) {
		t.Errorf("got %q, want %q", texts, want)
	}
}

func TestSplitLineKeepsMarkdownPrefixAndSpaces(t *testing.T) {
	text := "  - > Done.  Next?"
	if got := splitLine(text).String(); got != text {
		t.Errorf("got %q, want %q", got, text)
	}
}

func TestChunksCutBetweenSentences(t *testing.T) {
	got := chunks(parseDocument("One. Two. Three.\n"), 12)
	want := []string{"1: One.\n", "2: Two.\n", "3: Three.\n"}
	if !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestRedactReplacesSentencesKeepingPrefix(t *testing.T) {
	redacted, _ := redact(parseDocument(meeting), map[int]bool{2: true}, "qwen", now)
	want := "---\nredacted: Fri Dec  4 20:04:54 2026 qwen\ntitle: Standup\n---\n\n### Updates\n\n" +
		"- Shipped the release. [REDACTED] Back tomorrow.\n" +
		"Me: I moved to a new house. We closed the deal. The API is done.\n"
	if got := redacted.String(); got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestRedactMergesConsecutiveSentences(t *testing.T) {
	redacted, _ := redact(parseDocument("Me: I moved. We closed. The API is done.\n"), map[int]bool{1: true, 2: true}, "qwen", now)
	want := "---\nredacted: Fri Dec  4 20:04:54 2026 qwen\n---\n\n[REDACTED] The API is done.\n"
	if got := redacted.String(); got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestRedactTrimsTrailingRedaction(t *testing.T) {
	redacted, _ := redact(parseDocument("- Done. Sick.  \r\n"), map[int]bool{2: true}, "qwen", now)
	if got := redacted.lines[4]; got != "- Done. [REDACTED]\r\n" {
		t.Errorf("got %q", got)
	}
}

func TestRedactCountsOnlyExistingSentences(t *testing.T) {
	_, count := redact(parseDocument(meeting), map[int]bool{2: true, 4: true, 99: true}, "qwen", now)
	if count != 2 {
		t.Errorf("got %d, want 2", count)
	}
}

func TestIsRedactedReadsOnlyTheFrontmatter(t *testing.T) {
	if parseDocument("---\ntitle: x\n---\nredacted: no\n").isRedacted() {
		t.Error("a redacted: line after the frontmatter marked the file redacted")
	}
}

func TestIsRedactedFindsTheMark(t *testing.T) {
	if !parseDocument("---\nredacted: Fri Dec  4 20:04:54 2026 qwen\n---\n").isRedacted() {
		t.Error("the redacted: mark was not found")
	}
}

func TestReplyNumbersKeepsWholeNumbersOfACutReply(t *testing.T) {
	got := replyNumbers(`{"sentences": [3, 12, 3, 4`)
	if !slices.Equal(got, []int{3, 12}) {
		t.Errorf("got %v, want [3 12]", got)
	}
}

func TestParseEvalOutputReturnsTheResult(t *testing.T) {
	got, err := parseEvalOutput("=> 2026-12-05T00:14:58.372Z\n")
	if err != nil || got != "2026-12-05T00:14:58.372Z" {
		t.Errorf("got %q, %v", got, err)
	}
}

func TestParseEvalOutputFailsOnError(t *testing.T) {
	if _, err := parseEvalOutput("Error: the granola-sync plugin is not enabled\n"); err == nil {
		t.Error("an eval error did not fail")
	}
}

func TestParseInterspersedReadsFlagsAfterFiles(t *testing.T) {
	flags := flag.NewFlagSet("test", flag.ContinueOnError)
	dryRun := flags.Bool("dry-run", false, "")
	files, err := parseInterspersed(flags, []string{"a.md", "--dry-run", "b.md"})
	if err != nil || !*dryRun || !slices.Equal(files, []string{"a.md", "b.md"}) {
		t.Errorf("got %v, %v, dry-run %v", files, err, *dryRun)
	}
}
