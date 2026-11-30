#!/usr/bin/env bash
# Checks over statusline.sh, the statusLine wrapper around the Claude Usage app's script:
#
#   ./scripts/test/run-statusline.sh
#
# The wrapped script is replaced by a stand-in (STATUSLINE_TEMPLATE) that prints a fixed line in
# the app's shape, so the cases control exactly what the SHA has to be spliced into. They run inside
# a temp git repo, so the branch and SHA are known values, and under a temp HOME so the context
# cache lands in a fixture.
#
# No framework, no `set -e`, non-zero exit at the end.

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="$(cd "$TEST_DIR/.." && pwd)/statusline.sh"

if [ ! -x "$SUBJECT" ]; then
    echo "run-statusline: $SUBJECT is missing or not executable." >&2
    exit 1
fi

. "$(cd "$TEST_DIR/../.." && pwd)/test/_harness.sh"

WORK_DIR="$(mktemp -d)"
cleanup() { [ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR"; }
trap cleanup EXIT

FAKE_HOME="$WORK_DIR/home"
REPO="$WORK_DIR/repo"
TEMPLATE="$WORK_DIR/template.sh"
mkdir -p "$FAKE_HOME/.claude"

ESC=$'\033'
RESET="${ESC}[0m"
GREEN="${ESC}[0;32m"
GRAY="${ESC}[0;90m"
SEP="${GRAY} │ ${RESET}"

git init --quiet --initial-branch=main "$REPO"
git -C "$REPO" -c user.name=Tester -c user.email=tester@example.com \
    commit --quiet --allow-empty --message 'initial'
SHA=$(git -C "$REPO" rev-parse --short HEAD)

# template <rendered line> — a stand-in for the app's script that prints the line verbatim.
template() {
    printf '#!/usr/bin/env bash\ncat > /dev/null\nprintf %%s %q\n' "$1" > "$TEMPLATE"
    chmod +x "$TEMPLATE"
}

PAYLOAD='{"session_id":"sess-a","workspace":{"current_dir":"/work/shipping-tracker"},"context_window":{"context_window_size":200000,"current_usage":{"input_tokens":50000}}}'

run() {
    OUT=$(cd "$REPO" && printf '%s' "$PAYLOAD" | HOME="$FAKE_HOME" STATUSLINE_TEMPLATE="$TEMPLATE" "$SUBJECT")
    STATUS=$?
}

# --- The SHA follows the branch ---------------------------------------------

template "repo${SEP}${GREEN}⎇ main${RESET}${SEP}Opus"
run
expect_eq "$OUT" "repo${SEP}${GREEN}⎇ main${RESET} ${GRAY}${SHA}${RESET}${SEP}Opus" \
    'the SHA follows the branch name in the separator color'
expect_eq "$STATUS" 0 'exits with the template status'

# The color is read from the template's separator, not hardcoded, so a configured color carries.
template "repo${ESC}[38;5;99m │ ${RESET}${GREEN}⎇ main${RESET}"
run
expect_eq "$OUT" "repo${ESC}[38;5;99m │ ${RESET}${GREEN}⎇ main${RESET} ${ESC}[38;5;99m${SHA}${RESET}" \
    'a configured separator color is reused for the SHA'

# A branch segment standing alone has no separator to copy a color from.
template "${GREEN}⎇ main${RESET}"
run
expect_eq "$OUT" "${GREEN}⎇ main${RESET} ${SHA}${RESET}" 'with no separator the SHA is uncolored'

# --- Passing through --------------------------------------------------------

template "repo${SEP}Opus"
run
expect_eq "$OUT" "repo${SEP}Opus" 'with the branch segment switched off the output is unchanged'

git -C "$REPO" switch --quiet --detach
template "repo${SEP}Opus"
run
expect_eq "$OUT" "repo${SEP}Opus" 'a detached HEAD leaves the output unchanged'
git -C "$REPO" switch --quiet main

# Git forbids glob characters in branch names but allows `&`, which bash 5.2's patsub_replacement
# expands to the matched text in an unquoted replacement.
git -C "$REPO" switch --quiet --create 'fix/this&that'
template "repo${SEP}${GREEN}⎇ fix/this&that${RESET}"
run
expect_eq "$OUT" "repo${SEP}${GREEN}⎇ fix/this&that${RESET} ${GRAY}${SHA}${RESET}" \
    'a branch name containing & is spliced literally'
git -C "$REPO" switch --quiet main

# --- The template's exit status ---------------------------------------------

printf '#!/usr/bin/env bash\ncat > /dev/null\necho partial\nexit 3\n' > "$TEMPLATE"
run
expect_eq "$STATUS" 3 "the template's exit status is passed through"

# --- The context cache ------------------------------------------------------

template "repo"
rm -rf "$FAKE_HOME/.claude/.context-usage"
run
expect_eq "$(grep '^CONTEXT_PCT=' "$FAKE_HOME/.claude/.context-usage/sess-a" 2>/dev/null | cut -d= -f2)" 25 \
    'the context reading is written for the session'

summary || exit 1
