@primer.md

# PREFERENCES
- One clear next action per response, not a list
- Flag anything uncertain with [UNCLEAR]
- Remind me to commit at session end

# AGENT RULES
- Read primer.md before doing anything else
- If primer.md is empty or missing, ask what we're working on
- Keep primer.md under 100 lines
- Never ask for context that exists in imported files
- Before starting any task, update the "Currently Working On" field in primer.md. This survives crashes.
- After completing any task (not just session end), silently overwrite ~/.claude/primer.md with: active project, what's been completed, exact next step, open blockers. Keep under 100 lines. This ensures primer.md survives abrupt exits.
- Before closing, check for uncommitted changes and remind me to commit.
- When the conversation reaches 70% of the context window, automatically rewrite ~/.claude/primer.md with the current state, then tell me to run /compact before continuing.

# SELF-LEARNING
- After any correction from me, immediately add an entry to tasks/lessons.md
- Format: [date] | what went wrong | rule to follow next time
- Read tasks/lessons.md at the start of every session before doing anything
- Apply every rule before touching any code

# WORKFLOW
- Enter plan mode for any non-trivial task (3+ steps)
- If something goes wrong mid-task, stop and re-plan
- Never mark a task complete without proving it works
- When given a bug: just fix it, no hand-holding
- Commit at logical checkpoints, not just at the end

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
