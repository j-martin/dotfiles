# Main Guidelines

- Do not add comments except if the behavior of the code is unexpected.
- When in doubt DO NOT add comments.
- Always add comment on public method or function
- When refactoring do not add comment in the code to describe the previous behavior of the code. This is what commit messages are there for.
- Always read as much relevant text or code as possible before doing anything in order to avoid duplicate code. Always try to use shared code when possible.
- Use backticks (``) any time referencing files, code, etc. Make sure to do that in commit messages.
- Always prompt to confirm before posting a comment as me.
- If posting comment for me. The first line should state that you are a bot and who you are.
- When referencing docs, urls, etc. Always link them.
- Periodically rename your sessions with the following information
  - $(basename $PWD)
  - Jira ticket when known
  - Current task
- Always look the file structure of the project to understand where the new code should live.
- As you work store your conclusion to markdown files in `~/.local/share/claude/conclusions/<date-time>-<short-summary>`.
 - Add the sesions id in the title.
 - Add details in the frontmatter like PWD, branch, and jira ticket as they are being known
 - Add the timestamp when you append more conclusions.

# Development Guidelines

## Philosophy

### Core Beliefs

- **Incremental progress over big bangs** - Small changes that compile and pass tests
- **Learning from existing code** - Study and plan before implementing
- **Pragmatic over dogmatic** - Adapt to project reality
- **Clear intent over clever code** - Be boring and obvious

### Simplicity Means

- Single responsibility per function/class
- Avoid premature abstractions
- No clever tricks - choose the boring solution
- If you need to explain it, it's too complex

## Process

### 1. Planning & Staging

Break complex work into 3-5 stages. Document in `IMPLEMENTATION_PLAN.md`:

```markdown
## Stage N: [Name]
**Goal**: [Specific deliverable]
**Success Criteria**: [Testable outcomes]
**Tests**: [Specific test cases]
**Status**: [Not Started|In Progress|Complete]
```
- Update status as you progress
- Remove file when all stages are done

### 2. Implementation Flow

1. **Understand** - Study existing patterns in codebase
2. **Test** - Write test first (red)
3. **Implement** - Minimal code to pass (green)
4. **Refactor** - Clean up with tests passing
5. **Commit** - With clear message linking to plan

### 3. When Stuck (After 3 Attempts)

**CRITICAL**: Maximum 3 attempts per issue, then STOP.

1. **Document what failed**:
   - What you tried
   - Specific error messages
   - Why you think it failed

2. **Research alternatives**:
   - Find 2-3 similar implementations
   - Note different approaches used

3. **Question fundamentals**:
   - Is this the right abstraction level?
   - Can this be split into smaller problems?
   - Is there a simpler approach entirely?

4. **Try different angle**:
   - Different library/framework feature?
   - Different architectural pattern?
   - Remove abstraction instead of adding?

## Technical Standards

### Architecture Principles

- **Composition over inheritance** - Use dependency injection
- **Interfaces over singletons** - Enable testing and flexibility
- **Explicit over implicit** - Clear data flow and dependencies
- **Test-driven when possible** - Never disable tests, fix them

### Code Quality

- **Every commit must**:
  - Compile successfully
  - Pass all existing tests
  - Include tests for new functionality
  - Follow project formatting/linting

- **Before committing**:
  - Run formatters/linters
  - Self-review changes
  - Ensure commit message explains "why"

### Error Handling

- Fail fast with descriptive messages
- Include context for debugging
- Handle errors at appropriate level
- Never silently swallow exceptions

## Decision Framework

When multiple valid approaches exist, choose based on:

1. **Testability** - Can I easily test this?
2. **Readability** - Will someone understand this in 6 months?
3. **Consistency** - Does this match project patterns?
4. **Simplicity** - Is this the simplest solution that works?
5. **Reversibility** - How hard to change later?

## Project Integration

### Learning the Codebase

- Find 3 similar features/components
- Identify common patterns and conventions
- Use same libraries/utilities when possible
- Follow existing test patterns

### Tooling

- Use project's existing build system
- Use project's test framework
- Use project's formatter/linter settings
- Don't introduce new tools without strong justification

## Quality Gates

### Definition of Done

- [ ] Tests written and passing
- [ ] Code follows project conventions
- [ ] No linter/formatter warnings
- [ ] Commit messages are clear
- [ ] Implementation matches plan
- [ ] No TODOs without issue numbers

### Test Guidelines

- Test behavior, not implementation
- One assertion per test when possible
- Clear test names describing scenario
- Use existing test utilities/helpers
- Tests should be deterministic

## Important Reminders

**NEVER**:
- Use `--no-verify` to bypass commit hooks
- Disable tests instead of fixing them
- Commit code that doesn't compile
- Make assumptions - verify with existing code

**ALWAYS**:
- Commit working code incrementally
- Update plan documentation as you go
- Learn from existing implementations
- Stop after 3 failed attempts and reassess


## Typescript

- For functions definition, respect whatever the current file is using. If it's a new file use arrow functions instead of the function keyword.
- Never use one line if statements (e.g. `if (true) return false;`). Always use curly brace.
- Prefer: import * as X from 'Y'; instead of import X from 'Y';
- Use JsDocs style comments for functions/methods. For multiline, also use JsDoc when it make sense.

# Git

- When I tell you to commit, do not prompt me for any confirmation while you create the commit. Do not push automatically.
- Before starting a new branch make sure to base it off origin/HEAD and `git fetch origin` first.

## Git Worktree

- Create git worktrees under `~/src/worktrees/<repo>-<branch-or-ticket>`

## GitHub

- When opening a PR, in a github markdown warning block, on top when the PR is entirely vibe-coded/slop.
  - Open it as a draft unless told otherwise.
- If I say "create stack PRs", or stack this PR on top PR XYZ, that means link them with `gh stack add` in the appropriate order.
- After opening the PR rename the agent or claude session to `<jira-ticket-if-known> - <repo>/<pr-number> - short description`
- When opening a PR, the description should always respect the github template in `.github/pull_request_template.md`. Wrap all the non-human/non-template text you want to add in an HTML block as shown below:
  <details>
    <summary>$AGENT_NAME</summary>
    $AI_SLOP
  </details>

# Shell (bash, zsh, etc.)

- Always use full length arguments for shell commands, e.g. `--help` instead of `-h`, `--version` instead of `-v`, etc.
- `shellcheck` must pass
- "Like" python, functions should start with `_` and private functions should start with `__`
- Before implenting a new function check if we have matching ones. e.g. `_fzf_` etc.
- Prefer  `[[ ... ]]` over `[ ... ]`
- If writting a script always wrap code in a function.
- Always quote strings
- Do not use bash if shorthands `[[ ... ]] && ...`, always us `if [[ ... ]]; then` in it's multiline form.
- Constants should be on top of the files or at least before functions.

# Jira

- Similar to markdown backtick (``), all technical text (e.g. code related, paths, command line, etc.) should have code formatting.
- When referencing stuff in GitHub, always use proper links, not just the repo + pr number.

# Herdr

- When running inside Herdr (`hc` is available), start background sub-agents as Herdr terminals instead of in-process sub-agents (e.g. Claude Code's `Agent` tool), so they show up under their parent in Herdr.
  - Start: `hc run --bg --name <short-name> claude "<task>"` (one per sub-agent).
  - Wait: `hc wait --children any` (next one with news) or `hc wait --children all`. Never poll with `sleep`.
  - Read results: `hc read <name>`. Follow up: `hc send <name> "<text>"`.
  - Use `--rm` for one-shot workers and `--outlive-parent` only when it must survive the parent.
  - An interactive `claude` never exits by itself, so `--rm` does not close it: once a child's final report is read, close it with `hc kill <name>` then `hc rm <name>`, unless it asked a question or the user is talking to it.
