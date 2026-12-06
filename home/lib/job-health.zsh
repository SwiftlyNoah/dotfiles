# Job health: each scheduled job leaves one small JSON file saying how its last run went, for
# whatever watches this Mac to read. Nothing here sends anything. A reader treats ok=false as a
# failure, and a file older than twice the job's cadence plus 30 minutes as a job that stopped.
#
#   source .../lib/job-health.zsh                    at the script's top level: arms the exit trap
#   job_health_start <label> <every_minutes> [log]   this run is <label>'s, expected that often
#   job_health_fail <summary>                        the run fails (the first summary is the one kept)
#   job_health_note <summary>                        the summary of a run that passes
#   JOB_HEALTH_STEP=<step>                           what an exit with an error status was doing
#
# The exit trap writes the file once, at the end of every run, an early exit or an error
# included: ${JOB_HEALTH_DIR:-~/.local/state/job-health}/<label>.json, replaced atomically
# (a temp file in the same folder, then mv), mode 0600 in a 0700 folder. For example:
#
#   {"v":1,"label":"mac-check","ok":false,"ran_at":"2026-12-05T21:00:01-05:00",
#    "summary":"8/10 pass, FAIL: Time Machine, Notifications",
#    "failing_since":"2026-12-04T21:00:02-05:00","every_minutes":1440,
#    "log":"/Users/me/Library/Logs/mac-check.log"}
#
# ran_at is when the run started; failing_since is the ran_at of the first failing run of the
# current streak, null when ok. A run is ok when nothing called job_health_fail and the script
# exits 0. The summary is one line of at most 199 characters.

typeset -g _job_health_label= _job_health_every= _job_health_log= _job_health_ran_at= _job_health_note=
typeset -ga _job_health_failures
typeset -g JOB_HEALTH_STEP=

job_health_start() { # label, every_minutes, [log]
  emulate -L zsh
  if [[ ! $1 =~ '^[A-Za-z0-9][A-Za-z0-9._-]*$' || ! $2 =~ '^[1-9][0-9]*$' ]]; then
    print -u2 -- "job-health: job_health_start <label> <every_minutes> [log], not: $*"
    return 1
  fi
  local format='%D{%Y-%m-%dT%H:%M:%S%z}' now
  now=${(%)format}
  _job_health_label=$1 _job_health_every=$2 _job_health_log=${3:-}
  _job_health_ran_at=${now[1,-3]}:${now[-2,-1]} # ISO 8601 wants the offset as -05:00
}

job_health_fail() { _job_health_failures+=("$1"); }
job_health_note() { _job_health_note=$1; }

# $1 as one JSON string in $REPLY: one line, quotes and backslashes escaped.
_job_health_string() {
  emulate -L zsh
  local s=${${1//[[:cntrl:]]/ }//\\/\\\\}
  REPLY="\"${s//\"/\\\"}\""
}

_job_health_write() { # exit status
  emulate -L zsh
  [[ -n $_job_health_label ]] || return 0
  local dir=${JOB_HEALTH_DIR:-$HOME/.local/state/job-health}
  local file=$dir/$_job_health_label.json ok=true summary since=null log=null previous tmp
  if (( $#_job_health_failures )); then
    ok=false summary=$_job_health_failures[1]
    (( $#_job_health_failures > 1 )) && summary+=" (and $(( $#_job_health_failures - 1 )) more)"
  elif (( $1 )); then
    ok=false summary="exited with status $1${JOB_HEALTH_STEP:+ during $JOB_HEALTH_STEP}"
  else
    summary=${_job_health_note:-ok}
  fi
  (( $#summary > 199 )) && summary="${summary[1,196]}..."
  if [[ $ok == false ]]; then
    # A streak goes on while the last run also failed; anything else starts one now.
    [[ -r $file ]] && previous=$(<$file)
    if [[ $previous =~ '"ok"[[:space:]]*:[[:space:]]*false' &&
      $previous =~ '"failing_since"[[:space:]]*:[[:space:]]*("[-+:T0-9]+")' ]]; then
      since=$match[1]
    else
      since="\"$_job_health_ran_at\""
    fi
  fi
  _job_health_string $summary; summary=$REPLY
  [[ -n $_job_health_log ]] && { _job_health_string $_job_health_log; log=$REPLY; }
  (
    umask 077
    mkdir -p $dir && chmod 700 $dir &&
      tmp=$(mktemp "$dir/.$_job_health_label.json.XXXXXX") &&
      print -r -- "{\"v\":1,\"label\":\"$_job_health_label\",\"ok\":$ok,\"ran_at\":\"$_job_health_ran_at\",\"summary\":$summary,\"failing_since\":$since,\"every_minutes\":$_job_health_every,\"log\":$log}" >$tmp &&
      mv -f $tmp $file ||
      { [[ -z $tmp ]] || rm -f $tmp; print -u2 -- "job-health: could not write $file"; }
  )
  return 0
}

trap '_job_health_write $?' EXIT
# A signal ends the run through the exit trap too, so it still reports.
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
