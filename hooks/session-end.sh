#!/bin/bash
# Layer 4: Fires on Claude Code session end
# 1. Stores session summary via local recall engine
#    NOTE: The enriched payload (themes, concepts, aliases) is written by
#    Claude Code BEFORE this hook fires, to: ~/.claude/recall/pending-retain.json
#    If that file exists, we use it. Otherwise, we build a basic payload from git.
# 2. Auto-tracks failures from lessons.md and promotes to gates after 3 occurrences

RECALL_PY="$HOME/.claude/recall/recall.py"
PENDING_FILE="$HOME/.claude/recall/pending-retain.json"
FAILURES_FILE="$HOME/.claude/failures.json"
GATES_FILE="$HOME/.claude/gates.json"
GATE_LOG_FILE="$HOME/.claude/gate-log.json"

# --- Build or use enriched retain payload ---
if [ -f "$PENDING_FILE" ] && [ -f "$RECALL_PY" ]; then
  # Claude Code already wrote the enriched payload — use it directly
  python3 "$RECALL_PY" retain < "$PENDING_FILE" 2>/dev/null
  rm -f "$PENDING_FILE"
elif [ -f "$RECALL_PY" ]; then
  # Fallback: build basic payload from git context (no LLM enrichment)
  BRANCH=""
  LAST_COMMIT=""
  DIFF_STAT=""
  FILES_CHANGED=""
  PROJECT=""
  FILES_LIST="[]"

  if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    BRANCH=$(git branch --show-current 2>/dev/null)
    PROJECT=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")
    LAST_COMMIT=$(git log -1 --pretty='%s' 2>/dev/null)
    DIFF_STAT=$(git diff --stat HEAD~1 2>/dev/null | head -10)
    FILES_CHANGED=$(git diff --name-only HEAD~1 2>/dev/null | head -20)
    # Build JSON array of files
    FILES_LIST=$(echo "$FILES_CHANGED" | python3 -c "
import sys, json
files = [l.strip() for l in sys.stdin if l.strip()]
print(json.dumps(files))
" 2>/dev/null || echo "[]")
  fi

  # Collect today's lessons
  LESSONS="[]"
  TODAY=$(date +%Y-%m-%d)
  LESSONS_DIR="$HOME/.claude/projects"
  if [ -d "$LESSONS_DIR" ]; then
    LESSONS=$(find "$LESSONS_DIR" -name "lessons.md" 2>/dev/null | while read LFILE; do
      grep "\[$TODAY\]" "$LFILE" 2>/dev/null
    done | python3 -c "
import sys, json
lines = [l.strip() for l in sys.stdin if l.strip()]
print(json.dumps(lines))
" 2>/dev/null || echo "[]")
  fi

  # Summarize gate activations
  GATE_SUMMARY=""
  if [ -f "$GATE_LOG_FILE" ]; then
    GATE_SUMMARY=$(python3 -c "
import json
try:
    with open('$GATE_LOG_FILE') as f:
        data = json.load(f)
    entries = data.get('log', [])
    if entries:
        blocks = sum(1 for e in entries if e.get('level') == 'block')
        warns = sum(1 for e in entries if e.get('level') == 'warn')
        parts = []
        if blocks: parts.append(f'{blocks} blocked')
        if warns: parts.append(f'{warns} warned')
        print(', '.join(parts))
except: pass
" 2>/dev/null)
  fi

  # Build and pipe the basic payload
  python3 -c "
import json
payload = {
    'project': '''$PROJECT''',
    'branch': '''$BRANCH''',
    'summary': '''Session ended. Last commit: $LAST_COMMIT''',
    'themes': [],
    'concepts': [],
    'aliases': [],
    'lessons': $LESSONS,
    'gate_activations': '''$GATE_SUMMARY''',
    'diff_stat': '''$DIFF_STAT''',
    'files_touched': $FILES_LIST,
}
print(json.dumps(payload))
" 2>/dev/null | python3 "$RECALL_PY" retain 2>/dev/null
fi

# Clear gate log after storing
if [ -f "$GATE_LOG_FILE" ]; then
  echo '{"log":[]}' > "$GATE_LOG_FILE"
fi

# --- Auto-failure tracking ---
[ ! -f "$GATES_FILE" ] && exit 0
[ ! -f "$FAILURES_FILE" ] && echo '{"failures":{}}' > "$FAILURES_FILE"

python3 << 'PYEOF'
import json, re, os, sys

failures_file = os.path.expanduser("~/.claude/failures.json")
gates_file = os.path.expanduser("~/.claude/gates.json")

lessons_paths = []
projects_dir = os.path.expanduser("~/.claude/projects")
if os.path.isdir(projects_dir):
    for root, dirs, files in os.walk(projects_dir):
        if "lessons.md" in files:
            lessons_paths.append(os.path.join(root, "lessons.md"))

if not lessons_paths:
    sys.exit(0)

try:
    with open(failures_file) as f:
        data = json.load(f)
except:
    data = {"failures": {}}

try:
    with open(gates_file) as f:
        gates = json.load(f)
except:
    sys.exit(0)

changed = False
for lpath in lessons_paths:
    try:
        with open(lpath) as f:
            lines = f.readlines()
    except:
        continue

    for line in lines:
        m = re.match(r'\[([^\]]+)\]\s*\|\s*(.+?)\s*\|\s*(.+)', line.strip())
        if not m:
            continue

        lesson_date, mistake, rule = m.groups()
        key = re.sub(r'[^a-z0-9 ]', '', rule.lower()).strip()[:50]
        if not key:
            continue

        if key not in data["failures"]:
            data["failures"][key] = {"count": 0, "rule": rule.strip(), "mistake": mistake.strip(), "promoted": False}
        data["failures"][key]["count"] += 1
        changed = True

        if data["failures"][key]["count"] >= 3 and not data["failures"][key]["promoted"]:
            gate_name = "auto-" + key.replace(" ", "-")[:30]
            existing = [g for g in gates.get("gates", []) if g.get("name") == gate_name]
            if not existing:
                gates["gates"].append({
                    "name": gate_name,
                    "tool": "*",
                    "pattern": "",
                    "level": "warn",
                    "message": "Repeated mistake (3x): " + rule.strip()[:80],
                    "enabled": True,
                    "auto": True
                })
                data["failures"][key]["promoted"] = True

if changed:
    with open(failures_file, 'w') as f:
        json.dump(data, f, indent=2)
    with open(gates_file, 'w') as f:
        json.dump(gates, f, indent=2)

PYEOF

exit 0
