#!/bin/zsh
# Checks what home/lib/job-health.zsh leaves in a job's file for each way a run can end.
# Run: zsh home/lib/job-health.test.zsh
# Each job is its own zsh, so the exit trap runs as it does in a real job. HOME and
# JOB_HEALTH_DIR point into a temp folder, so nothing is written anywhere else.
emulate -L zsh
lib=${0:A:h}/job-health.zsh
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export HOME=$tmp/home JOB_HEALTH_DIR=$tmp/health
file=$JOB_HEALTH_DIR/t.json
integer fails=0 job_status

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }

job() { # zsh code to run as a job, after sourcing the helper; sets $job_status
  zsh -f -c 'source $0 && eval $1' $lib $1 >$tmp/stdout 2>$tmp/stderr
  job_status=$?
}

expect() { # what is being checked, a jq condition on $file
  if jq -e $2 $file >/dev/null 2>&1; then pass $1; else fail $1 "$2, got: $(<$file)"; fi
}

seed() { # ok, failing_since: a file from an earlier run
  mkdir -p $JOB_HEALTH_DIR
  print -r -- "{\"v\":1,\"label\":\"t\",\"ok\":$1,\"ran_at\":\"2026-01-02T03:00:00-05:00\",\"summary\":\"x\",\"failing_since\":$2,\"every_minutes\":60,\"log\":null}" >$file
}

# A run that passes, and the file's own rules.
job 'job_health_start t 60 /var/log/t.log; job_health_note "3 removed"'
expect "an ok run" '. == {v: 1, label: "t", ok: true, ran_at: .ran_at, summary: "3 removed",
  failing_since: null, every_minutes: 60, log: "/var/log/t.log"}'
expect "ran_at is ISO 8601 with its offset" \
  '.ran_at | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[-+][0-9]{2}:[0-9]{2}$")'
[[ -n $file(N.f600) && -n $JOB_HEALTH_DIR(N/f700) ]] && pass "file 0600 in a 0700 folder" ||
  fail "file 0600 in a 0700 folder" "$(ls -ld $JOB_HEALTH_DIR $file)"
[[ ! -s $tmp/stdout && ! -s $tmp/stderr ]] && pass "prints nothing" || fail "prints nothing" "$(<$tmp/stdout)$(<$tmp/stderr)"
[[ ! -e $HOME/.local/state/job-health ]] && pass "JOB_HEALTH_DIR replaces the default folder" ||
  fail "JOB_HEALTH_DIR replaces the default folder"
job 'job_health_start t 60'
expect "a run without a note says ok" '.ok and .summary == "ok"'

# A run that fails.
job 'job_health_start t 60; job_health_fail "copy failed"; job_health_fail "move failed"'
expect "a failing run keeps its first summary and counts the rest" \
  '.ok == false and .summary == "copy failed (and 1 more)" and .failing_since == .ran_at and .log == null'
job 'job_health_start t 60; job_health_fail "2/3 pass"; exit 1'
expect "a recorded failure is the summary of an exit with an error" '.ok == false and .summary == "2/3 pass"'
(( job_status == 1 )) && pass "the job's exit status stays its own" || fail "the job's exit status stays its own" $job_status

# failing_since: kept while the runs keep failing, cleared by a run that passes.
seed false '"2026-01-01T03:00:00-05:00"'
job 'job_health_start t 60; job_health_fail again'
expect "failing_since carries on from the last failing run" \
  '.failing_since == "2026-01-01T03:00:00-05:00" and .ran_at != .failing_since'
job 'job_health_start t 60; job_health_fail and again'
expect "failing_since lasts the whole streak" '.failing_since == "2026-01-01T03:00:00-05:00"'
job 'job_health_start t 60'
expect "a run that passes clears failing_since" '.ok and .failing_since == null'
job 'job_health_start t 60; job_health_fail anew'
expect "the next failure starts a new streak" '.failing_since == .ran_at'
seed true null
job 'job_health_start t 60; job_health_fail first'
expect "a failure after an ok run starts a streak" '.failing_since == .ran_at'
print -r -- 'not json "failing_since":"2020-01-01T00:00:00+00:00"' >$file
job 'job_health_start t 60; job_health_fail first'
expect "a file that doesn't parse starts a streak" '.failing_since == .ran_at'

# Early exits still write.
job 'setopt err_exit; job_health_start t 60; JOB_HEALTH_STEP="npm globals"; false; job_health_note never'
expect "an error under err_exit" '.ok == false and .summary == "exited with status 1 during npm globals"'
(( job_status == 1 )) && pass "err_exit keeps its status" || fail "err_exit keeps its status" $job_status
job 'setopt no_unset; job_health_start t 60; print $not_set'
expect "an unset variable under no_unset" '.ok == false and .summary == "exited with status 1"'
job 'job_health_start t 60; exit 4'
expect "an exit with an error status" '.ok == false and .summary == "exited with status 4"'
job 'job_health_start t 60; job_health_note "deploy day"; exit 0; job_health_fail never'
expect "an early exit 0" '.ok and .summary == "deploy day"'
job 'job_health_start t 60; kill -TERM $$; job_health_note never'
expect "a SIGTERM" '.ok == false and .summary == "exited with status 143"'
(( job_status == 143 )) && pass "a SIGTERM exits 143" || fail "a SIGTERM exits 143" $job_status

# The summary is one line of JSON, under 200 characters.
export SUMMARY=$'line one\ntwo\t"quoted" back\\slash'
job 'job_health_start t 60; job_health_fail $SUMMARY'
expect "the summary is escaped onto one line" '.summary == "line one two \"quoted\" back\\slash"'
SUMMARY=${(l:300::x:)}
job 'job_health_start t 60; job_health_note $SUMMARY'
expect "a long summary is cut to 199 characters" '(.summary | length) == 199 and (.summary | endswith("x..."))'
unset SUMMARY

# Atomic: a temp file in the same folder, then mv; a failed write leaves the last file whole.
job 'mv() { print -r -- "$@" >$JOB_HEALTH_DIR/../mv-args; command mv "$@"; }; job_health_start t 60'
[[ $(<$tmp/mv-args) == "-f $JOB_HEALTH_DIR/.t.json."??????" $file" ]] &&
  pass "written to a temp file in its folder, then moved" || fail "written to a temp file in its folder, then moved" "$(<$tmp/mv-args)"
before=$(<$file)
job 'mv() { return 1; }; job_health_start t 60; job_health_fail lost'
leftovers=($JOB_HEALTH_DIR/.*(N))
[[ $(<$file) == $before && ! -s $tmp/stdout && $(<$tmp/stderr) == *"job-health: could not write $file"* && $#leftovers == 0 ]] &&
  pass "a write that fails leaves the last file and no temp file" ||
  fail "a write that fails leaves the last file and no temp file" "$(<$file) $(<$tmp/stderr) $leftovers"

# The default folder, made private along the way.
unset JOB_HEALTH_DIR
job 'job_health_start t 1440'
default=$HOME/.local/state/job-health
[[ -n $default/t.json(N.f600) && -n $default(N/f700) ]] && pass "the default folder is ~/.local/state/job-health" ||
  fail "the default folder is ~/.local/state/job-health" "$(ls -lR $HOME)"
export JOB_HEALTH_DIR=$tmp/health

# A label that isn't a plain file name, or a cadence that isn't a whole number of minutes.
rm -f $file
job 'job_health_start ../t 60'
job 'job_health_start t 0'
[[ ! -e $file && ! -e $tmp/t.json && $(<$tmp/stderr) == "job-health: job_health_start"* ]] &&
  pass "a bad label or cadence writes nothing" || fail "a bad label or cadence writes nothing" "$(<$tmp/stderr)"

(( fails == 0 ))
