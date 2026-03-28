#!/bin/bash
# Layer 3+4+5: Fires on every Claude Code session start
# Injects git context + Local Recall patterns + Obsidian vault check

RECALL_PY="$HOME/.claude/recall/recall.py"

echo "## Live Context (auto-injected)"
echo ""

# --- Layer 3: Git context ---
BRANCH=""
PROJECT=""
GIT_CONTEXT=""
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  BRANCH=$(git branch --show-current 2>/dev/null)
  PROJECT=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")
  echo "### Git Status"
  echo "**Branch:** $BRANCH"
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
  # Build context string for recall query
  RECENT_COMMITS=$(git log --oneline -5 2>/dev/null)
  GIT_CONTEXT="$PROJECT $BRANCH $MODIFIED $RECENT_COMMITS"
fi

# --- Layer 4: Local Recall ---
if [ -f "$RECALL_PY" ]; then
  # Build query from project name, branch, and recent git activity
  QUERY_ARGS=""
  [ -n "$PROJECT" ] && QUERY_ARGS="$PROJECT"
  [ -n "$BRANCH" ] && QUERY_ARGS="$QUERY_ARGS $BRANCH"

  PATTERNS=""
  if [ -n "$GIT_CONTEXT" ]; then
    PATTERNS=$(echo "$GIT_CONTEXT" | python3 "$RECALL_PY" recall $QUERY_ARGS 2>/dev/null)
  elif [ -n "$QUERY_ARGS" ]; then
    PATTERNS=$(python3 "$RECALL_PY" recall $QUERY_ARGS 2>/dev/null)
  fi

  if [ -n "$PATTERNS" ]; then
    echo "### Recall — Relevant Past Sessions"
    echo "$PATTERNS"
    echo ""
  fi
fi

# --- Layer 5: Obsidian vault detection ---
if [ -n "${OBSIDIAN_VAULT:-}" ]; then
  if [ -d "$OBSIDIAN_VAULT" ]; then
    echo "### Obsidian Vault: $OBSIDIAN_VAULT (mounted)"
    echo ""
  else
    echo "### Obsidian vault configured but not found at $OBSIDIAN_VAULT"
    echo ""
  fi
else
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
