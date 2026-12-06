package main

import (
	"fmt"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const redactedText = "[REDACTED]"

// chunks lists the document's sentences as `<number>: <sentence>` lines, in chunks of about `size` characters, cut
// between lines.
func chunks(d document, size int) []string {
	var found []string
	var chunk strings.Builder
	for _, s := range d.sentences() {
		text := fmt.Sprintf("%d: %s\n", s.number, s.text)
		if chunk.Len() > 0 && utf8.RuneCountInString(chunk.String())+utf8.RuneCountInString(text) > size {
			found = append(found, chunk.String())
			chunk.Reset()
		}
		chunk.WriteString(text)
	}
	if chunk.Len() > 0 {
		found = append(found, chunk.String())
	}
	return found
}

// redact replaces the sentences numbered in `numbers` with `[REDACTED]`, several in a row in a line with a single
// one, keeping each line's markdown prefix, and marks the frontmatter with `redacted: <date> <model>`. It returns the
// redacted document and how many sentences it redacted.
func redact(d document, numbers map[int]bool, model string, now time.Time) (document, int) {
	hidden := map[int]map[int]bool{}
	count := 0
	for _, s := range d.sentences() {
		if !numbers[s.number] {
			continue
		}
		if hidden[s.line] == nil {
			hidden[s.line] = map[int]bool{}
		}
		hidden[s.line][s.index] = true
		count++
	}
	lines := append([]string{}, d.lines...)
	for i, indexes := range hidden {
		text := trimLineEnding(lines[i])
		lines[i] = redactLine(splitLine(text), indexes) + lines[i][len(text):]
	}
	mark := fmt.Sprintf("redacted: %s %s\n", now.Format(time.ANSIC), model)
	if d.hasFrontmatter() {
		lines = append([]string{lines[0], mark}, lines[1:]...)
	} else {
		lines = append([]string{"---\n", mark, "---\n", "\n"}, lines...)
	}
	return document{lines: lines}, count
}

// redactLine joins the line back with the sentences at `indexes` replaced, see `redact`.
func redactLine(l line, indexes map[int]bool) string {
	var out strings.Builder
	out.WriteString(l.prefix)
	previous := false
	for i, text := range l.sentences {
		space := l.spaces[i]
		if !hasText(text) {
			out.WriteString(text + space)
			continue
		}
		if indexes[i] && previous {
			trimmed := strings.TrimRightFunc(out.String(), unicode.IsSpace)
			out.Reset()
			out.WriteString(trimmed + space)
			continue
		}
		if indexes[i] {
			out.WriteString(redactedText + space)
		} else {
			out.WriteString(text + space)
		}
		previous = indexes[i]
	}
	if previous {
		return strings.TrimRightFunc(out.String(), unicode.IsSpace)
	}
	return out.String()
}
