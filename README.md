# Memory Stack

A 5-layer memory architecture for Claude Code that gives it persistent state across sessions, live git context, behavioral learning, pre-action safety gates, and optional knowledge base mounting. Instead of starting every session from zero, Claude sees where you left off, what patterns to follow, and what actions are blocked -- before you type a word.

## Architecture

```
+-------------------------------------------------------------------+
|                        Claude Code Session                         |
+-------------------------------------------------------------------+
|                                                                     |
|  Layer 1: CLAUDE.md            Permanent rules & preferences        |
|  Layer 2: primer.md            Session state & current task         |
|  Layer 3: Git Context          Branch, commits, modified files      |
|  Layer 4: Hindsight            Behavioral learning (optional)       |
|  Layer 5: Obsidian             Knowledge base mount (optional)      |
|                                                                     |
|  Gates:   gates.json           Pre-action safety blocks             |
|           gate-log.json        Activation audit trail               |
|           failures.json        Auto-promotion from corrections      |
|                                                                     |
+-------------------------------------------------------------------+
|  Hooks:   SessionStart    -->  inject git + hindsight + vault       |
|           PreToolUse      -->  check gates (global + project)       |
|           PostCompact     -->  re-inject lost context               |
|           SessionEnd      -->  store summary + track failures       |
+-------------------------------------------------------------------+
```

## Quick Start

```bash
git clone https://github.com/YOUR_USER/memory-stack.git
cd memory-stack
./setup.sh
```

Start a new Claude Code session. The memory stack is active.

## What Each Layer Does

### Layer 1: CLAUDE.md (Global Rules)

Lives at `~/.claude/CLAUDE.md`. Contains permanent behavior rules, preferences, and workflow guidelines that apply to every project. Loaded automatically at session start as part of the system prompt.

### Layer 2: primer.md (Session State)

Lives at `~/.claude/primer.md`. Tracks the active project, what you're currently working on, what was completed, the exact next step, and any blockers. Rewrites itself after every completed task, so if your terminal crashes, Claude picks up where you left off.

The "Currently Working On" field updates at the start of each task (before work begins), providing crash-safe state tracking.

### Layer 3: Git Context (SessionStart Hook)

Injected fresh at every session start. Includes: current branch, last 5 commits, modified files, and any `.claude-memory.md` commit log. Re-injected after context compaction so it survives `/compact`.

### Layer 4: Hindsight (Optional, Requires Docker)

Stores session summaries in a local vector database. On session start, recalls behavioral patterns and corrections from past sessions. On session end, stores an enriched summary including diff stats, new lessons, and gate activations.

### Layer 5: Obsidian (Optional)

Mounts your Obsidian vault (or any directory) as additional context via the `--add-dir` flag. Detected via the `OBSIDIAN_VAULT` environment variable or a shell alias.

### Gates (Pre-Action Safety)

Every tool call passes through the gate system before execution. Gates pattern-match against tool inputs and can block or warn. The system checks two files:

1. **Global gates** at `~/.claude/gates.json` -- apply to all projects
2. **Project gates** at `.claude/gates.json` (relative to git root) -- apply only to that project

All gate activations are logged to `~/.claude/gate-log.json` for audit.

## Default Gates

| Gate | Tool | Action | What It Catches |
|------|------|--------|-----------------|
| no-force-push | Bash | block | `git push --force` |
| no-rm-rf-root | Bash | block | `rm -rf /` or `rm -rf ~` |
| no-credentials-in-files | Write/Edit | block | API keys, secrets in code |
| no-git-reset-hard | Bash | warn | `git reset --hard` |
| no-git-add-all | Bash | block | `git add -A` or `git add .` |

## Adding Custom Gates

### Via the Skill

In a Claude Code session:

```
/memory-stack gates add block Bash "drop table" -- prevent DROP TABLE in bash
```

### Manually

Edit `~/.claude/gates.json` (global) or `.claude/gates.json` (project-level):

```json
{
  "name": "no-drop-table",
  "tool": "Bash",
  "pattern": "DROP\\s+TABLE",
  "level": "block",
  "message": "DROP TABLE blocked. Use migrations instead.",
  "enabled": true
}
```

### Project-Level Gates

Create `.claude/gates.json` in your project root with the same format as the global file. These gates are checked after global gates and only apply when working in that project. Useful for project-specific constraints like blocking certain environment variable names or enforcing stack rules.

### Auto-Promotion

When the same correction appears 3+ times in `tasks/lessons.md`, the session-end hook automatically promotes it to a warning gate. This means Claude learns from repeated mistakes without manual intervention.

## Setting Up Obsidian (Optional)

Run the setup script and enter your vault path when prompted, or configure manually:

```bash
# Add to ~/.zshrc or ~/.bashrc
export OBSIDIAN_VAULT="/path/to/your/vault"
alias claude='claude --add-dir "/path/to/your/vault"'
```

The session-start hook detects the vault via the environment variable or by scanning shell rc files for the `--add-dir` flag.

## Setting Up Hindsight (Optional)

Requires Docker and an Anthropic API key:

```bash
# Set your API key
export ANTHROPIC_API_KEY="your-key"

# Run the container
docker run -d --name hindsight -p 8888:8888 \
  -e ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY" \
  ghcr.io/anthropics/hindsight:latest

# Create the memory bank
curl -X POST http://localhost:8888/v1/default/banks \
  -H 'Content-Type: application/json' \
  -d '{"name": "claude-sessions", "description": "Claude Code session memory"}'
```

The hooks gracefully degrade without Hindsight -- no errors, just skipped recall/retain.

## Updating

Run `./setup.sh` again. It will:
- Back up existing files to `~/.claude/backups/[timestamp]/`
- Update hook scripts and the skill
- Preserve your CLAUDE.md, primer.md, and gates.json
- Report what changed

## Uninstalling

```bash
cd memory-stack
./uninstall.sh
```

This removes hooks, skill, and tracker files. It preserves your CLAUDE.md, primer.md, gates.json, and backups.

## File Layout

```
~/.claude/
  CLAUDE.md                  # Layer 1: Global rules
  primer.md                  # Layer 2: Session state
  settings.json              # Hook configuration
  gates.json                 # Global pre-action gates
  failures.json              # Failure counter for auto-promotion
  gate-log.json              # Gate activation audit log
  memory-stack.version       # Installed version
  hooks/
    session-start.sh         # Layers 3+4+5: git + hindsight + obsidian
    session-end.sh           # Layer 4: enriched retain + failure tracking
    post-compact.sh          # Re-injection after /compact
    pre-action-gate.sh       # Gate checking (global + project)
  skills/
    memory-stack/SKILL.md    # Interactive skill for Claude Code
  backups/
    YYYY-MM-DD_HHMMSS/       # Auto-backup before each setup run
```

## License

MIT
