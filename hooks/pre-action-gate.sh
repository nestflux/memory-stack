#!/bin/bash
# Pre-Action Gate -- blocks known-bad patterns before tool execution
# Checks global gates (~/.claude/gates.json) + project gates (.claude/gates.json)
# Exit 0 = allow, Exit 2 = block
# Logs all gate activations to ~/.claude/gate-log.json

GLOBAL_GATES="$HOME/.claude/gates.json"
GATE_LOG="$HOME/.claude/gate-log.json"

# Find project-level gates (relative to git root)
PROJECT_GATES=""
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null)
  if [ -f "$REPO_ROOT/.claude/gates.json" ]; then
    PROJECT_GATES="$REPO_ROOT/.claude/gates.json"
  fi
fi

# Need at least one gates file
[ ! -f "$GLOBAL_GATES" ] && [ -z "$PROJECT_GATES" ] && exit 0

INPUT=$(cat)

RESULT=$(echo "$INPUT" | python3 -c "
import json, sys, re, os
from datetime import datetime

try:
    hook_input = json.load(sys.stdin)
except:
    sys.exit(0)

tool = hook_input.get('tool_name', '')
tool_input = json.dumps(hook_input.get('tool_input', {}))

# Load and merge gates from global + project
all_gates = []

global_path = os.path.expanduser('~/.claude/gates.json')
if os.path.isfile(global_path):
    try:
        with open(global_path) as f:
            data = json.load(f)
        all_gates.extend(data.get('gates', []))
    except: pass

project_path = '${PROJECT_GATES}'
if project_path and os.path.isfile(project_path):
    try:
        with open(project_path) as f:
            data = json.load(f)
        all_gates.extend(data.get('gates', []))
    except: pass

gate_log_path = os.path.expanduser('~/.claude/gate-log.json')

for gate in all_gates:
    if not gate.get('enabled', True):
        continue
    tool_pattern = gate.get('tool', '*')
    if tool_pattern != '*' and tool_pattern != tool:
        if not re.search(tool_pattern, tool):
            continue
    input_pattern = gate.get('pattern', '')
    if input_pattern and not re.search(input_pattern, tool_input, re.IGNORECASE):
        continue
    level = gate.get('level', 'warn')
    message = gate.get('message', 'Blocked by gate')
    gate_name = gate.get('name', 'unknown')

    # Log the gate activation
    try:
        if os.path.isfile(gate_log_path):
            with open(gate_log_path) as f:
                log_data = json.load(f)
        else:
            log_data = {'log': []}

        # Truncate tool_input for snippet
        snippet = tool_input[:120] if len(tool_input) > 120 else tool_input

        log_data['log'].append({
            'timestamp': datetime.now().isoformat(timespec='seconds'),
            'gate': gate_name,
            'tool': tool,
            'level': level,
            'input_snippet': snippet
        })

        # Keep only last 100 entries
        log_data['log'] = log_data['log'][-100:]

        with open(gate_log_path, 'w') as f:
            json.dump(log_data, f, indent=2)
    except: pass

    if level == 'block':
        print(f'BLOCK|{message}')
    elif level == 'warn':
        print(f'WARN|{message}')
    sys.exit(0)

print('ALLOW|')
" 2>/dev/null)

ACTION=$(echo "$RESULT" | cut -d'|' -f1)
MESSAGE=$(echo "$RESULT" | cut -d'|' -f2-)

if [ "$ACTION" = "BLOCK" ]; then
    echo "GATE BLOCKED: $MESSAGE" >&2
    exit 2
elif [ "$ACTION" = "WARN" ]; then
    echo "GATE WARNING: $MESSAGE" >&2
fi

exit 0
