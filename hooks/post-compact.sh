#!/bin/bash
# Fires after context compaction — re-injects critical layers
# Layers 1-2 (CLAUDE.md, primer.md) survive compaction (system prompt)
# Layers 3-4 (git context, recall) live in conversation and get compacted
# This hook re-injects them

RECALL_PY="$HOME/.claude/recall/recall.py"

echo "## Post-Compaction Re-injection"
echo ""

# Re-inject git context (Layer 3)
PROJECT=""
BRANCH=""
GIT_CONTEXT=""
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  BRANCH=$(git branch --show-current 2>/dev/null)
  PROJECT=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")
  echo "### Git (re-injected)"
  echo "**Branch:** $BRANCH"
  echo "**Last 3 commits:**"
  git log --oneline -3 2>/dev/null
  MODIFIED=$(git status --short 2>/dev/null)
  if [ -n "$MODIFIED" ]; then
    echo "**Modified:** $MODIFIED"
  fi
  echo ""
  GIT_CONTEXT="$PROJECT $BRANCH $MODIFIED"
fi

# Re-inject recall patterns (Layer 4)
if [ -f "$RECALL_PY" ]; then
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
    echo "### Recall Patterns (re-injected)"
    echo "$PATTERNS"
    echo ""
  fi
fi

# Re-inject active gates as reminders (global + project)
GATE_FILES="$HOME/.claude/gates.json"
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null)
  if [ -f "$REPO_ROOT/.claude/gates.json" ]; then
    GATE_FILES="$GATE_FILES $REPO_ROOT/.claude/gates.json"
  fi
fi

GATE_LIST=$(python3 -c "
import json, sys
files = '${GATE_FILES}'.split()
for gf in files:
    try:
        with open(gf) as f:
            gates = json.load(f)
        for g in gates.get('gates', []):
            if g.get('enabled', True) and g.get('level') == 'block':
                print(f'- BLOCKED: {g[\"message\"]}')
    except: pass
" 2>/dev/null)

if [ -n "$GATE_LIST" ]; then
  echo "### Active Gates (enforced by hooks)"
  echo "$GATE_LIST"
  echo ""
fi

exit 0
