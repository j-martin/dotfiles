package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"strconv"
	"time"
)

const redactPrompt = `You review meeting notes and transcripts from work, one sentence per line, each prefixed with its
number. List the sentences where someone discloses something personal: health (physical or mental), family or
relationships, pregnancy, personal finances or compensation, religion, politics, sexuality, immigration status, home
address or personal contact details, or private struggles. Work topics, opinions on work, being away or off without
saying why, and names alone are not personal disclosures.
Reply with JSON: {"sentences": [<sentence number>, ...]}, each number once, an empty list when there is none.`

var replyNumber = regexp.MustCompile(`([0-9]+)\s*[,\]]`)

// ollama is the client of the local Ollama server.
type ollama struct {
	url    string
	client *http.Client
}

// newOllama returns a client of the Ollama server at `url`, e.g. `http://localhost:11434`.
func newOllama(url string) ollama {
	return ollama{url: url, client: &http.Client{Timeout: 10 * time.Minute}}
}

// check fails when the Ollama server is not running.
func (o ollama) check(ctx context.Context) error {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, o.url+"/api/tags", nil)
	if err != nil {
		return err
	}
	response, err := o.client.Do(request)
	if err != nil {
		return fmt.Errorf("Ollama is not running at %s: %w", o.url, err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("Ollama at %s answered %s", o.url, response.Status)
	}
	return nil
}

// personalSentences returns the numbers of the sentences of `chunk` disclosing something personal according to
// `model`. A little randomness and a repeat penalty keep it from looping on a number; a reply cut anyway keeps its
// whole numbers.
func (o ollama) personalSentences(ctx context.Context, model string, chunk string) ([]int, error) {
	body, err := json.Marshal(map[string]any{
		"model":  model,
		"stream": false,
		"messages": []map[string]string{
			{"role": "system", "content": redactPrompt},
			{"role": "user", "content": chunk},
		},
		"options": map[string]any{"temperature": 0.2, "repeat_penalty": 1.1, "num_ctx": 8192, "num_predict": 512},
		"format": map[string]any{
			"type":       "object",
			"properties": map[string]any{"sentences": map[string]any{"type": "array", "items": map[string]string{"type": "integer"}}},
			"required":   []string{"sentences"},
		},
	})
	if err != nil {
		return nil, err
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, o.url+"/api/chat", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	request.Header.Set("Content-Type", "application/json")
	response, err := o.client.Do(request)
	if err != nil {
		return nil, fmt.Errorf("Ollama failed with %s: %w", model, err)
	}
	defer response.Body.Close()
	raw, err := io.ReadAll(response.Body)
	if err != nil {
		return nil, fmt.Errorf("Ollama failed with %s: %w", model, err)
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("Ollama failed with %s: %s: %s", model, response.Status, raw)
	}
	var reply struct {
		Message struct {
			Content string `json:"content"`
		} `json:"message"`
	}
	if err := json.Unmarshal(raw, &reply); err != nil {
		return nil, fmt.Errorf("Ollama replied with something other than JSON with %s: %w", model, err)
	}
	return replyNumbers(reply.Message.Content), nil
}

// replyNumbers returns the whole numbers of the model's `{"sentences": [...]}` reply, even when it is cut.
func replyNumbers(content string) []int {
	var numbers []int
	seen := map[int]bool{}
	for _, match := range replyNumber.FindAllStringSubmatch(content, -1) {
		number, err := strconv.Atoi(match[1])
		if err != nil || seen[number] {
			continue
		}
		seen[number] = true
		numbers = append(numbers, number)
	}
	return numbers
}
