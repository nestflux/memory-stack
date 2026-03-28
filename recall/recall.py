#!/usr/bin/env python3
"""
Local Recall Engine v2 — Hybrid approach.

LLM-enriched at write time (Claude Code generates themes/concepts/aliases),
fast keyword+tag matching at read time (no LLM needed).

Usage:
  python3 recall.py recall [query_terms...]   — find relevant past sessions
  python3 recall.py retain < payload.json     — store enriched session entry
  python3 recall.py stats                     — print store statistics
"""

import json
import os
import re
import sys
from datetime import datetime

SESSIONS_FILE = os.path.expanduser("~/.claude/recall/sessions.json")
MAX_SESSIONS = 200
TOP_N = 7
RECENCY_BOOST = 0.25
LESSON_BOOST = 0.15
THEME_WEIGHT = 2.0      # Themes match = 2x keyword value
CONCEPT_WEIGHT = 1.5    # Concepts match = 1.5x keyword value
ALIAS_WEIGHT = 1.5      # Aliases match = 1.5x keyword value

STOP_WORDS = {
    "the", "a", "an", "and", "or", "but", "in", "on", "at", "to", "for",
    "of", "with", "by", "is", "was", "are", "were", "be", "been", "being",
    "have", "has", "had", "do", "does", "did", "will", "would", "could",
    "should", "may", "might", "shall", "can", "that", "this", "these",
    "those", "it", "its", "not", "no", "from", "as", "if", "then", "else",
    "when", "up", "out", "so", "just", "also", "than", "into", "about",
    "all", "each", "every", "both", "few", "more", "most", "other", "some",
    "such", "only", "own", "same", "very", "too", "any", "many", "much",
}


def load_sessions():
    if not os.path.isfile(SESSIONS_FILE):
        return {"sessions": []}
    try:
        with open(SESSIONS_FILE) as f:
            return json.load(f)
    except (json.JSONDecodeError, IOError):
        return {"sessions": []}


def save_sessions(data):
    data["sessions"] = data["sessions"][-MAX_SESSIONS:]
    tmp = SESSIONS_FILE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
    os.replace(tmp, SESSIONS_FILE)


def tokenize(text):
    """Split text into lowercase tokens, filtering stops and short words."""
    if not text:
        return set()
    words = re.findall(r"[a-z0-9][a-z0-9_\-\.]*[a-z0-9]|[a-z0-9]", text.lower())
    return {w for w in words if w not in STOP_WORDS and len(w) > 1}


def tokenize_phrases(phrases):
    """Tokenize a list of multi-word phrases, keeping both full phrases and words."""
    tokens = set()
    for phrase in (phrases or []):
        p = phrase.lower().strip()
        if p:
            tokens.add(p)                    # Full phrase: "subscription gating"
            tokens |= tokenize(p)            # Individual words: "subscription", "gating"
    return tokens


def build_session_index(session):
    """Build a weighted token set from a session's enriched metadata."""
    index = {}  # token -> weight

    # Keywords (base weight 1.0)
    for t in session.get("keywords", []):
        index[t.lower()] = max(index.get(t.lower(), 0), 1.0)

    # Themes (weight 2.0) — broad categories like "bug fix", "deployment"
    for t in tokenize_phrases(session.get("themes", [])):
        index[t] = max(index.get(t, 0), THEME_WEIGHT)

    # Concepts (weight 1.5) — specific technical items like "JSearch API"
    for t in tokenize_phrases(session.get("concepts", [])):
        index[t] = max(index.get(t, 0), CONCEPT_WEIGHT)

    # Aliases (weight 1.5) — synonyms the LLM generates: "billing" for "subscription"
    for t in tokenize_phrases(session.get("aliases", [])):
        index[t] = max(index.get(t, 0), ALIAS_WEIGHT)

    # Summary text (weight 0.5) — fallback broad matching
    for t in tokenize(session.get("summary", "")):
        index[t] = max(index.get(t, 0), 0.5)

    return index


def score_session(session, query_tokens, session_index=None):
    """Score a session against query tokens using weighted matching."""
    if not query_tokens:
        return 0.0

    if session_index is None:
        session_index = build_session_index(session)

    if not session_index:
        return 0.0

    # Weighted match score
    total_weight = 0.0
    matches = 0
    for qt in query_tokens:
        # Direct match
        if qt in session_index:
            total_weight += session_index[qt]
            matches += 1
            continue
        # Substring match (query "subscript" matches session "subscription")
        for st, sw in session_index.items():
            if len(qt) >= 4 and (qt in st or st in qt):
                total_weight += sw * 0.6  # Partial match penalty
                matches += 1
                break

    if matches == 0:
        return 0.0

    # Normalize: coverage of query tokens * average match weight
    coverage = matches / len(query_tokens)
    avg_weight = total_weight / matches
    score = coverage * (avg_weight / THEME_WEIGHT)  # Normalize to 0-1 range

    # Recency boost
    try:
        ts = datetime.fromisoformat(session["timestamp"])
        age_days = (datetime.now() - ts).days
        if age_days <= 3:
            score += RECENCY_BOOST
        elif age_days <= 7:
            score += RECENCY_BOOST * 0.6
        elif age_days <= 30:
            score += RECENCY_BOOST * 0.2
    except (KeyError, ValueError):
        pass

    # Lesson bonus
    if session.get("lessons"):
        score += LESSON_BOOST

    return min(score, 1.5)


def do_recall(query_terms):
    """Find and print the most relevant past sessions."""
    data = load_sessions()
    sessions = data.get("sessions", [])
    if not sessions:
        return

    # Build query tokens from CLI args
    query_tokens = set()
    for term in query_terms:
        query_tokens |= tokenize(term)
        # Keep multi-word args as phrases too
        t = term.lower().strip()
        if " " in t:
            query_tokens.add(t)

    # Also read from stdin if piped
    if not sys.stdin.isatty():
        stdin_text = sys.stdin.read()
        query_tokens |= tokenize(stdin_text)

    if not query_tokens:
        # No query — return most recent lessons
        recent = [s for s in sessions if s.get("lessons")]
        for s in recent[-TOP_N:]:
            for lesson in s["lessons"]:
                print(f"- {lesson}")
        return

    # Score and rank
    scored = []
    for s in sessions:
        idx = build_session_index(s)
        sc = score_session(s, query_tokens, idx)
        if sc > 0:
            scored.append((sc, s))
    scored.sort(key=lambda x: x[0], reverse=True)

    # Output — lessons first, then summaries
    printed = set()
    output_lines = []

    for score, session in scored[:TOP_N]:
        project = session.get("project", "")
        ts = session.get("timestamp", "")[:10]
        prefix = f"[{project} {ts}]" if project else f"[{ts}]"

        for lesson in session.get("lessons", []):
            if lesson not in printed:
                output_lines.append(f"- [lesson] {prefix} {lesson}")
                printed.add(lesson)

        summary = session.get("summary", "")
        if summary and summary not in printed and score > 0.3:
            short = summary[:180] + "..." if len(summary) > 180 else summary
            output_lines.append(f"- [context] {prefix} {short}")
            printed.add(summary)

    for line in output_lines[:15]:  # Cap output to 15 lines
        print(line)


def do_retain():
    """Read enriched payload from stdin and store a session entry."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, IOError):
        sys.stderr.write("recall.py retain: invalid JSON on stdin\n")
        sys.exit(1)

    data = load_sessions()

    # Auto-generate keywords from raw text fields
    text_parts = [
        payload.get("summary", ""),
        payload.get("project", ""),
        payload.get("branch", ""),
        payload.get("diff_stat", ""),
    ]
    for f in payload.get("files_touched", []):
        text_parts.append(f)
    for lesson in payload.get("lessons", []):
        text_parts.append(lesson)

    auto_keywords = list(tokenize(" ".join(text_parts)))

    entry = {
        "id": datetime.now().strftime("%Y%m%d_%H%M%S"),
        "timestamp": datetime.now().isoformat(timespec="seconds"),
        "project": payload.get("project", ""),
        "branch": payload.get("branch", ""),
        "summary": payload.get("summary", ""),
        # LLM-enriched fields (generated by Claude Code before session end)
        "themes": payload.get("themes", []),
        "concepts": payload.get("concepts", []),
        "aliases": payload.get("aliases", []),
        # Standard fields
        "lessons": payload.get("lessons", []),
        "gate_activations": payload.get("gate_activations", ""),
        "diff_stat": payload.get("diff_stat", ""),
        "files_touched": payload.get("files_touched", []),
        "keywords": list(set(auto_keywords + payload.get("keywords", [])))[:150],
    }

    data["sessions"].append(entry)
    save_sessions(data)

    theme_count = len(entry["themes"])
    concept_count = len(entry["concepts"])
    alias_count = len(entry["aliases"])
    kw_count = len(entry["keywords"])
    print(f"Stored session {entry['id']} — {theme_count} themes, {concept_count} concepts, {alias_count} aliases, {kw_count} keywords")


def do_stats():
    """Print recall store statistics."""
    data = load_sessions()
    sessions = data.get("sessions", [])
    file_size = os.path.getsize(SESSIONS_FILE) if os.path.isfile(SESSIONS_FILE) else 0

    total_lessons = sum(len(s.get("lessons", [])) for s in sessions)
    total_themes = sum(len(s.get("themes", [])) for s in sessions)
    total_concepts = sum(len(s.get("concepts", [])) for s in sessions)
    projects = set(s.get("project", "") for s in sessions if s.get("project"))
    enriched = sum(1 for s in sessions if s.get("themes") or s.get("concepts"))

    print(f"Sessions: {len(sessions)}/{MAX_SESSIONS}")
    print(f"Enriched: {enriched}/{len(sessions)} (have themes/concepts)")
    print(f"Lessons: {total_lessons} | Themes: {total_themes} | Concepts: {total_concepts}")
    print(f"Projects: {', '.join(sorted(projects)) if projects else 'none'}")
    print(f"Storage: {file_size / 1024:.1f} KB")

    if sessions:
        oldest = sessions[0].get("timestamp", "?")[:10]
        newest = sessions[-1].get("timestamp", "?")[:10]
        print(f"Range: {oldest} → {newest}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: recall.py <recall|retain|stats> [terms...]", file=sys.stderr)
        sys.exit(1)

    mode = sys.argv[1]
    if mode == "recall":
        do_recall(sys.argv[2:])
    elif mode == "retain":
        do_retain()
    elif mode == "stats":
        do_stats()
    else:
        print(f"Unknown mode: {mode}", file=sys.stderr)
        sys.exit(1)
