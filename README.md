# Memory Stack

A 5-layer memory architecture for Claude Code that gives it persistent state across sessions, live git context, behavioral learning, pre-action safety gates, and optional knowledge base mounting. Instead of starting every session from zero, Claude sees where you left off, what patterns to follow, and what actions are blocked — before you type a word.

**[Full Architecture Docs →](https://memory-stack-docs.surge.sh)**

## What's New in v1.1

- **Replaced Hindsight** (Docker + Anthropic API) with **local hybrid recall**
- `recall.py`: LLM-enriched at write time, fast keyword match at read time
- **No Docker. No external APIs. No additional API keys.**
- CLAUDE.md now includes RECALL section for session-end enrichment
- Near-semantic-search quality with zero runtime LLM cost

## Architecture

```
+-------------------------------------------------------------------+
|                        Claude Code Session                         |
+-------------------------------------------------------------------+
|                                                                     |
|  Layer 1: CLAUDE.md            Permanent rules & preferences        |
|  Layer 2: primer.md            Session state & current task         |
|  Layer 3: Git Context          Branch, commits, modified files      |
|  Layer 4: Local Recall         Hybrid behavioral memory             |
|  Layer 5: Obsidian             Knowledge base mount (optional)      |
|                                                                     |
|  Gates:   gates.json           Pre-action safety blocks             |
|           gate-log.json        Activation audit trail               |
|           failures.json        Auto-promotion from corrections      |
|                                                                     |
+-------------------------------------------------------------------+
|  Hooks:   SessionStart    -->  inject git + recall + vault          |
|           PreToolUse      -->  check gates (global + project)       |
|           PostCompact     -->  re-inject lost context               |
|           SessionEnd      -->  store enriched session + failures    |
+-------------------------------------------------------------------+
```

## Quick Start

```bash
git clone https://github.com/nestflux/memory-stack.git
cd memory-stack
./setup.sh
```

Start a new Claude Code session. The memory stack is active.

## Requirements

- Claude Code (any version with hooks support)
- Python 3
- Git
- No Docker. No external APIs. No additional API keys.

## What Each Layer Does

### Layer 1: CLAUDE.md (Global Rules)

Lives at `~/.claude/CLAUDE.md`. Contains permanent behavior rules, preferences, workflow guidelines, and the RECALL section that tells Claude Code how to write enriched session payloads. Loaded automatically at session start as part of the system prompt.

### Layer 2: primer.md (Session State)

Lives at `~/.claude/primer.md`. Tracks the active project, what you're currently working on, what was completed, the exact next step, and any blockers. Rewrites itself after every completed task, so if your terminal crashes, Claude picks up where you left off.

The "Currently Working On" field updates at the start of each task (before work begins), providing crash-safe state tracking.

### Layer 3: Git Context (SessionStart Hook)

Injected fresh at every session start. Includes: current branch, last 5 commits, modified files, and any `.claude-memory.md` commit log. Re-injected after context compaction so it survives `/compact`.

### Layer 4: Local Recall (Hybrid Behavioral Memory)

The novel part. Traditional approaches use an LLM at query time (expensive, needs API credits). We use the LLM at **write time** instead — Claude Code is already running when the session ends, so generating enriched metadata costs nothing extra.

**At write time (session end):** Claude Code generates themes, concepts, and aliases. Aliases bridge vocabulary gaps — if you fixed a "subscription check" bug, Claude also writes aliases like "billing", "payment", "plan gating". A future session about "billing issues" matches even though "billing" never appeared in the original work.

**At read time (session start):** A Python script does fast weighted keyword matching — no LLM needed:

| Field | Weight | Purpose |
|-------|--------|---------|
| Themes | 2.0x | Broad intent matching ("bug fix", "deployment") |
| Concepts | 1.5x | Specific technical matching ("Supabase RLS") |
| Aliases | 1.5x | Vocabulary bridging ("billing" → "subscription") |
| Keywords | 1.0x | Exact term matching (file names, functions) |
| Summary | 0.5x | Fallback broad matching |

Plus: recency boost (recent sessions rank higher) and lesson bonus (sessions with corrections are more valuable).

### Layer 5: Obsidian (Optional)

Mounts your Obsidian vault (or any directory) as additional context via the `--add-dir` flag. Detected via the `OBSIDIAN_VAULT` environment variable or a shell alias.

### Gates (Pre-Action Safety)

Every tool call passes through the gate system before execution. Gates pattern-match against tool inputs and can block or warn. The system checks two files:

1. **Global gates** at `~/.claude/gates.json` — apply to all projects
2. **Project gates** at `.claude/gates.json` (relative to git root) — apply only to that project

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

### Auto-Promotion

When the same correction appears 3+ times in `tasks/lessons.md`, the session-end hook automatically promotes it to a warning gate. Claude learns from repeated mistakes without manual intervention.

## Setting Up Obsidian (Optional)

Run the setup script and enter your vault path when prompted, or configure manually:

```bash
# Add to ~/.zshrc or ~/.bashrc
export OBSIDIAN_VAULT="/path/to/your/vault"
alias claude='claude --add-dir "/path/to/your/vault"'
```

## Enriched Session Payload

At session end, Claude Code writes an enriched payload that dramatically improves future recall:

```json
{
  "project": "my-project",
  "branch": "main",
  "summary": "Fixed JSearch employment type mapping, added Discover Jobs button",
  "themes": ["bug fix", "feature", "API integration", "job discovery"],
  "concepts": ["JSearch API", "employment types", "Edge Functions"],
  "aliases": ["job search", "rapid api", "FULLTIME", "search trigger"],
  "lessons": ["JSearch expects FULLTIME not full_time"],
  "files_touched": ["discovery.ts", "jobs.ts", "jobs/page.tsx"],
  "keywords": ["jsearch", "discovery", "employment", "mapping"]
}
```

The session-end hook reads this file and stores it. If Claude Code doesn't write the payload (crash, force-close), the hook falls back to basic git-derived metadata.

## Updating

Run `./setup.sh` again. It will:
- Back up existing files to `~/.claude/backups/[timestamp]/`
- Update hook scripts, recall engine, and skill
- Preserve your CLAUDE.md, primer.md, gates.json, and session history
- Report what changed

## Uninstalling

```bash
cd memory-stack
./uninstall.sh
```

This removes hooks, recall engine, skill, and tracker files. It preserves your CLAUDE.md, primer.md, gates.json, session history, and backups.

## File Layout

```
~/.claude/
  CLAUDE.md                  # Layer 1: Global rules + recall instructions
  primer.md                  # Layer 2: Session state (auto-rewrites)
  settings.json              # Hook configuration
  gates.json                 # Global pre-action gates
  failures.json              # Failure counter for auto-promotion
  gate-log.json              # Gate activation audit log
  memory-stack.version       # Installed version
  hooks/
    session-start.sh         # Layers 3+4+5: git + recall + obsidian
    session-end.sh           # Layer 4: enriched retain + failure tracking
    post-compact.sh          # Re-injection after /compact
    pre-action-gate.sh       # Gate checking (global + project)
  recall/
    recall.py                # Hybrid recall engine
    sessions.json            # Session store (max 200 entries)
    pending-retain.json      # Enriched payload (written by Claude Code)
  skills/
    memory-stack/SKILL.md    # Interactive skill for Claude Code
  backups/
    YYYY-MM-DD_HHMMSS/       # Auto-backup before each setup run
```

## License

MIT
