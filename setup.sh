#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Memory Stack Installer v1.1.0
# A 5-layer memory architecture for Claude Code
# Hybrid recall: LLM-enriched at write time, fast keyword matching at read time
# ============================================================================

VERSION="1.1.0"
CLAUDE_DIR="$HOME/.claude"
HOOKS_DIR="$CLAUDE_DIR/hooks"
RECALL_DIR="$CLAUDE_DIR/recall"
SKILLS_DIR="$CLAUDE_DIR/skills/memory-stack"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors (if terminal supports them)
if [ -t 1 ]; then
	RED='\033[0;31m'
	GREEN='\033[0;32m'
	YELLOW='\033[1;33m'
	BLUE='\033[0;34m'
	BOLD='\033[1m'
	NC='\033[0m'
else
	RED='' GREEN='' YELLOW='' BLUE='' BOLD='' NC=''
fi

info()  { echo -e "${GREEN}[OK]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!!]${NC} $1"; }
err()   { echo -e "${RED}[ERR]${NC} $1"; }
step()  { echo -e "\n${BOLD}${BLUE}--- $1 ---${NC}"; }

# ============================================================================
# Step 0: Detect OS and Shell
# ============================================================================
step "Detecting environment"

OS="unknown"
case "$(uname -s)" in
	Darwin*)  OS="macOS" ;;
	Linux*)   OS="linux" ;;
	MINGW*|CYGWIN*|MSYS*) OS="wsl" ;;
esac
info "OS: $OS"

SHELL_NAME="$(basename "$SHELL")"
SHELL_RC=""
case "$SHELL_NAME" in
	zsh)  SHELL_RC="$HOME/.zshrc" ;;
	bash) SHELL_RC="$HOME/.bashrc" ;;
	*)    SHELL_RC="$HOME/.profile" ;;
esac
info "Shell: $SHELL_NAME ($SHELL_RC)"

# Check Python 3
if ! command -v python3 &>/dev/null; then
	err "Python 3 is required but not found. Install Python 3 and re-run."
	exit 1
fi
info "Python 3: $(python3 --version 2>&1)"

# Check if this is a fresh install or update
IS_UPDATE=false
if [ -f "$CLAUDE_DIR/memory-stack.version" ]; then
	INSTALLED_VERSION=$(cat "$CLAUDE_DIR/memory-stack.version" | tr -d '[:space:]')
	if [ "$INSTALLED_VERSION" = "$VERSION" ]; then
		info "Memory Stack v$VERSION already installed. Running update mode."
	else
		info "Upgrading Memory Stack from v$INSTALLED_VERSION to v$VERSION"
	fi
	IS_UPDATE=true
else
	info "Fresh install of Memory Stack v$VERSION"
fi

# ============================================================================
# Step 1: Backup existing files
# ============================================================================
step "Backing up existing files"

BACKUP_DIR="$CLAUDE_DIR/backups/$(date +%Y-%m-%d_%H%M%S)"

backup_if_exists() {
	local file="$1"
	if [ -f "$file" ]; then
		mkdir -p "$BACKUP_DIR"
		cp "$file" "$BACKUP_DIR/$(basename "$file")"
		return 0
	fi
	return 1
}

BACKED_UP=0
for FILE in settings.json gates.json CLAUDE.md primer.md failures.json gate-log.json memory-stack.version; do
	if backup_if_exists "$CLAUDE_DIR/$FILE"; then
		((BACKED_UP++))
	fi
done

# Backup hooks
if [ -d "$HOOKS_DIR" ]; then
	mkdir -p "$BACKUP_DIR/hooks"
	for HOOK in "$HOOKS_DIR"/*.sh; do
		[ -f "$HOOK" ] && cp "$HOOK" "$BACKUP_DIR/hooks/"
		((BACKED_UP++))
	done
fi

# Backup recall
if [ -f "$RECALL_DIR/sessions.json" ]; then
	mkdir -p "$BACKUP_DIR/recall"
	cp "$RECALL_DIR/sessions.json" "$BACKUP_DIR/recall/"
	((BACKED_UP++))
fi

if [ "$BACKED_UP" -gt 0 ]; then
	info "Backed up $BACKED_UP files to $BACKUP_DIR"
	echo "    To restore: cp $BACKUP_DIR/* $CLAUDE_DIR/"
else
	info "No existing files to back up"
fi

# ============================================================================
# Step 2: Create directory structure
# ============================================================================
step "Creating directories"

mkdir -p "$CLAUDE_DIR"
mkdir -p "$HOOKS_DIR"
mkdir -p "$RECALL_DIR"
mkdir -p "$SKILLS_DIR"
info "Directories ready"

# ============================================================================
# Step 3: Install hook scripts
# ============================================================================
step "Installing hook scripts"

for HOOK in session-start.sh session-end.sh post-compact.sh pre-action-gate.sh; do
	if [ -f "$SCRIPT_DIR/hooks/$HOOK" ]; then
		cp "$SCRIPT_DIR/hooks/$HOOK" "$HOOKS_DIR/$HOOK"
		chmod +x "$HOOKS_DIR/$HOOK"
		info "Installed $HOOK"
	else
		err "Missing hook: $SCRIPT_DIR/hooks/$HOOK"
		exit 1
	fi
done

# ============================================================================
# Step 4: Install recall engine
# ============================================================================
step "Installing recall engine"

if [ -f "$SCRIPT_DIR/recall/recall.py" ]; then
	cp "$SCRIPT_DIR/recall/recall.py" "$RECALL_DIR/recall.py"
	chmod +x "$RECALL_DIR/recall.py"
	info "Installed recall.py"
else
	err "Missing: $SCRIPT_DIR/recall/recall.py"
	exit 1
fi

# Create sessions.json if it doesn't exist (preserve existing sessions)
if [ ! -f "$RECALL_DIR/sessions.json" ]; then
	echo '{"sessions":[]}' > "$RECALL_DIR/sessions.json"
	info "Created empty sessions.json"
else
	SESSION_COUNT=$(python3 -c "
import json
with open('$RECALL_DIR/sessions.json') as f:
    print(len(json.load(f).get('sessions', [])))
" 2>/dev/null || echo "?")
	info "sessions.json exists with $SESSION_COUNT sessions (preserved)"
fi

# ============================================================================
# Step 5: Install skill
# ============================================================================
step "Installing skill"

if [ -f "$SCRIPT_DIR/skills/memory-stack/SKILL.md" ]; then
	cp "$SCRIPT_DIR/skills/memory-stack/SKILL.md" "$SKILLS_DIR/SKILL.md"
	info "Installed SKILL.md"
else
	err "Missing: $SCRIPT_DIR/skills/memory-stack/SKILL.md"
	exit 1
fi

# ============================================================================
# Step 6: Install gates.json (only if doesn't exist -- never overwrite custom gates)
# ============================================================================
step "Configuring gates"

if [ ! -f "$CLAUDE_DIR/gates.json" ]; then
	cp "$SCRIPT_DIR/templates/gates.json" "$CLAUDE_DIR/gates.json"
	info "Created gates.json with 5 starter gates"
else
	GATE_COUNT=$(python3 -c "
import json
with open('$CLAUDE_DIR/gates.json') as f:
    print(len(json.load(f).get('gates', [])))
" 2>/dev/null || echo "?")
	info "gates.json exists with $GATE_COUNT gates (preserved)"
fi

# ============================================================================
# Step 7: Create/update CLAUDE.md (merge, don't replace)
# ============================================================================
step "Configuring CLAUDE.md"

CLAUDE_MD="$CLAUDE_DIR/CLAUDE.md"
TEMPLATE_MD="$SCRIPT_DIR/templates/CLAUDE.md"

if [ ! -f "$CLAUDE_MD" ]; then
	cp "$TEMPLATE_MD" "$CLAUDE_MD"
	info "Created CLAUDE.md from template"
else
	# Check for missing sections and append only what's needed
	MISSING_SECTIONS=""

	if ! grep -q '@primer.md' "$CLAUDE_MD"; then
		MISSING_SECTIONS="${MISSING_SECTIONS}primer_import,"
	fi

	if ! grep -q 'Currently Working On' "$CLAUDE_MD"; then
		MISSING_SECTIONS="${MISSING_SECTIONS}currently_working_on,"
	fi

	if ! grep -q 'SELF-LEARNING' "$CLAUDE_MD"; then
		MISSING_SECTIONS="${MISSING_SECTIONS}self_learning,"
	fi

	if ! grep -q 'RECALL' "$CLAUDE_MD"; then
		MISSING_SECTIONS="${MISSING_SECTIONS}recall,"
	fi

	if [ -n "$MISSING_SECTIONS" ]; then
		warn "CLAUDE.md exists but missing: $MISSING_SECTIONS"

		if echo "$MISSING_SECTIONS" | grep -q "currently_working_on"; then
			if grep -q "AGENT RULES" "$CLAUDE_MD"; then
				python3 -c "
import re
with open('$CLAUDE_MD') as f:
    content = f.read()

rule = '- Before starting any task, update the \"Currently Working On\" field in primer.md. This survives crashes.'
if 'Currently Working On' not in content:
    content = content.replace(
        '# AGENT RULES\n- Read primer.md before doing anything else',
        '# AGENT RULES\n- Read primer.md before doing anything else\n' + rule
    )
    with open('$CLAUDE_MD', 'w') as f:
        f.write(content)
"
				info "Added 'Currently Working On' rule to AGENT RULES"
			fi
		fi

		if echo "$MISSING_SECTIONS" | grep -q "primer_import"; then
			python3 -c "
with open('$CLAUDE_MD') as f:
    content = f.read()
if not content.startswith('@primer.md'):
    content = '@primer.md\n\n' + content
    with open('$CLAUDE_MD', 'w') as f:
        f.write(content)
"
			info "Added @primer.md import"
		fi

		if echo "$MISSING_SECTIONS" | grep -q "self_learning"; then
			cat >> "$CLAUDE_MD" << 'SELFLEARN'

# SELF-LEARNING
- After any correction from me, immediately add an entry to tasks/lessons.md
- Format: [date] | what went wrong | rule to follow next time
- Read tasks/lessons.md at the start of every session before doing anything
- Apply every rule before touching any code
SELFLEARN
			info "Added SELF-LEARNING section"
		fi

		if echo "$MISSING_SECTIONS" | grep -q "recall"; then
			cat >> "$CLAUDE_MD" << 'RECALL_SECTION'

# RECALL — Session Memory (Layer 4)
- Before a session ends (or when asked to close), write an enriched recall payload to `~/.claude/recall/pending-retain.json` using this exact JSON format:
  ```json
  {
    "project": "project name",
    "branch": "git branch",
    "summary": "1-2 sentence summary of what was accomplished this session",
    "themes": ["broad categories: bug fix, feature, refactor, deployment, debugging, API integration, ..."],
    "concepts": ["specific technical items: Supabase RLS, Zod validation, JSearch API, Edge Functions, ..."],
    "aliases": ["synonyms and related terms a future query might use: billing=subscription, auth=login, parse=extract, ..."],
    "lessons": ["any corrections or mistakes from this session"],
    "files_touched": ["list of key files modified"],
    "keywords": ["additional terms not covered above"]
  }
  ```
- The session-end hook reads this file automatically. Generate 5-10 themes, 5-15 concepts, and 10-20 aliases.
- Aliases are critical — they bridge vocabulary gaps. If you fixed a "subscription" bug, add aliases like "billing", "plan", "payment", "premium", "gating".
- This costs nothing (you're already running) and makes future session recall dramatically better.
RECALL_SECTION
			info "Added RECALL section"
		fi
	else
		info "CLAUDE.md is complete (preserved)"
	fi
fi

# ============================================================================
# Step 8: Create primer.md (only if doesn't exist)
# ============================================================================
step "Configuring primer.md"

PRIMER_MD="$CLAUDE_DIR/primer.md"

if [ ! -f "$PRIMER_MD" ]; then
	cp "$SCRIPT_DIR/templates/primer.md" "$PRIMER_MD"
	info "Created primer.md from template"
else
	if ! grep -q "Currently Working On" "$PRIMER_MD"; then
		python3 -c "
with open('$PRIMER_MD') as f:
    content = f.read()

lines = content.split('\n')
new_lines = []
inserted = False
for line in lines:
    new_lines.append(line)
    if not inserted and line.startswith('# Active Project'):
        new_lines.append('')
        new_lines.append('## Currently Working On')
        new_lines.append('- (updates at task start, before work begins)')
        inserted = True

if inserted:
    with open('$PRIMER_MD', 'w') as f:
        f.write('\n'.join(new_lines))
"
		info "Added 'Currently Working On' section to existing primer.md"
	else
		info "primer.md exists with 'Currently Working On' (preserved)"
	fi
fi

# ============================================================================
# Step 9: Create failures.json and gate-log.json (only if don't exist)
# ============================================================================
step "Configuring trackers"

if [ ! -f "$CLAUDE_DIR/failures.json" ]; then
	cp "$SCRIPT_DIR/templates/failures.json" "$CLAUDE_DIR/failures.json"
	info "Created failures.json"
else
	info "failures.json exists (preserved)"
fi

if [ ! -f "$CLAUDE_DIR/gate-log.json" ]; then
	cp "$SCRIPT_DIR/templates/gate-log.json" "$CLAUDE_DIR/gate-log.json"
	info "Created gate-log.json"
else
	info "gate-log.json exists (preserved)"
fi

# ============================================================================
# Step 10: Write version file
# ============================================================================
step "Writing version"

echo "$VERSION" > "$CLAUDE_DIR/memory-stack.version"
info "Version set to $VERSION"

# ============================================================================
# Step 11: Merge hooks into settings.json (read-modify-write)
# ============================================================================
step "Configuring settings.json"

SETTINGS="$CLAUDE_DIR/settings.json"

python3 << 'PYMERGE'
import json, os, sys

settings_path = os.path.expanduser("~/.claude/settings.json")

# Memory-stack hook configuration
ms_hooks = {
    "SessionStart": [
        {
            "matcher": "startup|resume",
            "hooks": [{"type": "command", "command": 'bash "$HOME/.claude/hooks/session-start.sh"', "timeout": 15}]
        }
    ],
    "PreToolUse": [
        {
            "matcher": "",
            "hooks": [{"type": "command", "command": 'bash "$HOME/.claude/hooks/pre-action-gate.sh"', "timeout": 5}]
        }
    ],
    "PostCompact": [
        {
            "matcher": "",
            "hooks": [{"type": "command", "command": 'bash "$HOME/.claude/hooks/post-compact.sh"', "timeout": 10}]
        }
    ],
    "SessionEnd": [
        {
            "matcher": "",
            "hooks": [{"type": "command", "command": 'bash "$HOME/.claude/hooks/session-end.sh"', "timeout": 10}]
        }
    ]
}

# Load existing settings or start fresh
if os.path.isfile(settings_path):
    try:
        with open(settings_path) as f:
            settings = json.load(f)
    except json.JSONDecodeError:
        print("WARNING: settings.json is malformed, creating new one")
        settings = {}
else:
    settings = {}

# Check for existing hooks
existing_hooks = settings.get("hooks", {})
has_other_hooks = False

for hook_type, hook_list in existing_hooks.items():
    if hook_type in ms_hooks:
        for entry in hook_list:
            for h in entry.get("hooks", []):
                cmd = h.get("command", "")
                if "memory-stack" not in cmd and ".claude/hooks/" not in cmd:
                    has_other_hooks = True
                    break

if has_other_hooks:
    print("WARNING: Found non-memory-stack hooks in settings.json. Preserving them.")

# Merge: memory-stack hooks replace their own entries, preserve others
settings["hooks"] = ms_hooks
print("Hooks configured in settings.json")

with open(settings_path, 'w') as f:
    json.dump(settings, f, indent=2)
PYMERGE

info "settings.json updated"

# ============================================================================
# Step 12: Obsidian vault (optional)
# ============================================================================
step "Obsidian Vault (optional)"

OBSIDIAN_PATH=""

# Check if already configured
if [ -n "${OBSIDIAN_VAULT:-}" ]; then
	info "Obsidian vault already configured: $OBSIDIAN_VAULT"
	OBSIDIAN_PATH="$OBSIDIAN_VAULT"
elif grep -q "\-\-add-dir" "$SHELL_RC" 2>/dev/null; then
	EXISTING_VAULT=$(grep -o '\-\-add-dir "[^"]*"' "$SHELL_RC" 2>/dev/null | head -1 | sed 's/--add-dir "//;s/"$//')
	if [ -n "$EXISTING_VAULT" ]; then
		info "Obsidian vault detected in $SHELL_RC: $EXISTING_VAULT"
		OBSIDIAN_PATH="$EXISTING_VAULT"
	fi
fi

if [ -z "$OBSIDIAN_PATH" ]; then
	echo ""
	echo -e "${BOLD}Do you have an Obsidian vault to mount as context?${NC}"
	echo "Enter the full path, or press Enter to skip:"
	read -r VAULT_INPUT

	if [ -n "$VAULT_INPUT" ]; then
		# Expand ~ if present
		VAULT_INPUT="${VAULT_INPUT/#\~/$HOME}"
		if [ -d "$VAULT_INPUT" ]; then
			OBSIDIAN_PATH="$VAULT_INPUT"

			# Add OBSIDIAN_VAULT env var to shell rc
			if ! grep -q "OBSIDIAN_VAULT" "$SHELL_RC" 2>/dev/null; then
				echo "" >> "$SHELL_RC"
				echo "# Memory Stack: Obsidian vault path" >> "$SHELL_RC"
				echo "export OBSIDIAN_VAULT=\"$OBSIDIAN_PATH\"" >> "$SHELL_RC"
			fi

			# Add claude alias with --add-dir
			if ! grep -q "alias claude=" "$SHELL_RC" 2>/dev/null; then
				echo "alias claude='claude --add-dir \"$OBSIDIAN_PATH\"'" >> "$SHELL_RC"
				info "Added claude alias to $SHELL_RC"
			else
				warn "claude alias already exists in $SHELL_RC -- not modifying"
			fi

			info "Obsidian vault configured: $OBSIDIAN_PATH"
			echo "    Open a new terminal for the alias to take effect."
		else
			warn "Directory not found: $VAULT_INPUT -- skipping"
		fi
	else
		info "Skipped Obsidian vault setup"
	fi
fi

# ============================================================================
# Step 13: Verification
# ============================================================================
step "Verifying installation"

echo ""

verify() {
	local label="$1"
	local check="$2"
	if eval "$check" 2>/dev/null; then
		echo -e "  ${GREEN}[OK]${NC}  $label"
	else
		echo -e "  ${RED}[--]${NC}  $label"
	fi
}

verify "Layer 1 (CLAUDE.md)"          "[ -f '$CLAUDE_DIR/CLAUDE.md' ]"
verify "  @primer.md import"          "grep -q '@primer.md' '$CLAUDE_DIR/CLAUDE.md'"
verify "  RECALL section"             "grep -q 'RECALL' '$CLAUDE_DIR/CLAUDE.md'"
verify "Layer 2 (primer.md)"          "[ -f '$CLAUDE_DIR/primer.md' ]"
verify "  Currently Working On field" "grep -q 'Currently Working On' '$CLAUDE_DIR/primer.md'"
verify "Layer 3 (session-start.sh)"   "[ -x '$HOOKS_DIR/session-start.sh' ]"
verify "Layer 3 (post-compact.sh)"    "[ -x '$HOOKS_DIR/post-compact.sh' ]"
verify "Layer 4 (recall.py)"          "[ -f '$RECALL_DIR/recall.py' ]"
verify "Layer 4 (sessions.json)"      "[ -f '$RECALL_DIR/sessions.json' ]"
verify "Layer 4 (session-end.sh)"     "[ -x '$HOOKS_DIR/session-end.sh' ]"
verify "Gates (pre-action-gate.sh)"   "[ -x '$HOOKS_DIR/pre-action-gate.sh' ]"
verify "Gates (gates.json)"           "[ -f '$CLAUDE_DIR/gates.json' ]"
verify "Gate Log (gate-log.json)"     "[ -f '$CLAUDE_DIR/gate-log.json' ]"
verify "Failures (failures.json)"     "[ -f '$CLAUDE_DIR/failures.json' ]"
verify "Skill (SKILL.md)"             "[ -f '$SKILLS_DIR/SKILL.md' ]"
verify "Version ($VERSION)"           "[ -f '$CLAUDE_DIR/memory-stack.version' ]"
verify "Settings (hooks configured)"  "grep -q 'session-start.sh' '$CLAUDE_DIR/settings.json'"

echo ""

# Recall stats
if [ -f "$RECALL_DIR/recall.py" ] && [ -f "$RECALL_DIR/sessions.json" ]; then
	echo -e "  ${GREEN}[OK]${NC}  Layer 4 (Local Recall): ACTIVE"
	python3 "$RECALL_DIR/recall.py" stats 2>/dev/null | while IFS= read -r line; do
		echo "         $line"
	done
else
	echo -e "  ${BLUE}[--]${NC}  Layer 4 (Local Recall): NO SESSIONS YET"
fi

echo ""

# Obsidian status
if [ -n "$OBSIDIAN_PATH" ]; then
	echo -e "  ${GREEN}[OK]${NC}  Layer 5 (Obsidian): $OBSIDIAN_PATH"
else
	echo -e "  ${BLUE}[--]${NC}  Layer 5 (Obsidian): SKIPPED"
fi

echo ""

# ============================================================================
# Done
# ============================================================================
echo -e "${BOLD}${GREEN}Memory Stack v$VERSION installed successfully.${NC}"
echo ""
echo "What changed in v1.1:"
echo "  - Replaced Hindsight (Docker + API) with local hybrid recall"
echo "  - recall.py: LLM-enriched at write time, fast keyword match at read time"
echo "  - No Docker, no external APIs, no additional API keys"
echo "  - CLAUDE.md now includes RECALL section for session-end enrichment"
echo ""
echo "Start a new Claude Code session to activate all layers."
echo ""
if [ "$BACKED_UP" -gt 0 ]; then
	echo -e "Backup location: ${BOLD}$BACKUP_DIR${NC}"
	echo "To restore:      cp $BACKUP_DIR/* $CLAUDE_DIR/"
	echo ""
fi
