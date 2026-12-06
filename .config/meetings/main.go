// Command meetings syncs the Granola meeting notes and transcripts into Obsidian and redacts their personal
// disclosures with a local Ollama model.
package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"gopkg.in/yaml.v3"
)

const (
	chunkSize    = 3000
	modelTask    = "meetings-redact"
	syncTimeout  = 15 * time.Minute
	defaultVault = "Work"
	usage        = `Usage: meetings <command> [options]

Commands:
  sync     Run the Granola Sync plugin of the Obsidian vault, then redact the meetings (--no-redact to skip it)
  redact   Replace the sentences of the meetings disclosing something personal with [REDACTED], in the given files or
           every .md file of the meetings folder, newest first, showing each diff; a redacted file is skipped next time

Run 'meetings <command> --help' for its options.
`
)

// redactOptions are the options of the redaction, see `runRedact`.
type redactOptions struct {
	dir    string
	model  string
	ollama string
	dryRun bool
	force  bool
}

func main() {
	if err := run(context.Background(), os.Args[1:], os.Stderr); err != nil {
		fmt.Fprintf(os.Stderr, "[error] %s\n", err)
		os.Exit(1)
	}
}

// run runs the `meetings` command with its arguments.
func run(ctx context.Context, args []string, log io.Writer) error {
	if len(args) == 0 || slices.Contains([]string{"-h", "--help", "help"}, args[0]) {
		fmt.Fprint(log, usage)
		return nil
	}
	flags := flag.NewFlagSet("meetings "+args[0], flag.ContinueOnError)
	flags.SetOutput(log)
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	options := redactOptions{}
	flags.StringVar(&options.dir, "dir", filepath.Join(home, "Documents", "Work", "Meetings"), "folder of the meeting files")
	flags.StringVar(&options.model, "model", "", "Ollama model, by default the `"+modelTask+"` task's of ~/.config/ollama/models.yaml")
	flags.StringVar(&options.ollama, "ollama", "http://localhost:11434", "URL of the Ollama server")
	flags.BoolVar(&options.force, "force", false, "redact the files already redacted again")
	switch args[0] {
	case "redact":
		flags.BoolVar(&options.dryRun, "dry-run", false, "only show the diffs")
		files, err := parseInterspersed(flags, args[1:])
		if err != nil {
			return err
		}
		return runRedact(ctx, options, files, log)
	case "sync":
		vault := flags.String("vault", defaultVault, "Obsidian vault with the Granola Sync plugin")
		noRedact := flags.Bool("no-redact", false, "only sync")
		if err := flags.Parse(args[1:]); err != nil {
			return err
		}
		return runSync(ctx, *vault, !*noRedact, options, log)
	default:
		fmt.Fprint(log, usage)
		return fmt.Errorf("unknown command %q", args[0])
	}
}

// parseInterspersed parses the flags wherever they are among the arguments, returning the other arguments.
func parseInterspersed(flags *flag.FlagSet, args []string) ([]string, error) {
	var rest []string
	for {
		if err := flags.Parse(args); err != nil {
			return nil, err
		}
		if flags.NArg() == 0 {
			return rest, nil
		}
		rest = append(rest, flags.Arg(0))
		args = flags.Args()[1:]
	}
}

// runSync runs the Granola sync of the Obsidian vault, then redacts the meetings with `redact`.
func runSync(ctx context.Context, vault string, redact bool, options redactOptions, log io.Writer) error {
	fmt.Fprintf(log, "[info] Syncing Granola in the %s vault...\n", vault)
	syncCtx, cancel := context.WithTimeout(ctx, syncTimeout)
	defer cancel()
	start := time.Now()
	if err := syncGranola(syncCtx, vault); err != nil {
		return err
	}
	changed, err := changedSince(options.dir, start)
	if err != nil {
		return err
	}
	fmt.Fprintf(log, "[info] Granola synced %d meeting file(s); a failed sync only shows as an Obsidian notice.\n", changed)
	if !redact {
		return nil
	}
	return runRedact(ctx, options, nil, log)
}

// changedSince counts the `.md` files of the folder modified since `start`.
func changedSince(dir string, start time.Time) (int, error) {
	files, err := filepath.Glob(filepath.Join(dir, "*.md"))
	if err != nil {
		return 0, err
	}
	count := 0
	for _, file := range files {
		info, err := os.Stat(file)
		if err != nil {
			return 0, err
		}
		if !info.ModTime().Before(start) {
			count++
		}
	}
	return count, nil
}

// runRedact redacts the given meeting files, or every `.md` file of the meetings folder, newest first, skipping
// those already redacted unless `force`.
func runRedact(ctx context.Context, options redactOptions, files []string, log io.Writer) error {
	if len(files) == 0 {
		found, err := filepath.Glob(filepath.Join(options.dir, "*.md"))
		if err != nil {
			return err
		}
		// Newest first: the names start with the meeting's timestamp.
		slices.Sort(found)
		slices.Reverse(found)
		files = found
	}
	if options.model == "" {
		model, err := taskModel(modelTask)
		if err != nil {
			return err
		}
		options.model = model
	}
	client := newOllama(options.ollama)
	if err := client.check(ctx); err != nil {
		return err
	}
	for _, file := range files {
		if err := redactFile(ctx, client, options, file, log); err != nil {
			return err
		}
	}
	return nil
}

// redactFile redacts the meeting file, see `runRedact`, showing the diff; with `dryRun`, only shows it.
func redactFile(ctx context.Context, client ollama, options redactOptions, file string, log io.Writer) error {
	content, err := os.ReadFile(file)
	if err != nil {
		return err
	}
	original := parseDocument(string(content))
	if !options.force && original.isRedacted() {
		return nil
	}
	name := filepath.Base(file)
	fmt.Fprintf(log, "[info] Checking %s with %s...\n", name, options.model)
	numbers := map[int]bool{}
	for _, chunk := range chunks(original, chunkSize) {
		found, err := client.personalSentences(ctx, options.model, chunk)
		if err != nil {
			return err
		}
		for _, number := range found {
			numbers[number] = true
		}
	}
	redacted, count := redact(original, numbers, options.model, time.Now())
	if count > 0 {
		if err := showDiff(file, redacted.String()); err != nil {
			return err
		}
	}
	if options.dryRun {
		fmt.Fprintf(log, "[info] Would redact %d sentence(s) of %s.\n", count, name)
		return nil
	}
	// Writing in place keeps the file's mode and links.
	if err := os.WriteFile(file, []byte(redacted.String()), 0o644); err != nil {
		return err
	}
	fmt.Fprintf(log, "[info] Redacted %d sentence(s) of %s.\n", count, name)
	return nil
}

// showDiff prints the colored diff of the redaction of `file`, without its header.
func showDiff(file string, redacted string) error {
	work, err := os.MkdirTemp("", "meetings-redact")
	if err != nil {
		return err
	}
	defer os.RemoveAll(work)
	target := filepath.Join(work, "redacted")
	if err := os.WriteFile(target, []byte(redacted), 0o600); err != nil {
		return err
	}
	// `git diff` fails when the files differ, which they do.
	output, _ := exec.Command("git", "--no-pager", "diff", "--no-index", "--color", "--unified=0", "--", file, target).Output()
	header := strings.SplitAfterN(string(output), "\n", 5)
	if len(header) == 5 {
		_, err = fmt.Fprint(os.Stdout, header[4])
	}
	return err
}

// taskModel returns the Ollama model of the task in `~/.config/ollama/models.yaml`, as `_agent_model` does.
func taskModel(task string) (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	file := filepath.Join(home, ".config", "ollama", "models.yaml")
	content, err := os.ReadFile(file)
	if err != nil {
		return "", err
	}
	var models struct {
		Tasks map[string]string `yaml:"tasks"`
	}
	if err := yaml.Unmarshal(content, &models); err != nil {
		return "", fmt.Errorf("%s: %w", file, err)
	}
	model := models.Tasks[task]
	if model == "" {
		return "", fmt.Errorf("no model for the task %s in %s", task, file)
	}
	return model, nil
}
