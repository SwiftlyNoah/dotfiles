# Log rotation without root, for the logs this account's dotfiles jobs write.
#
#   job_logs                    sets $reply to the logs this account's launchd jobs from
#                               home.nix write, read from their installed plists
#                               (org.nix-community.home.*), so no other log is ever rotated
#   rotate_logs [-n] <log>...   gzips each log over LOG_ROTATE_MAX_BYTES (10 MB) to <log>.1.gz
#                               and empties it, moving older copies to .2.gz and .3.gz and
#                               deleting any beyond LOG_ROTATE_KEEP (3). Prints one line per log
#                               it rotates (with -n it only prints them), and returns 1 when a
#                               log could not be rotated.
#
# A log is copied and then emptied in place, never renamed: launchd keeps a job's log open for
# appending, so a renamed log would go on taking the job's writes. Whatever a job writes between
# the copy and the emptying, a fraction of a second, is lost. Only regular files this account
# owns are rotated (never a link), and the gzip copies are 0600.

zmodload -F zsh/stat b:zstat

job_logs() {
  emulate -L zsh
  local plist key log
  local -aU logs
  for plist in $HOME/Library/LaunchAgents/org.nix-community.home.*.plist(N.); do
    for key in StandardOutPath StandardErrorPath; do
      log=$(/usr/bin/plutil -extract $key raw -o - $plist 2>/dev/null) && logs+=($log)
    done
  done
  reply=($logs)
}

rotate_logs() {
  emulate -L zsh
  integer dry=0 failed=0 n max=${LOG_ROTATE_MAX_BYTES:-10485760} keep=${LOG_ROTATE_KEEP:-3}
  local log old tmp
  local -a size
  [[ ${1:-} == -n ]] && { dry=1; shift; }
  (( keep >= 1 )) || keep=1
  for log in ${^@}(N.UL+$max); do
    zstat -A size +size -- $log
    print -r -- "rotate $(( size[1] / 1048576 ))M  $log  (over $(( max / 1048576 )) MB; gzipped to ${log:t}.1.gz, $keep kept)"
    (( dry )) && continue
    if tmp=$(mktemp "$log.XXXXXX") && gzip -c -- $log >|$tmp; then
      for old in $log.<->.gz(N); do
        n=${${old%.gz}##*.}
        (( n < keep )) || rm -f -- $old
      done
      for (( n = keep - 1; n >= 1; n-- )); do
        [[ ! -e $log.$n.gz ]] || mv -f -- $log.$n.gz $log.$(( n + 1 )).gz
      done
      mv -f -- $tmp $log.1.gz && : >|$log && continue
    fi
    [[ -z $tmp || ! -e $tmp ]] || rm -f -- $tmp
    print -u2 -r -- "could not rotate $log"
    failed=1
  done
  return failed
}
