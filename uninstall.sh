#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Memory Stack Uninstaller
# Clean removal -- preserves user data (CLAUDE.md, primer.md, gates.json)
# ============================================================================

CLAUDE_DIR="$HOME/.claude"
HOOKS_DIR="$CLAUDE_DIR/hooks"
RECALL_DIR="$CLAUDE_DIR/recall"
SKILLS_DIR="$CLAUDE_DIR/skills/memory-stack"

# Colors
if [ -t 1 ]; then
	RED='\033[0;31m'
	GREEN='\033[0;32m'
	YELLOW='\033[1;33m'
	BOLD='\033[1m'
	NC='\033[0m'
else
	RED='' GREEN='' YELLOW='' BOLD='' NC=''
fi

info()  { echo -e "${GREEN}[OK]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!!]${NC} $1"; }

echo -e "${BOLD}Memory Stack Uninstaller${NC}"
echo ""
echo "This will remove:"
echo "  - Hook scripts from ~/.claude/hooks/"
echo "  - Hooks config from settings.json"
echo "  - Recall engine from ~/.claude/recall/"
echo "  - Skill from ~/.claude/skills/memory-stack/"
echo "  - gate-log.json, failures.json, memory-stack.version"
echo ""
echo "This will PRESERVE:"
echo "  - CLAUDE.md (your rules)"
echo "  - primer.md (your session state)"
echo "  - gates.json (your custom gates)"
echo "  - recall/sessions.json (your session history)"
echo "  - backups/ (your safety net)"
echo ""
echo -e "${BOLD}Continue? (yes/no)${NC}"
read -r CONFIRM

if [ "$CONFIRM" != "yes" ]; then
	echo "Uninstall cancelled."
	exit 0
fi

echo ""

# ============================================================================
# Remove hook scripts
# ============================================================================
REMOVED=0

for HOOK in session-start.sh session-end.sh post-compact.sh pre-action-gate.sh; do
	if [ -f "$HOOKS_DIR/$HOOK" ]; then
		rm "$HOOKS_DIR/$HOOK"
		info "Removed $HOOKS_DIR/$HOOK"
		((REMOVED++))
	fi
done

# Remove hooks dir if empty
if [ -d "$HOOKS_DIR" ] && [ -z "$(ls -A "$HOOKS_DIR" 2>/dev/null)" ]; then
	rmdir "$HOOKS_DIR"
	info "Removed empty hooks directory"
fi

# ============================================================================
# Remove recall engine (preserve sessions.json)
# ============================================================================
if [ -f "$RECALL_DIR/recall.py" ]; then
	rm "$RECALL_DIR/recall.py"
	info "Removed recall.py"
	((REMOVED++))
fi

if [ -f "$RECALL_DIR/pending-retain.json" ]; then
	rm "$RECALL_DIR/pending-retain.json"
	info "Removed pending-retain.json"
	((REMOVED++))
fi

if [ -f "$RECALL_DIR/sessions.json" ]; then
	SESSION_COUNT=$(python3 -c "
import json
with open('$RECALL_DIR/sessions.json') as f:
    print(len(json.load(f).get('sessions', [])))
" 2>/dev/null || echo "?")
	warn "Preserved sessions.json ($SESSION_COUNT sessions)"
fi

# ============================================================================
# Remove hooks config from settings.json
# ============================================================================
if [ -f "$CLAUDE_DIR/settings.json" ]; then
	python3 -c "
import json, os

path = os.path.expanduser('~/.claude/settings.json')
with open(path) as f:
    settings = json.load(f)

if 'hooks' in settings:
    del settings['hooks']

with open(path, 'w') as f:
    json.dump(settings, f, indent=2)
" 2>/dev/null
	info "Removed hooks config from settings.json"
	((REMOVED++))
fi

# ============================================================================
# Remove skill
# ============================================================================
if [ -f "$SKILLS_DIR/SKILL.md" ]; then
	rm "$SKILLS_DIR/SKILL.md"
	info "Removed $SKILLS_DIR/SKILL.md"
	((REMOVED++))
fi

if [ -d "$SKILLS_DIR" ] && [ -z "$(ls -A "$SKILLS_DIR" 2>/dev/null)" ]; then
	rmdir "$SKILLS_DIR"
	info "Removed empty skills/memory-stack directory"
fi

# ============================================================================
# Remove tracker files
# ============================================================================
for FILE in gate-log.json failures.json memory-stack.version; do
	if [ -f "$CLAUDE_DIR/$FILE" ]; then
		rm "$CLAUDE_DIR/$FILE"
		info "Removed $CLAUDE_DIR/$FILE"
		((REMOVED++))
	fi
done

# ============================================================================
# Summary
# ============================================================================
echo ""
echo -e "${BOLD}Uninstall complete.${NC} Removed $REMOVED items."
echo ""
echo "Preserved:"
[ -f "$CLAUDE_DIR/CLAUDE.md" ]          && echo "  - $CLAUDE_DIR/CLAUDE.md"
[ -f "$CLAUDE_DIR/primer.md" ]          && echo "  - $CLAUDE_DIR/primer.md"
[ -f "$CLAUDE_DIR/gates.json" ]         && echo "  - $CLAUDE_DIR/gates.json"
[ -f "$RECALL_DIR/sessions.json" ]      && echo "  - $RECALL_DIR/sessions.json (session history)"
[ -f "$CLAUDE_DIR/settings.json" ]      && echo "  - $CLAUDE_DIR/settings.json (hooks removed, other config preserved)"
[ -d "$CLAUDE_DIR/backups" ]            && echo "  - $CLAUDE_DIR/backups/"
echo ""
echo "To fully remove everything: rm -rf ~/.claude/"
echo "(This deletes ALL Claude Code config, not just memory-stack)"
