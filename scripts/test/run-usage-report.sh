#!/usr/bin/env bash
# Checks over usage-report.sh, the skill and agent invocation report:
#
#   ./scripts/test/run-usage-report.sh
#
# ADR 0008 puts it in Tier 2 as a script that "reads and summarizes, no writes" — which is now only
# mostly true: the snapshot path appends to a history TSV, and that file is the durable artifact the
# trend is read from. A wrong row there is permanent and invisible, because nobody re-derives a
# history file.
#
# WHAT MAKES IT WORTH TESTING is that the counts decide things. This report is what a pruning pass
# reads to decide a skill is unused, and "unused" here means "no match in the scanned window" — a
# scan that silently matched nothing produces the same clean zeroes as a skill nobody invoked. The
# cases below pin the difference: every zero is paired with a non-zero from the same fixture.
#
# ISOLATION IS ENTIRELY BY ENVIRONMENT. REPO, PROJECTS_DIR, HISTORY_FILE and WINDOW_DAYS are all
# overridable, so no case touches the real transcript store or the real history file, and the
# inventory is whatever the fixture repo declares rather than this repo's actual skills.
#
# The window is enforced by file mtime, so the out-of-window cases set mtimes with `touch -t`
# against a fixed old date rather than trusting creation order.
#
# No framework, no `set -e` (a failing case must report, not abort), non-zero exit at the end.

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="$(cd "$TEST_DIR/.." && pwd)/usage-report.sh"

if [ ! -x "$SUBJECT" ]; then
    echo "run-usage-report: $SUBJECT is missing or not executable." >&2
    exit 1
fi

. "$(cd "$TEST_DIR/../.." && pwd)/test/_harness.sh"

WORK_DIR="$(mktemp -d)"
cleanup() { [ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR"; }
trap cleanup EXIT

# fresh — an empty fixture repo (skills/ and agents/) plus an empty transcript store.
fresh() {
    FIX="$WORK_DIR/repo"
    PROJECTS="$WORK_DIR/projects"
    HISTORY="$WORK_DIR/history.tsv"
    COVERAGE="$WORK_DIR/coverage.tsv"
    rm -rf "$FIX" "$PROJECTS" "$HISTORY" "$COVERAGE"
    mkdir -p "$FIX/skills" "$FIX/agents" "$PROJECTS"
}

# skill <name> / agent <name> — declare inventory.
skill() { mkdir -p "$FIX/skills/$1"; printf 'skill stub\n' > "$FIX/skills/$1/SKILL.md"; }
agent() { printf 'agent stub\n' > "$FIX/agents/$1.md"; }

# transcript <name> <line>... — a .jsonl in the store, in window by default.
transcript() {
    local name="$1"; shift
    printf '%s\n' "$@" > "$PROJECTS/$name.jsonl"
    TRANSCRIPT="$PROJECTS/$name.jsonl"
}

# skill_call <name> / agent_call <type> — the assistant record a real invocation writes. Transcripts
# also carry api-request-blob records repeating the same tool_use, which is why the fixtures use the
# real shape rather than a bare marker.
skill_call() {
    printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_%s","name":"Skill","input":{"skill":"%s"}}]}}' "$1" "$1"
}
agent_call() {
    printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_%s","name":"Agent","input":{"description":"look","subagent_type":"%s"}}]}}' "$1" "$1"
}

# bash_call <command> / write_call <path> / edit_call <path> — the tool calls a coverage pair keys on.
bash_call() {
    printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_b","name":"Bash","input":{"command":"%s"}}]}}' "$1"
}
write_call() {
    printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_w","name":"Write","input":{"file_path":"%s","content":"x"}}]}}' "$1"
}
edit_call() {
    printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_e","name":"Edit","input":{"file_path":"%s","old_string":"a","new_string":"b"}}]}}' "$1"
}

# coverage_for <skill> — the "N of M sessions" printed on that skill's coverage row.
coverage_for() {
    printf '%s' "$OUT" | grep -E "^  $1 +.* of +[0-9]+ sessions" | grep -o -E '[0-9]+ of +[0-9]+' | tr -s ' '
}

# age_out — push the last-written transcript outside any plausible window.
age_out() { touch -t 202001010000 "$TRANSCRIPT"; }

# run [args...] — invoke the subject against the fixtures.
run() {
    OUT=$(REPO="$FIX" PROJECTS_DIR="$PROJECTS" HISTORY_FILE="$HISTORY" COVERAGE_FILE="$COVERAGE" \
          WINDOW_DAYS="${WINDOW:-30}" "$SUBJECT" "$@" 2>&1)
    STATUS=$?
}

# count_for <name> — the number printed beside an inventory row.
count_for() {
    printf '%s' "$OUT" | grep -E "^  $1 +[0-9]+$" | while read -r _ cnt; do printf '%s' "$cnt"; done
}

saw() {
    case "$OUT" in
        *"$1"*) report true "$2" ;;
        *) report false "$2" "output lacked '$1'" ;;
    esac
}

did_not_see() {
    case "$OUT" in
        *"$1"*) report false "$2" "output unexpectedly contained '$1'" ;;
        *) report true "$2" ;;
    esac
}

# --- Counting, paired so a zero is never the only evidence ------------------

fresh
skill adr
skill orientation-doc
agent debugger
transcript session-a "$(skill_call adr)" "$(skill_call adr)" "$(agent_call debugger)"
run --no-snapshot
expect_eq "$(count_for adr)" 2 'a skill invoked twice counts twice'
expect_eq "$(count_for orientation-doc)" 0 'a skill never invoked counts zero'
expect_eq "$(count_for debugger)" 1 'an agent invocation is counted from subagent_type'
expect_eq "$STATUS" 0 'a report run exits 0'

# The unused list is what a pruning pass acts on, so it has to name the right side.
saw 'unused: orientation-doc' 'the uninvoked skill is named as unused'
saw '1 used, 1 unused' 'the used and unused tallies are reported'

# Counts come from the transcript text, not from the inventory — a skill declared but absent from
# every transcript and a skill invoked once must not look alike.
fresh
skill adr
transcript session-a "$(skill_call adr)"
run --no-snapshot
expect_eq "$(count_for adr)" 1 'one invocation counts once'

fresh
skill adr
transcript session-a '{"nothing":"here"}'
run --no-snapshot
expect_eq "$(count_for adr)" 0 'a transcript with no invocations leaves the count at zero'

# Counts aggregate across transcripts rather than reporting the last one.
fresh
skill adr
transcript session-a "$(skill_call adr)"
transcript session-b "$(skill_call adr)" "$(skill_call adr)"
run --no-snapshot
expect_eq "$(count_for adr)" 3 'counts are summed across transcripts'

# A transcript repeats each invocation in the api-request-blob record holding the next request's
# payload. Counting every occurrence of the marker counted one invocation two or three times.
fresh
skill adr
agent debugger
transcript session-a "$(skill_call adr)" "$(agent_call debugger)" \
    "{\"type\":\"api-request-blob\",\"blob\":{\"messages\":[{\"content\":[$(skill_call adr | sed 's/.*"content":\[//; s/\]}}$//'),$(agent_call debugger | sed 's/.*"content":\[//; s/\]}}$//')]}]}}"
run --no-snapshot
expect_eq "$(count_for adr)" 1 'a skill invocation repeated in a request blob counts once'
expect_eq "$(count_for debugger)" 1 'an agent invocation repeated in a request blob counts once'

# Only a tool call is an invocation. A record carrying the same key for another reason — an
# attachment, a tool result's structured payload — is not.
fresh
skill adr
transcript session-a '{"type":"attachment","attachment":{"type":"skill_listing","skill":"adr"}}' \
    '{"type":"user","toolUseResult":{"skill":"adr"},"message":{"content":[{"type":"tool_result","content":"ok"}]}}'
run --no-snapshot
expect_eq "$(count_for adr)" 0 'a marker outside a tool call does not count'

# A line that is not JSON — a truncated write at rotation time — must not stop the count.
fresh
skill adr
transcript session-a '{"type":"assistant","message":{"content":[' "$(skill_call adr)"
run --no-snapshot
expect_eq "$(count_for adr)" 1 'a malformed line is skipped rather than ending the scan'
expect_eq "$STATUS" 0 'a malformed line does not fail the run'

# --- The window, which is what makes two runs comparable --------------------

fresh
skill adr
transcript old-session "$(skill_call adr)"
age_out
transcript recent-session "$(skill_call adr)"
run --no-snapshot
expect_eq "$(count_for adr)" 1 'an out-of-window transcript is not counted'
saw 'Transcripts in window: 1 (of 2 present)' 'the report distinguishes in-window from present'

# A skill whose only invocations aged out reads as unused — correct, and the reason the header warns
# against comparing raw counts across runs.
fresh
skill adr
transcript old-session "$(skill_call adr)"
age_out
run --no-snapshot
expect_eq "$(count_for adr)" 0 'a skill whose invocations all aged out reads as unused'
saw 'unused: adr' 'the aged-out skill is listed as unused'

# --- Inventory and what falls outside it ------------------------------------

# A skill invoked but not in the inventory is a built-in or a removed one. Folding it into the
# report would inflate the used count with things this repo does not own.
fresh
skill adr
transcript session-a "$(skill_call adr)" "$(skill_call some-builtin)"
run --no-snapshot
saw 'invoked but not in inventory' 'an invoked non-inventory skill is reported separately'
saw 'some-builtin (1)' 'the external skill is named with its count'
saw '1 used, 0 unused' 'the external skill does not inflate the inventory tally'

fresh
skill adr
transcript session-a "$(skill_call adr)"
run --no-snapshot
did_not_see 'invoked but not in inventory' 'the external section is omitted when there is nothing in it'

# agents/README.md is documentation, not an agent, and counting it would put a permanent
# never-invoked row in the report and the history.
fresh
agent debugger
printf 'not an agent\n' > "$FIX/agents/README.md"
transcript session-a "$(agent_call debugger)"
run --no-snapshot
did_not_see 'README' 'agents/README.md is not treated as an agent'
saw 'AGENTS (1)' 'the agent inventory counts only real agents'

# A directory under skills/ with no SKILL.md is not a skill. The harness syncs claude.ai org skills
# into a gitignored skills/synced/<uuid>/ tree, and counting it put a permanent zero row named
# `synced` in the report and the history.
fresh
skill adr
mkdir -p "$FIX/skills/synced/some-uuid/docs"
transcript session-a "$(skill_call adr)"
run --no-snapshot
did_not_see 'synced' 'a skills/ directory without SKILL.md is not treated as a skill'
saw 'SKILLS (1)' 'the skill inventory counts only directories with a SKILL.md'

# --- The snapshot, which is the durable artifact ----------------------------

fresh
skill adr
skill orientation-doc
agent debugger
transcript session-a "$(skill_call adr)"
run
if [ -f "$HISTORY" ]; then
    report true 'a snapshot run creates the history file'
else
    report false 'a snapshot run creates the history file' 'no history file'
fi
expect_eq "$(head -1 "$HISTORY")" \
    "$(printf 'date\tkind\tname\tinvocations\twindow_start\twindow_end')" \
    'the history file opens with a header row'
expect_eq "$(grep -c 'skill' "$HISTORY")" 2 'every inventory skill gets a row, used or not'
expect_eq "$(grep -c '	agent	' "$HISTORY")" 1 'every inventory agent gets a row'
saw 'Snapshot appended' 'the snapshot run says it appended'

# Appending must not rewrite the header — a second header mid-file would break any reader.
run
expect_eq "$(grep -c '^date	kind' "$HISTORY")" 1 'a second run does not write a second header'
expect_eq "$(grep -c '	skill	adr	' "$HISTORY")" 2 'a second run appends rather than replacing'

fresh
skill adr
transcript session-a "$(skill_call adr)"
run --no-snapshot
if [ -f "$HISTORY" ]; then
    report false '--no-snapshot writes nothing' 'the history file was created'
else
    report true '--no-snapshot writes nothing'
fi
did_not_see 'Snapshot appended' '--no-snapshot does not claim to have appended'

# --- Coverage: of the sessions that did a skill's action, how many loaded it first ---------------

# An invocation count can't tell a skill that is followed from one that is bypassed, because a
# loaded skill stays in context and is counted once however many commits follow. Coverage pairs the
# skill with the action it governs, and each case pairs a covered session with an uncovered one.
fresh
skill commit-message-guide
transcript covered "$(skill_call commit-message-guide)" "$(bash_call 'rtk git commit -m subject')" \
    "$(bash_call 'git commit --message other')"
transcript bypassed "$(bash_call 'git commit -m subject')"
run --no-snapshot
expect_eq "$(coverage_for commit-message-guide)" '1 of 2' 'a session committing without the guide is uncovered'

# Loading the guide after the first commit governed nothing that commit wrote.
fresh
skill commit-message-guide
transcript late "$(bash_call 'git commit -m subject')" "$(skill_call commit-message-guide)"
run --no-snapshot
expect_eq "$(coverage_for commit-message-guide)" '0 of 1' 'a skill loaded after the action does not cover it'

# Amending with --no-edit and creating a fixup write no message, so they are not the guide's action.
# A command merely mentioning git commit is not one either.
fresh
skill commit-message-guide
transcript reuse "$(bash_call 'git commit --amend --no-edit')" "$(bash_call 'git commit --fixup=abc123')" \
    "$(bash_call 'rtk grep git commit notes.md')"
run --no-snapshot
expect_eq "$(coverage_for commit-message-guide)" '0 of 0' 'message-less commits and mentions are not counted'

# A handoff is a top-level .md under .claude/handoffs/. Its artifacts/ subdirectory is not.
fresh
skill session-handoff
transcript wrote "$(write_call '/repo/.claude/handoffs/2026-12-15-pricing.md')"
transcript artifact "$(write_call '/repo/.claude/handoffs/artifacts/draft.md')"
run --no-snapshot
expect_eq "$(coverage_for session-handoff)" '0 of 1' 'only a top-level handoff write is the action'

# Amending an ADR is the adr skill's action as much as writing one.
fresh
skill adr
transcript drafted "$(skill_call adr)" "$(write_call '/repo/docs/adr/0031-flags.md')"
transcript amended "$(edit_call '/repo/docs/adr/0030-anchor.md')"
run --no-snapshot
expect_eq "$(coverage_for adr)" '1 of 2' 'a write or an edit under docs/adr/ is the adr action'

# A pair whose skill is not in the inventory has nothing of this repo's to measure.
fresh
skill adr
transcript session-a "$(bash_call 'git commit -m subject')"
run --no-snapshot
did_not_see 'commit-message-guide' 'a pair whose skill is absent from the inventory is omitted'

# The coverage snapshot goes to its own file, whose columns mean something different from the
# invocation history's.
fresh
skill commit-message-guide
transcript bypassed "$(bash_call 'git commit -m subject')"
run
expect_eq "$(head -1 "$COVERAGE")" \
    "$(printf 'date\tskill\taction\tsessions_acted\tsessions_covered\twindow_start\twindow_end')" \
    'the coverage file opens with a header row'
expect_eq "$(grep -c '	commit-message-guide	git commit	1	0	' "$COVERAGE")" 1 'a coverage row records acted and covered'
expect_eq "$(grep -c 'coverage' "$HISTORY")" 0 'coverage rows stay out of the invocation history'

fresh
skill commit-message-guide
transcript bypassed "$(bash_call 'git commit -m subject')"
run --no-snapshot
if [ -f "$COVERAGE" ]; then
    report false '--no-snapshot writes no coverage file' 'the coverage file was created'
else
    report true '--no-snapshot writes no coverage file'
fi

# --- Arguments and missing paths --------------------------------------------

fresh
run --help
expect_eq "$STATUS" 0 '--help exits 0'
saw 'Usage: usage-report.sh' '--help prints usage'

fresh
run --not-a-flag
expect_eq "$STATUS" 2 'an unknown option exits 2'

fresh
run stray-argument
expect_eq "$STATUS" 2 'an unexpected positional argument exits 2'

fresh
rm -rf "$FIX/skills"
run --no-snapshot
expect_eq "$STATUS" 2 'a missing skills directory exits 2'

fresh
rm -rf "$PROJECTS"
run --no-snapshot
expect_eq "$STATUS" 2 'a missing transcripts directory exits 2'

# WINDOW_DAYS feeds arithmetic and a label, so a non-numeric value has to be refused rather than
# silently producing a cutoff of zero and a window covering everything.
fresh
skill adr
WINDOW=notanumber run --no-snapshot
expect_eq "$STATUS" 2 'a non-numeric WINDOW_DAYS exits 2'

fresh
skill adr
WINDOW=0 run --no-snapshot
expect_eq "$STATUS" 2 'a zero WINDOW_DAYS exits 2'

fresh
skill adr
transcript session-a "$(skill_call adr)"
WINDOW=7 run --no-snapshot
saw 'last 7d' 'the window label reflects WINDOW_DAYS'

summary || exit 1
