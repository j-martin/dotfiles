package main

import (
	"context"
	"errors"
	"fmt"
	"os/exec"
	"strings"
)

// granolaSyncCode runs the Granola Sync plugin's own sync in Obsidian. The plugin shows its errors as notices without
// failing, so a failed sync only shows in Obsidian. Code with `await` runs as an async function body: without a
// `return`, the CLI prints `(no output)`.
const granolaSyncCode = `const plugin = app.plugins.plugins["granola-sync"];
if (!plugin) { throw new Error("the granola-sync plugin is not enabled"); }
await plugin.sync();
return "synced"`

// syncGranola runs the Granola Sync plugin of the Obsidian vault `vault` with the Obsidian CLI, waiting for it to
// finish.
func syncGranola(ctx context.Context, vault string) error {
	output, err := exec.CommandContext(ctx, "obsidian", "vault="+vault, "eval", "code="+granolaSyncCode).CombinedOutput()
	if errors.Is(ctx.Err(), context.DeadlineExceeded) {
		return fmt.Errorf("the Granola sync of the %s vault did not finish in time", vault)
	}
	if err != nil {
		return fmt.Errorf("obsidian failed to sync Granola in the %s vault: %w: %s", vault, err, output)
	}
	_, err = parseEvalOutput(string(output))
	return err
}

// parseEvalOutput returns the result of an `obsidian eval`, printed as `=> <result>`. The command succeeds even when
// the code throws, printing `Error: <message>`.
func parseEvalOutput(output string) (string, error) {
	output = strings.TrimSpace(output)
	if result, found := strings.CutPrefix(output, "=> "); found {
		return result, nil
	}
	return "", fmt.Errorf("obsidian failed to sync Granola: %s", output)
}
