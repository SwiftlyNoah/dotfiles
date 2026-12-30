#!/bin/sh
# Claude Code SessionStart hook: tell herdr to bring this session back with `cc`.
#
# herdr's own hook (herdr-agent-state.sh, beside this one and managed by herdr) reports the
# session, and herdr then restores the pane with plain `claude --resume <id>`. This reports
# the same session with a resume command of our own, so a restored pane comes back through
# claude-pool with the pool's saved defaults, exactly as `cc` would start it.
#
# herdr takes a resume command only from the reporter that holds the pane (resume_not_accepted:
# "report its state with pane.report_agent first"), and a second after start the pane is
# sometimes not held yet. So a refused report is tried again, at 1, 3, 8 and 20 seconds after
# start, and only the last refusal is logged, in herdr's own words. Nothing here takes the pane
# itself (report-agent or release-agent): that would change what herdr shows for it.

[ "${HERDR_ENV:-}" = "1" ] || exit 0
[ -n "${HERDR_PANE_ID:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
command -v claude-pool >/dev/null 2>&1 || exit 0

input=$(cat)
id=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -n "$id" ] || exit 0
[ -z "$(printf '%s' "$input" | jq -r '.agent_id // empty')" ] || exit 0 # subagents
path=$(printf '%s' "$input" | jq -r '.transcript_path // empty')
start=$(printf '%s' "$input" | jq -r '.source // empty')

log="${HERDR_CC_RESUME_LOG:-$HOME/Library/Logs/herdr-cc-resume.log}"
mkdir -p "$(dirname "$log")"
# The waits between tries, in seconds. The tests shorten them.
delays="${HERDR_CC_RESUME_DELAYS:-1 2 5 12}"

# A later session in the same pane (/clear, a pool move) must win over a retry of this one, so
# each try first checks that this session is still the pane's latest.
latest="${TMPDIR:-/tmp}/herdr-cc-resume.$(printf '%s' "$HERDR_PANE_ID" | tr -c 'A-Za-z0-9_-' '_')"
printf '%s\n' "$id" >"$latest" 2>/dev/null

# herdr's hook reports at the same moment with seq = the time in nanoseconds. Reporting later,
# with a larger seq, makes this report the one herdr keeps. Pass along everything herdr's own
# report carries, so this one replaces it without losing anything. The tries run detached with
# their output redirected, so the hook returns at once.
(
  tries=0
  err=""
  for delay in $delays; do
    sleep "$delay"
    tries=$((tries + 1))
    [ "$(cat "$latest" 2>/dev/null)" = "$id" ] || exit 0 # a newer session reports for this pane
    set -- --source herdr:claude --agent claude --seq "$(date +%s)000000000" \
      --agent-session-id "$id"
    [ -n "$path" ] && set -- "$@" --agent-session-path "$path"
    [ -n "$start" ] && set -- "$@" --session-start-source "$start"
    if err=$("${HERDR_BIN_PATH:-herdr}" pane report-agent-session "$HERDR_PANE_ID" "$@" \
      -- claude-pool "$id" 2>&1 >/dev/null); then
      exit 0
    fi
    case $err in
      *resume_not_accepted*) ;; # the pane isn't held yet: try again
      *) break ;;                # any other error won't clear by waiting
    esac
  done
  printf '%s pane %s, session %s (%s): report failed on try %s: %s\n' \
    "$(date '+%F %T')" "$HERDR_PANE_ID" "$id" "${start:-?}" "$tries" \
    "$(printf '%s' "$err" | tr '\n' ' ' | cut -c1-300)" >>"$log"
) </dev/null >/dev/null 2>>"$log" &
