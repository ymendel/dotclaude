#!/usr/bin/env bash
# Checks over statusline-context-cache.sh, the writer of the per-session context reading:
#
#   ./scripts/test/run-statusline-context-cache.sh
#
# The writer runs inside the statusline, so it must print nothing and never fail, and what it
# writes is what hooks/context-usage-notice.sh and context-usage.sh parse.
#
# Isolation is a temp HOME. No framework, no `set -e`, non-zero exit at the end.

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="$(cd "$TEST_DIR/.." && pwd)/statusline-context-cache.sh"

if [ ! -x "$SUBJECT" ]; then
    echo "run-statusline-context-cache: $SUBJECT is missing or not executable." >&2
    exit 1
fi

. "$(cd "$TEST_DIR/../.." && pwd)/test/_harness.sh"

WORK_DIR="$(mktemp -d)"
cleanup() { [ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR"; }
trap cleanup EXIT

FAKE_HOME="$WORK_DIR/home"
CACHE_DIR="$FAKE_HOME/.claude/.context-usage"

fresh() {
    rm -rf "$FAKE_HOME"
    mkdir -p "$FAKE_HOME/.claude"
}

# run <json> — pipe a statusline payload to the subject.
run() {
    OUT=$(printf '%s' "$1" | HOME="$FAKE_HOME" "$SUBJECT" 2>&1)
    STATUS=$?
}

field() {
    grep "^$2=" "$CACHE_DIR/$1" | cut -d= -f2-
}

payload() {
    printf '{"session_id":"%s","workspace":{"current_dir":"/work/shipping-tracker"},"context_window":{"context_window_size":%s,"current_usage":%s}}' \
        "$1" "$2" "$3"
}

# --- A normal reading -------------------------------------------------------

fresh
run "$(payload sess-a 200000 '{"input_tokens":4000,"cache_creation_input_tokens":6000,"cache_read_input_tokens":74000}')"
expect_eq "$OUT" '' 'prints nothing, so the statusline render is untouched'
expect_eq "$STATUS" 0 'a normal reading exits 0'
expect_eq "$(field sess-a CONTEXT_TOKENS)" 84000 'tokens sum input, cache creation and cache read'
expect_eq "$(field sess-a CONTEXT_PCT)" 42 'the percentage is tokens over window size'
expect_eq "$(field sess-a CONTEXT_SIZE)" 200000 'the window size is recorded'
expect_eq "$(field sess-a CWD)" /work/shipping-tracker 'the working directory is recorded'
if [[ "$(field sess-a TIMESTAMP)" =~ ^[0-9]+$ ]]; then
    report true 'a numeric timestamp is recorded'
else
    report false 'a numeric timestamp is recorded' "got: $(field sess-a TIMESTAMP)"
fi

# Sessions write separate files, so concurrent sessions do not overwrite each other.
run "$(payload sess-b 200000 '{"input_tokens":20000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}')"
expect_eq "$(field sess-a CONTEXT_PCT)" 42 'a second session leaves the first reading alone'
expect_eq "$(field sess-b CONTEXT_PCT)" 10 'a second session gets its own file'

# --- Null usage counts as zero ----------------------------------------------

fresh
run "$(payload sess-a 200000 null)"
expect_eq "$(field sess-a CONTEXT_PCT)" 0 'null current_usage (before a response, after /compact) records zero'

# --- Nothing to write -------------------------------------------------------

fresh
run '{"context_window":{"context_window_size":200000,"current_usage":{"input_tokens":1}}}'
expect_eq "$STATUS" 0 'a payload with no session id still exits 0'
if [ -d "$CACHE_DIR" ] && [ -n "$(ls -A "$CACHE_DIR")" ]; then
    report false 'a payload with no session id writes nothing'
else
    report true 'a payload with no session id writes nothing'
fi

fresh
run "$(payload sess-a 0 '{"input_tokens":1}')"
if [ -f "$CACHE_DIR/sess-a" ]; then
    report false 'a zero window size writes nothing rather than dividing by zero'
else
    report true 'a zero window size writes nothing rather than dividing by zero'
fi

fresh
run 'not json'
expect_eq "$OUT" '' 'malformed input prints nothing'
expect_eq "$STATUS" 0 'malformed input still exits 0'

# --- Pruning ----------------------------------------------------------------

fresh
mkdir -p "$CACHE_DIR"
printf 'CONTEXT_PCT=5\n' > "$CACHE_DIR/old-session"
touch -t 202601010000 "$CACHE_DIR/old-session"
run "$(payload sess-new 200000 '{"input_tokens":1000}')"
if [ -f "$CACHE_DIR/old-session" ]; then
    report false "a session's first write prunes readings older than two days"
else
    report true "a session's first write prunes readings older than two days"
fi

summary || exit 1
