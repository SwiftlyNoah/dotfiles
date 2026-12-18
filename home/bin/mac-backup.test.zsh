#!/bin/zsh
# Checks mac-backup on a made-up home: init with a stand-in Keychain, run (what goes in, what
# stays out, the git bundles, thinning, job health), drill (a sample restores identical, and a
# file changed behind restic's back is caught), one run at a time, a config of the wrong shape
# refused before anything runs, a partial run thinning nothing, ~/medical kept out in any case,
# and targets that are not mounted, not writable or denied by macOS. Then an ssh target, another
# Mac serving an append-only repository: init's key and the config it asks for, backups that
# take and deletes that are refused, the drill, and staleAfterDays (a Mac asleep within the
# window and past it, and a Mac that answers and turns this one away failing at once), the
# hourly catch-up (due or not, failing past the window, never two at once, a Mac that falls
# asleep partway through and a later catch-up that finishes), with the new keys' config checks.
# Run: zsh home/bin/mac-backup.test.zsh, with restic and rclone on PATH (home.nix installs
# restic; before a rebuild, nix shell nixpkgs#restic nixpkgs#rclone -c zsh home/bin/mac-backup.test.zsh).
# restic, rclone and git are the real ones, on temp folders. The Keychain and ssh are stubs that
# mac-backup runs by their absolute paths (MAC_BACKUP_SECURITY, MAC_BACKUP_SSH), so the real
# ones are never reached; the ssh stub runs the serving Mac's forced command here. HOME, job
# health, restic's cache, mac-backup's state and the drill's restore folder are all inside one
# temp folder. mac-backup runs as zsh -f, so nix-darwin's /etc/zshenv leaves the PATH given
# here alone.
emulate -L zsh
setopt extended_glob
mac_backup=${0:A:h}/mac-backup
integer fails=0

missing=(${(f)"$(for tool in restic rclone git jq ssh-keygen; (( $+commands[$tool] )) || print $tool)"})
if (( $#missing )); then
  print "FAIL  not on PATH: $missing (nix shell nixpkgs#restic nixpkgs#rclone -c zsh $0); PATH=$PATH"
  exit 1
fi

root=$(mktemp -d)
trap '[[ -x /usr/bin/chflags ]] && /usr/bin/chflags -R nouchg $root; chmod -R u+w $root; rm -rf $root' EXIT
export HOME=$root/home USER=mac-backup-test JOB_HEALTH_DIR=$root/health MAC_BACKUP_TMP=$root/tmp
export MAC_BACKUP_SECURITY="$root/key chain/security" STUB_KEYCHAIN=$root/keychain
# A made-up /Volumes, and a stand-in tmutil whose one Time Machine destination is in it.
export MAC_BACKUP_VOLUMES=$root/Volumes MAC_BACKUP_TMUTIL=$root/tmutil
export RESTIC_CACHE_DIR=$root/cache DOTFILES_LOCAL_CONFIG=$root/config.json
# A made-up LocalHostName: scutil can fail on a busy Mac, which would make this Mac's name differ
# between the test and mac-backup.
export MAC_BACKUP_HOST=Test-Mac
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset RESTIC_REPOSITORY RESTIC_PASSWORD RESTIC_PASSWORD_FILE RESTIC_PASSWORD_COMMAND RESTIC_HOST
mkdir -p $HOME $MAC_BACKUP_TMP $STUB_KEYCHAIN ${MAC_BACKUP_SECURITY:h}

same() { # what, want, got
  [[ $3 == $2 ]] && print "ok    $1" || { print "FAIL  $1\n      want: $2\n      got:  $3"; fails+=1; }
}
like() { # what, pattern, got
  [[ $3 == $~2 ]] && print "ok    $1" || { print "FAIL  $1\n      want: $2\n      got:  $3"; fails+=1; }
}
yes() { # what, command...
  local what=$1; shift
  "$@" && print "ok    $what" || { print "FAIL  $what"; fails+=1; }
}
no() { # what, command...
  local what=$1; shift
  ! "$@" && print "ok    $what" || { print "FAIL  $what"; fails+=1; }
}
health() { # label: its summary, or "(none)", in REPLY; ok or failed in $ok
  local file=$JOB_HEALTH_DIR/$1.json
  [[ -f $file ]] || { REPLY="(none)" ok=; return; }
  REPLY=$(jq -r .summary $file) ok=$(jq -r 'if .ok then "ok" else "failed" end' $file)
}
config() { # sources JSON, [repository], [bundles JSON]
  print -r -- "{\"backup\": {\"targets\": [{\"name\": \"disk\", \"repository\": \"${2:-~/disk/restic}\"}],
    \"sources\": $1, \"bundles\": ${3:-[\"~/coding\"]}}}" >$DOTFILES_LOCAL_CONFIG
}
mb() { out=$(zsh -f $mac_backup "$@" 2>&1); st=$?; }
in_snapshot() { zsh -f $mac_backup restic disk ls latest 2>/dev/null | grep -xF -- $HOME/$1 >/dev/null; }

# A stand-in for /usr/bin/security: each item is a file in $STUB_KEYCHAIN, <account>.<service>.
# It logs every command line it gets, so the test can prove no password was ever in one.
print -r -- '#!/bin/zsh
print -r -- "$*" >>$STUB_KEYCHAIN/argv
item() {
  local a s
  while (( $# )); do case $1 in -a) a=$2; shift ;; -s) s=$2; shift ;; esac; shift; done
  REPLY=$STUB_KEYCHAIN/$a.$s
}
if [[ $1 == -i ]]; then
  read -r line || exit 1
  words=(${(z)line})
  [[ $words[1] == add-generic-password ]] || exit 1
  item $words[2,-1]
  [[ ! -e $REPLY ]] || exit 45
  integer w=$words[(i)-w]
  print -r -- $words[w+1] >$REPLY
elif [[ $1 == find-generic-password ]]; then
  item "$@"
  [[ -f $REPLY ]] || exit 44
  [[ ${@[-1]} != -w ]] || print -r -- "$(<$REPLY)"
else
  exit 1
fi' >$MAC_BACKUP_SECURITY
chmod +x $MAC_BACKUP_SECURITY
print -r -- '#!/bin/zsh
[[ $1 == destinationinfo ]] || exit 1
print "===================================================="
print "Name          : Listed"
print "Kind          : Local"
print "Mount Point   : '"$MAC_BACKUP_VOLUMES"'/Listed"' >$MAC_BACKUP_TMUTIL
chmod +x $MAC_BACKUP_TMUTIL

# The made-up home.
mkdir -p $HOME/me/notes/.git $HOME/me/bulk $HOME/me/app/node_modules/dep $HOME/me/tool/__pycache__ \
  $HOME/me/tagged $HOME/me/read-only $HOME/Documents/Claude $HOME/.config/claude-pool $HOME/.config/gh \
  $HOME/.config/tool $HOME/.config/configstore $HOME/.config/gcloud/legacy_credentials $HOME/medical
for i in {1..40}; print -r -- "made-up line $i $RANDOM$RANDOM" >$HOME/me/bulk/file-$i.txt
print "made-up plan" >$HOME/me/notes/plan.md
print "made-up keynote" >$HOME/me/notes/keynote.md # *key* is excluded only inside ~/.config
print "made-up brackets" >"$HOME/me/notes/odd [name]*.txt"
for i in 1 2; print "made-up kept $i" >$HOME/me/read-only/file-$i.txt
chmod 555 $HOME/me/read-only # restic restores the mode: the drill still removes what it restored
print "ref: refs/heads/main" >$HOME/me/notes/.git/HEAD
print "rebuildable" >$HOME/me/app/node_modules/dep/index.js
print "rebuildable" >$HOME/me/tool/__pycache__/x.pyc
print "Signature: 8a477f597d28d172789f06886806bc55" >$HOME/me/tagged/CACHEDIR.TAG
print "cached" >$HOME/me/tagged/data
print "made-up report" >$HOME/Documents/Claude/report.html
print "made-up identity" >$HOME/.config/claude-pool/age-identity
print "made-up host" >$HOME/.config/gh/hosts.yml
print "made-up token" >$HOME/.config/tool/api-token
print "made-up key" >$HOME/.config/tool/signing.key
print "made-up env" >$HOME/.config/tool/.env
secrets=(tool/API_TOKEN tool/GitHubToken tool/Secrets.json tool/DEPLOY.KEY tool/.env.local tool/cert.pem
  tool/AuthKey_X.p8 tool/age-identity configstore/firebase-tools.json gcloud/credentials.db
  gcloud/application_default_credentials.json gcloud/legacy_credentials/adc.json)
for file in $secrets; print "made-up secret" >$HOME/.config/$file
print "theme = dark" >$HOME/.config/tool/settings.toml
print "made-up record" >$HOME/medical/record.txt
for repo in solo shared empty; git init -q $HOME/coding/$repo
for repo in solo shared; do
  print "made-up code" >$HOME/coding/$repo/main.txt
  git -C $HOME/coding/$repo add main.txt
  git -C $HOME/coding/$repo -c user.name=Test -c user.email=test@example.com commit -qm "made-up"
done
git -C $HOME/coding/shared remote add origin https://example.com/shared.git
# The README's example.
sources='[{"path": "~/me"}, {"path": "~/Documents/Claude"},
  {"path": "~/.config", "exclude": ["claude-pool", "op", "gh/hosts.yml", "configstore", "age-identity",
    "*token*", "*secret*", "*key*", "*credential*", ".env", ".env.*", "*.pem", "*.p8", "gcloud/logs",
    "gcloud/virtenv"]}]'
config $sources

# Without restic, one line says so, in job health too. Nothing on this PATH holds restic.
out=$(PATH=/usr/bin:/bin zsh -f $mac_backup run 2>&1); st=$?
like "without restic: one line" "<->:<->:<-> restic is not installed \(home.nix installs it: run rebuild.sh\)" "$out"
health mac-backup
like "without restic: job health fails" "failed restic is not installed*" "$ok $REPLY"

mb; like "no command: usage, status 64" "64 usage: mac-backup init \| run \| catch-up \| drill*" "$st $out"

mb run
health mac-backup
same "before init: run fails and says to init" \
  "failed disk: no password in the login Keychain (mac-backup-restic, account disk): run mac-backup init" "$ok $REPLY"

mb init
like "init: a new password and repository" "0 *disk: new password in the login Keychain*disk: new repository at*" \
  "$st $out"
password=$(<$STUB_KEYCHAIN/disk.mac-backup-restic)
like "init: the password is 48 random letters and digits" "[A-Za-z0-9](#c48)" $password
yes "init: the password is in no command line" [ -n "$password" -a -z "$(grep -F -- $password $STUB_KEYCHAIN/argv)" ]
yes "init: the password is not in mac-backup's output" [ "${out/$password}" = "$out" ]
mb init
like "init again: keeps both" "0 *password already in the login Keychain*repository at * already set up*" "$st $out"
yes "init again: the password is unchanged" [ "$(<$STUB_KEYCHAIN/disk.mac-backup-restic)" = "$password" ]
config $sources '~/elsewhere/restic'
mb run
health mac-backup
same "a password but no repository: run says to init" \
  "failed disk: no repository at $HOME/elsewhere/restic (run mac-backup init)" "$ok $REPLY"
config $sources

mb run
health mac-backup
like "run: passes with a summary" \
  "0 ok disk: snapshot [0-9a-f](#c8), * in <-> files, * new \(* stored\), <->s; 1 repo with no remote bundled" "$st $ok $REPLY"
for file in me/bulk/file-1.txt me/notes/plan.md me/notes/keynote.md me/notes/.git/HEAD \
  "me/notes/odd [name]*.txt" me/read-only/file-1.txt Documents/Claude/report.html .config/tool/settings.toml \
  .local/state/mac-backup/bundles/coding/solo.bundle; do
  yes "run: backs up ~/$file" in_snapshot $file
done
for file in me/app/node_modules me/tool/__pycache__ me/tagged/data .config/claude-pool \
  .config/claude-pool/age-identity .config/gh/hosts.yml .config/tool/api-token .config/tool/signing.key \
  .config/tool/.env ${secrets/#/.config/} .local/state/mac-backup/bundles/coding/shared.bundle \
  .local/state/mac-backup/bundles/coding/empty.bundle; do
  no "run: leaves out ~/$file" in_snapshot $file
done
yes "run: removes the bundles afterward" [ ! -e $HOME/.local/state/mac-backup/bundles ]
zsh -f $mac_backup restic disk dump latest $HOME/.local/state/mac-backup/bundles/coding/solo.bundle >$root/solo.bundle
yes "run: the bundle restores the repo" git clone -q $root/solo.bundle $root/solo-restored
yes "run: with its commit" [ "$(<$root/solo-restored/main.txt)" = "made-up code" ]

# Thinning keeps a day's newest snapshot, and restic also keeps the oldest while the monthly
# slots are not yet full.
snapshots() { zsh -f $mac_backup restic disk snapshots --json | jq -r 'map(.short_id) | join(" ")'; }
first=$(snapshots)
mb run
mb run
like "run twice more: thinning leaves the first snapshot and the newest" "$first [0-9a-f](#c8)" "$(snapshots)"

mb drill
health mac-backup-drill
like "drill: every sampled file restores identical" \
  "0 ok disk: check ok \(data part <1-12>/12\), 49/49 sampled files restore identical" "$st $ok $REPLY"
# One file changed the usual way (left out of the sample), one changed behind restic's back,
# with its size and time kept (caught).
print "made-up change" >>$HOME/me/bulk/file-1.txt
touch -r $HOME/me/bulk/file-2.txt $root/time
print -r -- "${$(<$HOME/me/bulk/file-2.txt)//[0-9]/x}" >$HOME/me/bulk/file-2.txt
touch -r $root/time $HOME/me/bulk/file-2.txt
mb drill
health mac-backup-drill
same "drill: catches a file that restores different" \
  "1 failed disk: of 48 sampled files, 1 restored different from the source and 0 did not restore" "$st $ok $REPLY"
yes "drill: leaves no restored files behind" [ -z "$(ls -A $MAC_BACKUP_TMP)" ]

# A second run while one is under way fails at once and leaves the first one's bundles alone.
zmodload zsh/system
mkdir -p $HOME/.local/state/mac-backup/bundles
zsystem flock -f lock $HOME/.local/state/mac-backup/run.lock # made by the runs above
mb run
health mac-backup
same "run: one at a time" "1 failed another mac-backup run is under way" "$st $ok $REPLY"
yes "and the first one's bundles stay" [ -d $HOME/.local/state/mac-backup/bundles ]
zsystem flock -u $lock
rmdir $HOME/.local/state/mac-backup/bundles

mb restic nowhere snapshots
same "restic: an unknown target" "64 mac-backup: no target named nowhere (the targets: disk)" "$st $out"

# A config of the wrong shape fails before anything runs, with no source half read: an exclude
# that is not a list, or holds a number, would otherwise end the list of sources early.
kept=$(snapshots)
format="(mac-backup's header shows the format)"
shape='backup.sources: a list, each with a path and, if any, a list of names to exclude'
for what list in \
  "an exclude that is not a list" '[{"path": "~/.config", "exclude": "claude-pool"}, {"path": "~/me"}]' \
  "an exclude that is not text" '[{"path": "~/.config", "exclude": ["x", 5, "claude-pool"]}, {"path": "~/me"}]' \
  "a source with no path" '[{"exclude": ["x"]}, {"path": "~/me"}]' \
  "a path with a newline" '[{"path": "~/me\nx"}]' \
  "sources that are not a list" '{"path": "~/me"}'; do
  config $list
  for command label in run mac-backup drill mac-backup-drill; do
    mb $command
    health $label
    same "$command: $what fails" "1 failed $shape $format" "$st $ok $REPLY"
  done
done
shape='backup.targets: a list, each with a name (letters, digits, . _ -) and either a repository or an ssh host'
for what json problem in \
  "a bundle that is not text" '{"backup": {"targets": [{"name": "disk", "repository": "~/disk/restic"}], "bundles": [1]}}' \
    'backup.bundles: a list of folders' \
  "a target name with a space" '{"backup": {"targets": [{"name": "a b", "repository": "~/disk/restic"}]}}' $shape \
  "no targets" '{"backup": {"targets": []}}' $shape \
  "a backup that is not an object" '{"backup": []}' 'backup in local/config.json is not an object' \
  "no backup" '{}' 'no backup in local/config.json'; do
  print -r -- $json >$DOTFILES_LOCAL_CONFIG
  mb run
  health mac-backup
  same "run: $what fails" "1 failed $problem $format" "$st $ok $REPLY"
done
print -r -- '{"backup": ' >$DOTFILES_LOCAL_CONFIG
mb run
health mac-backup
like "run: a config that is not JSON fails with jq's reason" \
  "1 failed could not read local/config.json: jq: *${(b)format}" "$st $ok $REPLY"
config $sources
same "and none of them made a snapshot" "$kept" "$(snapshots)"

# A run that missed a source keeps every snapshot it would have thinned.
config '[{"path": "~/me"}, {"path": "~/gone"}]'
mb run
health mac-backup
same "a missing source fails the run" "1 failed ~/gone is missing" "$st $ok $REPLY"
yes "and the other sources are still backed up" in_snapshot me/notes/plan.md
like "and no snapshot is thinned" "$kept [0-9a-f](#c8)" "$(snapshots)"

# ~/medical is refused as a source however it is written: in another case, inside it, the
# folder that holds it, or the same folder through the Data volume's firmlink. What is left is
# backed up, with nothing of ~/medical under any name.
# (The snapshot's paths, not mac-backup's own lines, which name the refused sources.)
medical_in_snapshot() { zsh -f $mac_backup restic disk ls latest 2>/dev/null | grep -iq '^/.*/medical\(/\|$\)'; }
alias=/System/Volumes/Data${HOME:A}
config "[{\"path\": \"~/medical\"}, {\"path\": \"~/me/../medical\"}, {\"path\": \"~/MEDICAL/x\"},
  {\"path\": \"$alias\"}, {\"path\": \"$alias/medical\"}, {\"path\": \"~\"}, {\"path\": \"~/me\"}]"
mb run
health mac-backup
same "~/medical is refused, in any case and through the firmlink" \
  "1 failed backup.sources: refusing ~/medical (and 5 more)" "$st $ok $REPLY"
like "the home through the firmlink is refused" "*backup.sources: refusing $alias"$'\n'"*" "$out"
like "and so is the home" "*backup.sources: refusing \~"$'\n'"*" "$out"
like "the other sources are backed up" "*disk: snapshot * files*" "$out"
no "and nothing of ~/medical is" medical_in_snapshot
# / holds ~/medical, under either name. (No target is mounted: nothing is backed up whatever happens.)
absent=/Volumes/mac-backup-test-absent-$$
config '[{"path": "/"}, {"path": "/System/Volumes/Data"}, {"path": "/System/Volumes/Data/"}]' $absent/restic '[]'
mb run
health mac-backup
same "/ as a source is refused, under either name" "1 failed backup.sources: refusing / (and 3 more)" "$st $ok $REPLY"
# The same for bundle roots, with a repo in ~/medical that must never be bundled.
git init -q $HOME/medical/repo
print "made-up record" >$HOME/medical/repo/main.txt
git -C $HOME/medical/repo add main.txt
git -C $HOME/medical/repo -c user.name=Test -c user.email=test@example.com commit -qm "made-up"
config '[{"path": "~/me"}]' '' "[\"~\", \"~/me/..\", \"$alias\", \"~/Medical\", \"$alias/MEDICAL/repo\", \"~/coding\"]"
mb run
health mac-backup
same "~/medical and the folders that hold it are refused as bundle roots" \
  "1 failed backup.bundles: refusing ~ (and 4 more)" "$st $ok $REPLY"
like "the home through the firmlink is refused" "*backup.bundles: refusing $alias"$'\n'"*" "$out"
yes "~/coding's repo is bundled" in_snapshot .local/state/mac-backup/bundles/coding/solo.bundle
no "but nothing of ~/medical" medical_in_snapshot
config '[{"path": "~/me"}]' $absent/restic '["/", "/System/Volumes/Data"]'
mb run
health mac-backup
same "/ as a bundle root is refused, under either name" "1 failed backup.bundles: refusing / (and 2 more)" "$st $ok $REPLY"
# macOS's own prefixes name the same folders (/.nofollow, /.resolve/1), and a link leads to
# ~/medical: refused by identity, whatever the text says.
H=${HOME:A}
ln -s $HOME/medical $HOME/to-medical
config "[{\"path\": \"/.nofollow$H/medical\"}, {\"path\": \"/.nofollow$H\"}, {\"path\": \"/.resolve/1$H/medical\"},
  {\"path\": \"/.resolve/1$H\"}, {\"path\": \"~/to-medical/\"}, {\"path\": \"~/me\"}]"
mb run
health mac-backup
same "~/medical and the home under /.nofollow and /.resolve, and a link, are refused as sources" \
  "1 failed backup.sources: refusing /.nofollow$H/medical (and 4 more)" "$st $ok $REPLY"
like "the other sources are backed up" "*disk: snapshot * files*" "$out"
no "and nothing of ~/medical is" medical_in_snapshot
config '[{"path": "~/me"}]' '' "[\"/.nofollow$H\", \"/.resolve/1$H\", \"/.nofollow$H/medical/repo\", \"~/to-medical\", \"~/coding\"]"
mb run
health mac-backup
same "and as bundle roots" "1 failed backup.bundles: refusing /.nofollow$H (and 3 more)" "$st $ok $REPLY"
yes "~/coding's repo is bundled" in_snapshot .local/state/mac-backup/bundles/coding/solo.bundle
no "but nothing of ~/medical" medical_in_snapshot
# Only folders in the home or on a disk in /Volumes.
mkdir -p $root/elsewhere
config "[{\"path\": \"$root/elsewhere\"}]" $absent/restic "[\"$root/elsewhere\"]"
mb run
health mac-backup
same "a folder outside the home and /Volumes is refused" \
  "1 failed backup.sources: refusing $root/elsewhere (and 2 more)" "$st $ok $REPLY"
like "as a source and as a bundle root" "*backup.bundles: refusing $root/elsewhere"$'\n'"*not mounted*" "$out"
# The restic passthrough runs no backup of its own, and its output is restic's alone.
config '[{"path": "~/medical"}, {"path": "~/me"}]'
mb restic disk backup $HOME/medical
same "restic's backup is not passed through" \
  "64 mac-backup: restic's backup skips mac-backup's guards (~/medical among them): use mac-backup run" "$st $out"
yes "a passthrough's output is restic's alone" eval 'zsh -f $mac_backup restic disk snapshots --json 2>/dev/null | jq -e "length > 0" >/dev/null'
mb restic disk snapshots --tag backup
same "backup as a word after restic's command is fine" "0" "$st"
mb restic disk --no-lock backup $HOME/medical
same "and an option before backup does not hide it" "64" "$st"

# Disks in /Volumes: macOS's own, Time Machine's snapshots and its destinations hold copies of
# ~/medical, so they are refused; on any other disk a copy of the home keeps ~/medical out.
for name in .timemachine com.apple.TimeMachine.localsnapshots Recovery Listed "Time Machine" Bundled Sparse; do
  mkdir -p "$MAC_BACKUP_VOLUMES/$name"
done
mkdir -p "$MAC_BACKUP_VOLUMES/Time Machine/2026-12-07-010203.previous" "$MAC_BACKUP_VOLUMES/Bundled/Backups.backupdb" \
  "$MAC_BACKUP_VOLUMES/Sparse/mac.sparsebundle"
vols=(.timemachine com.apple.TimeMachine.localsnapshots/x Recovery Listed/y "Time Machine" Bundled Sparse/z)
config "[$(for name in $vols; print -rn -- "{\"path\": \"$MAC_BACKUP_VOLUMES/$name\"}, ")
  {\"path\": \"~/me\"}]" '' "[\"$MAC_BACKUP_VOLUMES/Time Machine\", \"$MAC_BACKUP_VOLUMES/Listed\"]"
mb run
health mac-backup
same "macOS's disks and Time Machine's are refused" \
  "1 failed backup.sources: refusing $MAC_BACKUP_VOLUMES/.timemachine (and 8 more)" "$st $ok $REPLY"
for name in $vols; like "  $name" "*backup.sources: refusing $MAC_BACKUP_VOLUMES/$name"$'\n'"*" "$out"
like "  and as bundle roots" "*bundles: refusing $MAC_BACKUP_VOLUMES/Time Machine"$'\n'"*bundles: refusing $MAC_BACKUP_VOLUMES/Listed"$'\n'"*" "$out"
# The real names, whether or not this Mac has them.
config '[{"path": "/Volumes/.timemachine"}, {"path": "/Volumes/com.apple.TimeMachine.localsnapshots"}]' $absent/restic '[]'
MAC_BACKUP_VOLUMES=/Volumes mb run
health mac-backup
same "the real /Volumes/.timemachine and Time Machine's local snapshots are refused" \
  "1 failed backup.sources: refusing /Volumes/.timemachine (and 2 more)" "$st $ok $REPLY"
# A copy of the whole disk on another disk: its ~/medical, written from that disk's root, stays
# out of the backup and the bundles, and a folder that only starts the same way stays in.
clone=$MAC_BACKUP_VOLUMES/Clone/${H#/}
mkdir -p $clone/medical $clone/medicalx
print "made-up record" >$clone/medical/record.txt
print "made-up keep" >$clone/medicalx/keep.txt
git init -q $clone/medical/repo
print "made-up record" >$clone/medical/repo/main.txt
git -C $clone/medical/repo add main.txt
git -C $clone/medical/repo -c user.name=Test -c user.email=test@example.com commit -qm "made-up"
config "[{\"path\": \"$MAC_BACKUP_VOLUMES/Clone\"}]" '' "[\"$MAC_BACKUP_VOLUMES/Clone\"]"
mb run
health mac-backup
like "a copy of the disk on another disk: passes" "0 ok disk: snapshot *" "$st $ok $REPLY"
no "without its ~/medical" medical_in_snapshot
yes "with what only starts the same way" eval 'zsh -f $mac_backup restic disk ls latest 2>/dev/null | grep -qx -- "$clone/medicalx/keep.txt"'

# A source's path is matched literally in its excludes: [dir] is not a pattern.
mkdir -p "$HOME/odd [dir]"
print "made-up keep" >"$HOME/odd [dir]/keep.txt"
print "made-up secret" >"$HOME/odd [dir]/secret.txt"
config '[{"path": "~/odd [dir]", "exclude": ["secret.txt"]}]' '' '[]'
mb run
health mac-backup
like "a source with brackets in its name: passes" "0 ok disk: snapshot *" "$st $ok $REPLY"
yes "and is backed up" in_snapshot "odd [dir]/keep.txt"
no "without what it excludes" in_snapshot "odd [dir]/secret.txt"

config $sources $absent/restic
for command label in run mac-backup drill mac-backup-drill; do
  mb $command
  health $label
  same "$command: a target not mounted" "1 failed disk: $absent is not mounted" "$st $ok $REPLY"
done

mkdir -p $root/locked && chmod 555 $root/locked
config $sources $root/locked/restic
mb run
health mac-backup
same "run: a target not writable" "1 failed disk: $root/locked is not writable" "$st $ok $REPLY"

# What launchd jobs meet on an external disk without the removable volume permission:
# Operation not permitted. A folder no one may change gives the same error.
if [[ -x /usr/bin/chflags ]]; then
  mkdir -p $root/denied && /usr/bin/chflags uchg $root/denied
  config $sources $root/denied/restic
  mb run
  health mac-backup
  same "run: a target macOS denies" \
    "1 failed disk: macOS denies this job access to $root/denied (Operation not permitted): it needs the Files and Folders permission" \
    "$st $ok $REPLY"
fi

# An ssh target: another Mac that serves an append-only repository to this Mac's key alone.
zmodload zsh/datetime
# The stand-in ssh plays that Mac's sshd: it lets in only _macbackup@serving-mac with a key in
# its authorized_keys, and runs the command that key's line forces (as configuration.nix writes
# it), whatever was asked. $STUB_SERVE/asleep makes ssh fail as it would for a Mac that is
# asleep, or with the line that file holds.
export MAC_BACKUP_SSH="$root/ssh bin/ssh" STUB_SERVE=$root/serving
mkdir -p ${MAC_BACKUP_SSH:h} $STUB_SERVE
: >$STUB_SERVE/authorized_keys
print -r -- '#!/bin/zsh
print -r -- "$*" >>$STUB_SERVE/argv
dest=${@[(r)*@*]}
# $STUB_SERVE/drop: the Mac falls asleep as soon as restic connects, after mac-backup checked it.
# $STUB_SERVE/cut: on the second restic connection, the backup (the first is the unlock that
# mac-backup runs before it), it falls asleep once restic has sent that many bytes.
[[ ! -e $STUB_SERVE/drop || $* != *" serve restic "* ]] || touch $STUB_SERVE/asleep
if [[ -e $STUB_SERVE/asleep ]]; then
  print -u2 -r -- "${$(<$STUB_SERVE/asleep):-ssh: connect to host ${dest#*@} port 22: Operation timed out}"
  exit 255
fi
pub=(${=$(<${@[${@[(i)-i]}+1]}.pub)})
line=${(M)${(f)"$(<$STUB_SERVE/authorized_keys)"}:#*" $pub[1] $pub[2]"*}
if [[ $dest != _macbackup@serving-mac || -z $line ]]; then
  print -u2 "$dest: Permission denied (publickey)."
  exit 255
fi
if [[ -e $STUB_SERVE/cut && $* == *" serve restic "* ]] && ! mkdir $STUB_SERVE/cut.unlock 2>/dev/null; then
  touch $STUB_SERVE/asleep
  # As it comes (head would hold it back in its buffer), bytes and not characters.
  zmodload zsh/system; unsetopt multibyte
  integer left=$(<$STUB_SERVE/cut)
  while (( left > 0 )) && sysread -s $(( left < 65536 ? left : 65536 )) chunk; do
    syswrite -- $chunk; left=left-$#chunk
  done | /bin/sh -c ${${line#*command=\"}%%\"*}
  print -u2 "Timeout, server not responding."
  exit 255
fi
exec /bin/sh -c ${${line#*command=\"}%%\"*}' >$MAC_BACKUP_SSH
chmod +x $MAC_BACKUP_SSH
this_host=$MAC_BACKUP_HOST
offsite() { # [serve JSON], [more of the target's keys]
  print -r -- "{\"backup\": {\"host\": \"$this_host\", \"targets\": [{\"name\": \"offsite\", \"ssh\": \"serving-mac\"${1:+, \"serve\": $1}${2:-, \"staleAfterDays\": 3}}],
    \"sources\": [{\"path\": \"~/me\"}], \"bundles\": []}}" >$DOTFILES_LOCAL_CONFIG
}
snapshots_offsite() { zsh -f $mac_backup restic offsite snapshots --json | jq -r 'map(.short_id) | join(" ")'; }
key=$HOME/.local/state/mac-backup/keys/offsite
last=$HOME/.local/state/mac-backup/last-backup/offsite

offsite
mb init
like "init: an ssh target gets a key, and the config the serving Mac needs" \
  "0 *offsite: new SSH key, \~/.local/state/mac-backup/keys/offsite \(its private half stays on this Mac\)*add this, then run ./rebuild.sh on that Mac and mac-backup init here again:
  \"serve\": { \"host\": \"\<that Mac's LocalHostName\>\", \"key\": \"ssh-ed25519 * mac-backup-offsite@$this_host\" }*" "$st $out"
pub=$(ssh-keygen -y -f $key)
like "init: the key is only this account's" "-rw-------*" "$(ls -l $key)"
yes "init: prints the public key" [ "${out/$pub}" != "$out" ]
leaks() { local line; for line in PRIVATE ${(f)"$(grep -v -- ----- $key)"}; [[ $out == *$line* ]] && return; return 1; }
no "init: and nothing of the private one" leaks
yes "init: reaches for the serving Mac only once the config has the key" [ ! -e $STUB_SERVE/argv ]
offsite "{\"host\": \"Serving-Mac\", \"key\": \"$pub\"}"
mb init
like "init: a serving Mac that refuses the key fails, saying what to do" \
  "1 *offsite: serving-mac refuses this Mac's key \(serve.key in local/config.json, then ./rebuild.sh there\)*" "$st $out"
rclone=${commands[rclone]}
print -r -- "restrict,command=\"$rclone serve restic --stdio --append-only --config /dev/null $STUB_SERVE/offsite\" $pub" \
  >$STUB_SERVE/authorized_keys
mb init
like "init: then the repository, made through the append-only channel" \
  "0 *offsite: new password in the login Keychain*offsite: new repository at _macbackup@serving-mac*" "$st $out"
yes "  on the serving Mac" [ -f $STUB_SERVE/offsite/config ]
like "  with this Mac's own key, and no other way in" \
  "-i $key -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes * -T _macbackup@serving-mac*" "$(tail -1 $STUB_SERVE/argv)"
yes "init: the password is in no command line" [ -z "$(grep -F -- "$(<$STUB_KEYCHAIN/offsite.mac-backup-restic)" $STUB_KEYCHAIN/argv $STUB_SERVE/argv)" ]

mb run
health mac-backup
like "run: an ssh target passes" "0 ok offsite: snapshot [0-9a-f](#c8), * in <-> files, * new \(* stored\), <->s" "$st $ok $REPLY"
like "run: and thins nothing there" "*offsite: snapshot [0-9a-f](#c8), append-only, so nothing is thinned*" "$out"
yes "run: records when" [ $(( EPOCHSECONDS - $(<$last) )) -lt 600 ]
mb run
mb run
kept=$(snapshots_offsite)
like "run twice more: every snapshot stays" "[0-9a-f](#c8) [0-9a-f](#c8) [0-9a-f](#c8)" $kept
mb restic offsite forget ${kept%% *}
like "a deletion through the channel is refused" "*unexpected HTTP response \(403\): 403 Forbidden*" "$out"
same "and every snapshot stays" "$kept" "$(snapshots_offsite)"
mb restic offsite forget --keep-last 1 --prune
same "and so does thinning, which deletes" "$kept" "$(snapshots_offsite)"
same "and so does every file of it" "3" "$(ls $STUB_SERVE/offsite/snapshots | wc -l | tr -d ' ')"

mb drill
health mac-backup-drill
like "drill: an ssh target checks and restores" \
  "0 ok offsite: check ok \(data part <1-12>/12\), <->/<-> sampled files restore identical" "$st $ok $REPLY"

# staleAfterDays: a Mac asleep or away is noted while its last backup is that recent, and
# fails once it is older, or when there is none. A last backup's age reads in seconds, or in
# minutes and seconds once the suite has run a minute past it on a busy Mac.
touch $STUB_SERVE/asleep
mb run
health mac-backup
like "asleep, last backup minutes ago: noted, and the run passes" \
  "0 ok offsite: serving-mac is not reachable \(Operation timed out\), last backup (<->m |)<->s ago" "$st $ok $REPLY"
print -r -- "ssh: connect to host serving-mac port 22: No route to host" >$STUB_SERVE/asleep
mb run
health mac-backup
like "away, last backup minutes ago: noted" \
  "0 ok offsite: serving-mac is not reachable \(No route to host\), last backup (<->m |)<->s ago" "$st $ok $REPLY"
# A Mac that answers and turns this one away is in trouble, however recent the last backup.
print -r -- "Connection closed by 100.64.0.2 port 22" >$STUB_SERVE/asleep
mb run
health mac-backup
same "a Mac that closes the connection fails at once" \
  "1 failed offsite: serving-mac turns this Mac away (Connection closed by 100.64.0.2 port 22): Remote Login must be on there and let _macbackup in" \
  "$st $ok $REPLY"
print -r -- "ssh: connect to host serving-mac port 22: Connection refused" >$STUB_SERVE/asleep
mb drill
health mac-backup-drill
same "and so does one with Remote Login off, in the drill too" \
  "1 failed offsite: serving-mac turns this Mac away (ssh: connect to host serving-mac port 22: Connection refused): Remote Login must be on there and let _macbackup in" \
  "$st $ok $REPLY"
: >$STUB_SERVE/asleep
print $(( EPOCHSECONDS - 2 * 86400 - 60 )) >$last
mb run
health mac-backup
same "asleep, last backup 2 days ago: noted" \
  "0 ok offsite: serving-mac is not reachable (Operation timed out), last backup 2d 00h ago" "$st $ok $REPLY"
mb drill
health mac-backup-drill
same "and the drill notes it too" \
  "0 ok offsite: serving-mac is not reachable (Operation timed out), last backup 2d 00h ago" "$st $ok $REPLY"
mb catch-up
health mac-backup-catch-up
same "catch-up: asleep within the window, noted and passes" \
  "0 ok offsite: serving-mac is not reachable (Operation timed out), last backup 2d 00h ago" "$st $ok $REPLY"
print $(( EPOCHSECONDS - 4 * 86400 - 60 )) >$last
mb catch-up
health mac-backup-catch-up
same "catch-up: asleep, last backup 4 days ago: fails, in one line" \
  "1 failed offsite: serving-mac is not reachable (Operation timed out), and its last backup was 4d 00h ago (staleAfterDays 3)" \
  "$st $ok $REPLY"
mb run
health mac-backup
same "while the nightly run only notes it, so one job fails for it" \
  "0 ok offsite: serving-mac is not reachable (Operation timed out), and its last backup was 4d 00h ago (staleAfterDays 3)" \
  "$st $ok $REPLY"
mb drill
health mac-backup-drill
same "and the drill fails too, since it can't catch up" \
  "1 failed offsite: serving-mac is not reachable (Operation timed out), and its last backup was 4d 00h ago (staleAfterDays 3)" \
  "$st $ok $REPLY"
mv $last $root/last-backup
mb catch-up
health mac-backup-catch-up
same "catch-up: asleep, and no backup there yet: fails" \
  "1 failed offsite: serving-mac is not reachable (Operation timed out), and it has no backup from this Mac yet" "$st $ok $REPLY"
print $(( EPOCHSECONDS + 86400 )) >$last
mb catch-up
health mac-backup-catch-up
same "catch-up: a last backup ahead of the clock counts as none" \
  "1 failed offsite: serving-mac is not reachable (Operation timed out), and it has no backup from this Mac yet" "$st $ok $REPLY"
rm $last
mv $root/last-backup $last
# The Mac wakes: the next catch-up backs up and clears the failure; the one after has nothing to do.
rm $STUB_SERVE/asleep
mb catch-up
health mac-backup-catch-up
like "catch-up: awake again, backs up and passes" "0 ok offsite: snapshot [0-9a-f](#c8), * in <-> files, *" "$st $ok $REPLY"
yes "  and the failure is gone" eval '[[ $(jq -r .failing_since $JOB_HEALTH_DIR/mac-backup-catch-up.json) == null ]]'
yes "  and records when" [ $(( EPOCHSECONDS - $(<$last) )) -lt 600 ]
kept=$(snapshots_offsite)
mb catch-up
health mac-backup-catch-up
like "catch-up: a backup minutes old is not due" "0 ok nothing due: offsite: last backup (<->m |)<->s ago" "$st $ok $REPLY"
same "  and takes no snapshot" "$kept" "$(snapshots_offsite)"
print $(( EPOCHSECONDS - 19 * 3600 )) >$last
mb catch-up
health mac-backup-catch-up
same "  nor one 19 hours old" "0 ok nothing due: offsite: last backup 19h 00m ago" "$st $ok $REPLY"
print $(( EPOCHSECONDS - 21 * 3600 )) >$last
mb catch-up
health mac-backup-catch-up
like "catch-up: one 21 hours old is due" "0 ok offsite: snapshot [0-9a-f](#c8), *" "$st $ok $REPLY"
no "  and takes a snapshot" [ "$kept" = "$(snapshots_offsite)" ]
# Never two at once: a catch-up while another is under way, and a backup to a target another
# run is writing, are noted and pass, touching nothing.
print $(( EPOCHSECONDS - 21 * 3600 )) >$last
kept=$(snapshots_offsite)
zsystem flock -f lock $HOME/.local/state/mac-backup/catch-up.lock
mb catch-up
health mac-backup-catch-up
same "catch-up: while another is under way, passes quietly" "0 ok another catch-up is under way" "$st $ok $REPLY"
zsystem flock -u $lock
zsystem flock -f lock $HOME/.local/state/mac-backup/locks/offsite
mb catch-up
health mac-backup-catch-up
same "catch-up: a target another run is writing is left to it" \
  "0 ok offsite: another mac-backup run is backing up to it" "$st $ok $REPLY"
mb run
health mac-backup
same "  and the nightly run does the same" "0 ok offsite: another mac-backup run is backing up to it" "$st $ok $REPLY"
same "  with no snapshot from either" "$kept" "$(snapshots_offsite)"
zsystem flock -u $lock
# A catch-up targets only what has staleAfterDays: a config with none has nothing due.
offsite "{\"host\": \"Serving-Mac\", \"key\": \"$pub\"}" ' '
mb catch-up
health mac-backup-catch-up
same "catch-up: a target without staleAfterDays is never due" "0 ok nothing due" "$st $ok $REPLY"
touch $STUB_SERVE/asleep
print $EPOCHSECONDS >$last
mb run
health mac-backup
same "asleep, without staleAfterDays: fails at once" \
  "1 failed offsite: serving-mac is not reachable (Operation timed out)" "$st $ok $REPLY"
rm $STUB_SERVE/asleep
offsite "{\"host\": \"Serving-Mac\", \"key\": \"$pub\"}"
touch $STUB_SERVE/drop
mb run
health mac-backup
like "asleep halfway through, within staleAfterDays: noted" \
  "0 ok offsite: serving-mac is not reachable \(Operation timed out\), last backup (<->m |)<->s ago" "$st $ok $REPLY"
rm $STUB_SERVE/drop $STUB_SERVE/asleep
# Asleep partway through a backup bigger than one waking session: the run counts the Mac as
# away, what it sent stays there, and a later catch-up, awake, finishes.
head -c 40000000 /dev/urandom >$HOME/me/big.bin
packs() { find $STUB_SERVE/offsite/data -type f | wc -l | tr -d ' '; }
before=$(packs)
print $(( EPOCHSECONDS - 21 * 3600 )) >$last
print 24000000 >$STUB_SERVE/cut
mb catch-up
health mac-backup-catch-up
like "asleep partway through a backup: noted as not reachable" \
  "0 ok offsite: serving-mac is not reachable \(Operation timed out\), last backup 21h 0<->m ago" "$st $ok $REPLY"
yes "  and what it sent stays there" [ $(packs) -gt $before ]
rm -r $STUB_SERVE/cut $STUB_SERVE/cut.unlock $STUB_SERVE/asleep
mb catch-up
health mac-backup-catch-up
like "  and the next catch-up finishes" "0 ok offsite: snapshot [0-9a-f](#c8), *" "$st $ok $REPLY"
yes "  with all of it" eval 'zsh -f $mac_backup restic offsite ls latest 2>/dev/null | grep -qx -- $HOME/me/big.bin'
rm $HOME/me/big.bin
# A Mac that is there and still fails is in trouble, not asleep: within staleAfterDays too.
mv $STUB_KEYCHAIN/offsite.mac-backup-restic $root/password
print -r -- made-up-wrong-password >$STUB_KEYCHAIN/offsite.mac-backup-restic
mb run
health mac-backup
same "a wrong password fails at once, however recent the last backup" \
  "1 failed offsite: the Keychain password (mac-backup-restic) does not open the repository" "$st $ok $REPLY"
mv $root/password $STUB_KEYCHAIN/offsite.mac-backup-restic
: >$STUB_SERVE/authorized_keys
mb run
health mac-backup
same "a key the serving Mac refuses fails at once, however recent the last backup" \
  "1 failed offsite: serving-mac refuses this Mac's key (serve.key in local/config.json, then ./rebuild.sh there)" "$st $ok $REPLY"
# A disk may miss nights too: not mounted is not there.
mkdir -p $HOME/.local/state/mac-backup/last-backup
print $EPOCHSECONDS >$HOME/.local/state/mac-backup/last-backup/disk
print -r -- "{\"backup\": {\"targets\": [{\"name\": \"disk\", \"repository\": \"$absent/restic\", \"staleAfterDays\": 2}],
  \"sources\": [{\"path\": \"~/me\"}], \"bundles\": []}}" >$DOTFILES_LOCAL_CONFIG
mb run
health mac-backup
like "a disk not mounted, within staleAfterDays: noted" "0 ok disk: $absent is not mounted, last backup (<->m |)<->s ago" "$st $ok $REPLY"

# The config is for one Mac, and every key of it is known and of the right type.
print -r -- '{"backup": {"host": "Other-Mac", "targets": [{"name": "disk", "repository": "~/disk/restic"}]}}' >$DOTFILES_LOCAL_CONFIG
mb run
health mac-backup
same "run: on a Mac other than backup.host fails" \
  "1 failed backup.host is Other-Mac, and this Mac is $this_host: mac-backup backs up Other-Mac only" "$st $ok $REPLY"
t='"name": "x", "ssh": "serving-mac"'
for what target problem in \
  "a target key it doesn't know" "{$t, \"appendonly\": true}" 'backup.targets: unknown key appendonly' \
  "a serve key it doesn't know" "{$t, \"serve\": {\"host\": \"m\", \"keys\": \"\"}}" 'backup.targets: serve: unknown key keys' \
  "both a repository and ssh" "{$t, \"repository\": \"~/r\"}" $shape \
  "a repository with ssh false" '{"name": "x", "repository": "~/r", "ssh": false}' $shape \
  "a repository with ssh a number" '{"name": "x", "repository": "~/r", "ssh": 5}' $shape \
  "a repository with an ssh host that is an option" '{"name": "x", "repository": "~/r", "ssh": "-oProxyCommand=x"}' $shape \
  "a repository that is a number, with ssh" '{"name": "x", "repository": 5, "ssh": "serving-mac"}' $shape \
  "a repository that is a number" '{"name": "x", "repository": 5}' $shape \
  "ssh false alone" '{"name": "x", "ssh": false}' $shape \
  "neither a repository nor ssh" '{"name": "x"}' $shape \
  "an ssh host that is an option" '{"name": "x", "ssh": "-oProxyCommand=x"}' $shape \
  "appendOnly not true or false" "{$t, \"appendOnly\": \"yes\"}" \
    'backup.targets: appendOnly is true or false, and an ssh target is always append-only' \
  "an ssh target not append-only" "{$t, \"appendOnly\": false}" \
    'backup.targets: appendOnly is true or false, and an ssh target is always append-only' \
  "staleAfterDays 0" "{$t, \"staleAfterDays\": 0}" 'backup.targets: staleAfterDays is a whole number of days, 1 or more' \
  "staleAfterDays 1.5" "{$t, \"staleAfterDays\": 1.5}" 'backup.targets: staleAfterDays is a whole number of days, 1 or more' \
  "staleAfterDays as text" "{$t, \"staleAfterDays\": \"3\"}" 'backup.targets: staleAfterDays is a whole number of days, 1 or more' \
  "serve on a repository" '{"name": "x", "repository": "~/r", "serve": {"host": "m"}}' \
    'backup.targets: serve, on an ssh target only, holds the serving Mac (host) and the key init made (key)' \
  "a serve key of another kind" "{$t, \"serve\": {\"host\": \"m\", \"key\": \"ssh-rsa AAAA\"}}" \
    'backup.targets: serve, on an ssh target only, holds the serving Mac (host) and the key init made (key)' \
  "a serve key that adds options" "{$t, \"serve\": {\"host\": \"m\", \"key\": \"ssh-ed25519 AAAA x\\\" y\"}}" \
    'backup.targets: serve, on an ssh target only, holds the serving Mac (host) and the key init made (key)' \
  "a serve host with a space" "{$t, \"serve\": {\"host\": \"a b\"}}" \
    'backup.targets: serve, on an ssh target only, holds the serving Mac (host) and the key init made (key)' \
  "two targets with one name" "{$t}, {$t}" 'backup.targets: two targets have the same name (in any case)' \
  "two targets whose names differ in case only" '{"name": "t9", "repository": "~/a"}, {"name": "T9", "repository": "~/b"}' \
    'backup.targets: two targets have the same name (in any case)'; do
  print -r -- "{\"backup\": {\"targets\": [$target]}}" >$DOTFILES_LOCAL_CONFIG
  mb run
  health mac-backup
  same "run: $what fails" "1 failed $problem $format" "$st $ok $REPLY"
done
for what json problem in \
  "a backup key it doesn't know" '{"backup": {"targets": [{"name": "x", "repository": "~/r"}], "target": []}}' \
    'backup: unknown key target' \
  "a source key it doesn't know" '{"backup": {"targets": [{"name": "x", "repository": "~/r"}], "sources": [{"paths": "~/me"}]}}' \
    'backup.sources: unknown key paths' \
  "a host that is not text" '{"backup": {"host": 5, "targets": [{"name": "x", "repository": "~/r"}]}}' \
    'backup.host: the LocalHostName of the Mac backed up'; do
  print -r -- $json >$DOTFILES_LOCAL_CONFIG
  mb run
  health mac-backup
  same "run: $what fails" "1 failed $problem $format" "$st $ok $REPLY"
done

(( fails == 0 ))
