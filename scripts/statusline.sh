#!/usr/bin/env bash
# statusline.sh — the statusLine command. Wraps the Claude Usage app's statusline-command.sh.
#
# The app rewrites statusline-command.sh from its own template on update, dropping anything added
# to it. So the local additions live here instead, around the app's script rather than inside it:
#
#   - the per-session context reading (statusline-context-cache.sh), which
#     hooks/context-usage-notice.sh and context-usage.sh read back
#   - the HEAD commit's short SHA after the branch name
#
# The SHA is added to the rendered output, after the app's `⎇ <branch>` segment. Its color is
# taken from the app's separator, so it follows whatever color mode the app is configured with.
# Where the anchor isn't found — the branch segment switched off, a detached HEAD (the app shows
# no segment then), or a template that renders the branch differently — the output passes through
# unchanged.
#
# STATUSLINE_TEMPLATE overrides the wrapped script's path, for the test suite.

template="${STATUSLINE_TEMPLATE:-$HOME/.claude/statusline-command.sh}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

input=$(cat)

printf '%s' "$input" | "$here/statusline-context-cache.sh"

output=$(printf '%s' "$input" | "$template")
status=$?

reset=$'\033[0m'
branch=$(git branch --show-current 2>/dev/null)
if [ -n "$branch" ]; then
  sha=$(git rev-parse --short HEAD 2>/dev/null)
  anchor="⎇ ${branch}${reset}"
  if [ -n "$sha" ] && [[ "$output" == *"$anchor"* ]]; then
    # The app renders its separator as "<color> │ <reset>", so the escape sequence immediately
    # before the first " │ " is the separator color. With no separator there is nothing to copy.
    sha_color=""
    before_separator="${output%% │ *}"
    if [ "$before_separator" != "$output" ] && [[ "$before_separator" =~ ($'\033'\[[0-9\;]*m)$ ]]; then
      sha_color="${BASH_REMATCH[1]}"
    fi
    output="${output/"$anchor"/"${anchor} ${sha_color}${sha}${reset}"}"
  fi
fi

printf '%s\n' "$output"
exit "$status"
