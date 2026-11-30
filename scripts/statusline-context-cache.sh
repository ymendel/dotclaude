#!/usr/bin/env bash
# statusline-context-cache.sh — record the context-window reading for this session.
#
#   printf '%s' "$input" | ./scripts/statusline-context-cache.sh
#
# Reads the statusline JSON on stdin and writes ~/.claude/.context-usage/<session_id>, which
# hooks/context-usage-notice.sh and scripts/context-usage.sh read back. Prints nothing, so it can
# run inside the statusline without touching what it renders, and always exits 0.
#
# Called by scripts/statusline.sh, the wrapper around the Claude Usage app's statusline-command.sh,
# which the app rewrites on update.
#
# One file per session. Every session on this machine shares ~/.claude, so a single shared file
# would flip between concurrent sessions and the hook would read whichever rendered last. Old
# files are pruned on a session's first write rather than on every render.
#
# Field paths per the statusline docs (code.claude.com/docs/en/statusline, checked 2026-11-30).
# current_usage is null before the first response and after /compact, which counts as zero — an
# under-report, and context only grows within a session, so that is the safe direction.

command -v jq &>/dev/null || exit 0

input=$(cat)

fields=$(jq -r '[
    .session_id // "",
    .workspace.current_dir // "",
    (.context_window.current_usage.input_tokens // 0),
    (.context_window.current_usage.cache_creation_input_tokens // 0),
    (.context_window.current_usage.cache_read_input_tokens // 0),
    (.context_window.context_window_size // 0)
  ] | @tsv' <<<"$input" 2>/dev/null) || exit 0

IFS=$'\t' read -r session_id current_dir input_tokens cache_create cache_read context_size <<<"$fields"

[ -n "$session_id" ] || exit 0
for value in "$input_tokens" "$cache_create" "$cache_read" "$context_size"; do
  case "$value" in
    '' | *[!0-9]*) exit 0 ;;
  esac
done
[ "$context_size" -gt 0 ] || exit 0

current_tokens=$((input_tokens + cache_create + cache_read))
context_pct=$((current_tokens * 100 / context_size))

cache_dir="$HOME/.claude/.context-usage"
cache_file="$cache_dir/$session_id"
if [ ! -f "$cache_file" ]; then
  mkdir -p "$cache_dir"
  find "$cache_dir" -type f -mtime +2 -delete 2>/dev/null
fi

printf 'TIMESTAMP=%s\nCONTEXT_PCT=%s\nCONTEXT_TOKENS=%s\nCONTEXT_SIZE=%s\nCWD=%s\n' \
  "$(date +%s)" "$context_pct" "$current_tokens" "$context_size" "$current_dir" \
  > "$cache_file" 2>/dev/null

exit 0
