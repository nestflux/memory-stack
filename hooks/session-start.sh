#!/bin/bash
# Layer 3+4+5: Fires on every Claude Code session start
# Injects git context + Hindsight behavioral patterns + Obsidian vault check

HINDSIGHT_URL="${HINDSIGHT_URL:-http://localhost:8888}"

echo "## Live Context (auto-injected)"
echo ""

# --- Layer 3: Git context ---
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  echo "### Git Status"
  echo "**Branch:** $(git branch --show-current 2>/dev/null)"
  echo "**Last 5 commits:**"
  git log --oneline -5 2>/dev/null
  echo ""
  MODIFIED=$(git status --short 2>/dev/null)
  if [ -n "$MODIFIED" ]; then
    echo "**Modified files:**"
    echo "$MODIFIED"
    echo ""
  fi
  REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null)
  if [ -f "$REPO_ROOT/.claude-memory.md" ]; then
    echo "**Recent commit log:**"
    tail -10 "$REPO_ROOT/.claude-memory.md"
    echo ""
  fi
fi

# --- Layer 4: Hindsight recall ---
RECALL_JSON=$(curl -sf -m 5 -X POST "$HINDSIGHT_URL/v1/default/banks/claude-sessions/memories/recall" \
  -H 'Content-Type: application/json' \
  -d '{"query": "behavioral patterns, corrections, and preferences for Claude Code sessions"}' \
  2>/dev/null)

if [ -n "$RECALL_JSON" ] && [ "$RECALL_JSON" != "null" ]; then
  PATTERNS=$(echo "$RECALL_JSON" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    seen = set()
    for r in data.get('results', []):
        t = r.get('text', '')
        if t and t not in seen:
            seen.add(t)
            print(f'- {t}')
except: pass
" 2>/dev/null)

  if [ -n "$PATTERNS" ]; then
    echo "### Hindsight Behavioral Patterns"
    echo "$PATTERNS"
    echo ""
  fi
fi

# --- Layer 5: Obsidian vault detection ---
if [ -n "$OBSIDIAN_VAULT" ]; then
  if [ -d "$OBSIDIAN_VAULT" ]; then
    echo "### Obsidian Vault: $OBSIDIAN_VAULT (mounted)"
    echo ""
  else
    echo "### ⚠ Obsidian vault configured but not found at $OBSIDIAN_VAULT"
    echo ""
  fi
else
  # Fallback: check shell rc for --add-dir alias
  VAULT_PATH=""
  for RC_FILE in "$HOME/.zshrc" "$HOME/.bashrc"; do
    if [ -f "$RC_FILE" ]; then
      VAULT_PATH=$(grep -o '\-\-add-dir "[^"]*"' "$RC_FILE" 2>/dev/null | head -1 | sed 's/--add-dir "//;s/"$//')
      if [ -z "$VAULT_PATH" ]; then
        VAULT_PATH=$(grep -o "\-\-add-dir '[^']*'" "$RC_FILE" 2>/dev/null | head -1 | sed "s/--add-dir '//;s/'$//")
      fi
      [ -n "$VAULT_PATH" ] && break
    fi
  done
  if [ -n "$VAULT_PATH" ] && [ -d "$VAULT_PATH" ]; then
    echo "### Obsidian Vault: $VAULT_PATH (detected from shell alias)"
    echo ""
  fi
fi

# --- Version check ---
VERSION_FILE="$HOME/.claude/memory-stack.version"
if [ -f "$VERSION_FILE" ]; then
  echo "### Memory Stack v$(cat "$VERSION_FILE")"
  echo ""
fi

exit 0
