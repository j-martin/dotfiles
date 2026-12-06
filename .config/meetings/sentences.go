package main

import (
	"regexp"
	"strings"
	"unicode"
)

var markdownPrefix = regexp.MustCompile(`^(\s*(?:[-*>]+\s+)*)`)

// line is a line of a meeting file split into its markdown prefix, then its sentences and the spaces after each.
type line struct {
	prefix    string
	sentences []string
	spaces    []string
}

// splitLine splits a line, without its line ending, into its markdown prefix (list markers, quotes) and sentences,
// each ending with `.`, `!` or `?` followed by spaces.
func splitLine(text string) line {
	prefix := markdownPrefix.FindString(text)
	rest := []rune(text[len(prefix):])
	parsed := line{prefix: prefix}
	start := 0
	for i := 0; i < len(rest); i++ {
		if !unicode.IsSpace(rest[i]) || i == 0 || !strings.ContainsRune(".!?", rest[i-1]) {
			continue
		}
		end := i
		for end < len(rest) && unicode.IsSpace(rest[end]) {
			end++
		}
		parsed.sentences = append(parsed.sentences, string(rest[start:i]))
		parsed.spaces = append(parsed.spaces, string(rest[i:end]))
		start = end
		i = end - 1
	}
	if start < len(rest) {
		parsed.sentences = append(parsed.sentences, string(rest[start:]))
		parsed.spaces = append(parsed.spaces, "")
	}
	return parsed
}

// String joins the line back, without its line ending.
func (l line) String() string {
	var out strings.Builder
	out.WriteString(l.prefix)
	for i, sentence := range l.sentences {
		out.WriteString(sentence)
		out.WriteString(l.spaces[i])
	}
	return out.String()
}

// sentence is a numbered sentence of a meeting file, at `index` in the line `line` of the file.
type sentence struct {
	number int
	line   int
	index  int
	text   string
}

// document is a meeting file split in lines, each keeping its line ending.
type document struct {
	lines []string
}

// parseDocument splits a meeting file's content in lines, each keeping its line ending.
func parseDocument(content string) document {
	return document{lines: strings.SplitAfter(content, "\n")}
}

// String joins the lines back.
func (d document) String() string {
	return strings.Join(d.lines, "")
}

// hasFrontmatter tells whether the document starts with a `---` frontmatter.
func (d document) hasFrontmatter() bool {
	return len(d.lines) > 0 && d.lines[0] == "---\n"
}

// frontmatterEnd is the index of the line closing the frontmatter, 0 without one, or the line count when unclosed.
func (d document) frontmatterEnd() int {
	if !d.hasFrontmatter() {
		return 0
	}
	for i := 1; i < len(d.lines); i++ {
		if d.lines[i] == "---\n" {
			return i
		}
	}
	return len(d.lines)
}

// isRedacted tells whether the frontmatter has `redacted:`, the mark of a redacted meeting file.
func (d document) isRedacted() bool {
	end := d.frontmatterEnd()
	for i := 1; i < end; i++ {
		if strings.HasPrefix(d.lines[i], "redacted:") {
			return true
		}
	}
	return false
}

// sentences numbers the sentences of the document from 1, skipping the frontmatter, blank lines and headings (e.g.
// the transcripts' speakers).
func (d document) sentences() []sentence {
	var found []sentence
	number := 0
	start := 0
	if d.hasFrontmatter() {
		start = d.frontmatterEnd() + 1
	}
	for i := start; i < len(d.lines); i++ {
		text := trimLineEnding(d.lines[i])
		if !hasText(text) || strings.HasPrefix(strings.TrimLeftFunc(text, unicode.IsSpace), "#") {
			continue
		}
		for j, part := range splitLine(text).sentences {
			if hasText(part) {
				number++
				found = append(found, sentence{number: number, line: i, index: j, text: part})
			}
		}
	}
	return found
}

// trimLineEnding removes the line's `\n` or `\r\n`.
func trimLineEnding(text string) string {
	return strings.TrimSuffix(strings.TrimSuffix(text, "\n"), "\r")
}

// hasText tells whether the text has something other than spaces.
func hasText(text string) bool {
	return strings.TrimFunc(text, unicode.IsSpace) != ""
}
