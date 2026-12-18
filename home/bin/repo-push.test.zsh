#!/bin/zsh
# Checks repo-push against bare repos in a temp folder standing in for GitHub: the repos'
# origins say https://github.com/SwiftlyNoah/<name>.git (or the SSH form), and the test's own
# git config rewrites them to file:// URLs there (url.<base>.insteadOf). repo-push matches the
# URLs git really uses, so REPO_PUSH_TEST_GITHUB tells it those file:// URLs stand in for
# https://github.com/.
# Run: zsh -f home/bin/repo-push.test.zsh
# HOME, git's global config, local/config.json and job health all point into a temp folder,
# and git reads no system config, so nothing outside it is read or written.
emulate -L zsh
repo_push=${0:A:h}/repo-push
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
integer fails=0 run_status
export HOME=$tmp/home USER=${USER:-test} XDG_CONFIG_HOME=$tmp/xdg JOB_HEALTH_DIR=$tmp/health
export DOTFILES_LOCAL_CONFIG=$tmp/config.json GIT_CONFIG_NOSYSTEM=1 REPO_PUSH_TIMEOUT=30
unset GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE GIT_ASKPASS SSH_ASKPASS
gh=$tmp/github github=$tmp/github/SwiftlyNoah # GitHub, and the owner's repos on it
export REPO_PUSH_TEST_GITHUB="file://$gh/ locked::$gh/ slow::$gh/"
health=$JOB_HEALTH_DIR/repo-push.json
mkdir -p $HOME $github $tmp/bin
print -r -- "[user]
  name = Test
  email = test@example.com
[init]
  defaultBranch = main
[commit]
  gpgsign = false
[tag]
  gpgsign = false
[credential]
  helper = \"!f() { echo password=synthetic; }; f\"
[url \"file://$github/\"]
  insteadOf = https://github.com/SwiftlyNoah/
  insteadOf = git@github.com:SwiftlyNoah/
[url \"locked::$github/locked\"]
  insteadOf = https://github.com/SwiftlyNoah/locked
[url \"slow::$github/slow\"]
  insteadOf = https://github.com/SwiftlyNoah/slow" >$HOME/.gitconfig
# Remote helpers for GitHub refusing to talk: one that cannot sign in, one that never answers.
zsh_bin=$(whence -p zsh)
print -rl -- "#!$zsh_bin -f" 'print -u2 -- "fatal: could not read Username for '"'https://github.com'"': terminal prompts disabled"' \
  'exit 128' >$tmp/bin/git-remote-locked
print -rl -- "#!$zsh_bin -f" 'zmodload zsh/zselect' 'zselect -t 3000' >$tmp/bin/git-remote-slow
chmod +x $tmp/bin/git-remote-*
export PATH=$tmp/bin:$PATH

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, condition (zsh code)
  if eval $2; then pass $1; else fail $1 "$2"; fi
}

config() { # owner, skip names...
  local owner=$1; shift
  jq -n --arg owner $owner '{repoPush: {owner: $owner, skip: $ARGS.positional, repos: []}}' \
    --args "$@" >$DOTFILES_LOCAL_CONFIG
}
remote() { git init -q --bare $github/$1.git; } # GitHub's copy of <name>, empty
commits() { # repo, how many: commits on its current branch
  repeat $2 git -C $1 commit -q --allow-empty -m "commit $RANDOM"
}
repo() { # dir under HOME, origin URL (none: no origin): a repo with one commit on main
  git init -q $HOME/$1
  commits $HOME/$1 1
  [[ -z ${2:-} ]] || git -C $HOME/$1 remote add origin $2
}
publish() { git -C $HOME/$1 push -q origin main; } # dir: GitHub's main becomes the repo's
main() { git -C $1 rev-parse -q --verify refs/heads/main; } # repo: its main
# zsh -f, since nix-darwin's /etc/zshenv would otherwise reset PATH, dropping the stub helpers.
run() { # arguments: repo-push's output in $out, its exit status in $run_status
  out=$($zsh_bin -f $repo_push "$@" 2>&1)
  run_status=$?
}
has() { # what, a line repo-push printed
  if (( ${${(f)out}[(Ie)$2]} )); then pass $1; else fail $1 "no line: $2\n      in:\n$out"; fi
}

# The Mac: one repo for each case.
config SwiftlyNoah Guarded # skip names match whatever their capitals
repos() { # repoPush.repos becomes these
  jq '.repoPush.repos = $ARGS.positional' --args "$@" <$DOTFILES_LOCAL_CONFIG >$tmp/config.next &&
    mv $tmp/config.next $DOTFILES_LOCAL_CONFIG
}
# repo-push pushes only the repos repoPush.repos lists: the cases below, each listed.
clean=('~/coding/ahead' '~/coding/equal' '~/coding/tagged' '~/coding/behind' '~/projects/extra'
  '~/projects/later' '~/github/SwiftlyNoah/diverged' '~/coding/fresh' '~/github/SwiftlyNoah/guarded'
  '~/coding/elsewhere' '~/coding/mirrored' '~/coding/twourl' '~/coding/local-only' '~/coding/no-main'
  '~/coding/rewritten' '~/coding/dots')
into_me=('~/projects/linked' '~/projects/gitfile' '~/projects/nofollow' '~/coding/cwt' '~/coding/wtmain'
  '~/coding/sep' '~/coding/borrow' '~/coding/borrow2' '~/coding/mirror')
repos $clean '~/coding/declined' $into_me
remote ahead; repo coding/ahead https://github.com/SwiftlyNoah/ahead.git; publish coding/ahead
commits $HOME/coding/ahead 2
git -C $HOME/coding/ahead tag -a v1 -m v1 # annotated, on main: goes along
git -C $HOME/coding/ahead tag light       # lightweight: stays
git -C $HOME/coding/ahead switch -q -c feature
commits $HOME/coding/ahead 1
git -C $HOME/coding/ahead tag -a v1-feature -m feature # annotated, not on main: stays
git -C $HOME/coding/ahead switch -q main
print -r -- "work in progress" >$HOME/coding/ahead/draft.txt # uncommitted: stays
git -C $HOME/coding/ahead worktree add -q $HOME/coding/ahead-wt feature # a linked worktree: not a repo of its own
remote equal; repo coding/equal https://github.com/SwiftlyNoah/equal.git; publish coding/equal
# The URL without .git and in other capitals, as GitHub takes it.
remote Tagged; repo coding/tagged https://github.com/SwiftlyNoah/Tagged; publish coding/tagged
git -C $HOME/coding/tagged tag -a v2 -m v2 # main already on GitHub, its new tag isn't
# Pushed to from elsewhere: origin/main here is behind GitHub until a fetch.
remote behind; repo coding/behind https://github.com/SwiftlyNoah/behind.git; publish coding/behind
git clone -q $github/behind.git $tmp/elsewhere; commits $tmp/elsewhere 2; git -C $tmp/elsewhere push -q origin main
remote extra; repo projects/extra https://github.com/SwiftlyNoah/extra.git # from repoPush.repos
commits $HOME/projects/extra 1
remote diverged; repo github/SwiftlyNoah/diverged git@github.com:SwiftlyNoah/diverged.git; publish github/SwiftlyNoah/diverged
commits $HOME/github/SwiftlyNoah/diverged 1; publish github/SwiftlyNoah/diverged
git -C $HOME/github/SwiftlyNoah/diverged reset -q --hard HEAD~1
commits $HOME/github/SwiftlyNoah/diverged 3
remote fresh; repo coding/fresh https://github.com/SwiftlyNoah/fresh.git
commits $HOME/coding/fresh 1
remote guarded; repo github/SwiftlyNoah/guarded https://github.com/SwiftlyNoah/guarded.git; publish github/SwiftlyNoah/guarded
commits $HOME/github/SwiftlyNoah/guarded 1
remote declined; repo coding/declined https://github.com/SwiftlyNoah/declined.git; publish coding/declined
commits $HOME/coding/declined 1
print -rl -- "#!$zsh_bin -f" 'print -u2 -- "protected branch hook declined"' 'exit 1' >$github/declined.git/hooks/pre-receive
chmod +x $github/declined.git/hooks/pre-receive
repo coding/elsewhere https://github.com/someone-else/elsewhere.git
remote mirrored; repo coding/mirrored https://github.com/SwiftlyNoah/mirrored.git # pushes go elsewhere
git -C $HOME/coding/mirrored remote set-url --push origin https://github.com/someone-else/mirrored.git
remote twourl; repo coding/twourl https://elsewhere.example/twourl.git # fetched from there, pushed to both
git -C $HOME/coding/twourl remote set-url --add origin https://github.com/SwiftlyNoah/twourl.git
commits $HOME/coding/twourl 1
repo coding/local-only
git init -q -b trunk $HOME/coding/no-main; commits $HOME/coding/no-main 1
git -C $HOME/coding/no-main remote add origin https://github.com/SwiftlyNoah/no-main.git
# Git's own URL rewrites count: origin says rewritten, but pushInsteadOf sends pushes to
# victim, an empty repo on GitHub.
remote rewritten; repo coding/rewritten https://github.com/SwiftlyNoah/rewritten.git; publish coding/rewritten
commits $HOME/coding/rewritten 1
remote victim
git -C $HOME/coding/rewritten config url.file://$github/victim.git.pushInsteadOf https://github.com/SwiftlyNoah/rewritten.git
# dotfiles takes pull requests only, even when listed and not in repoPush.skip.
remote dotfiles; repo coding/dots https://github.com/SwiftlyNoah/dotfiles.git; publish coding/dots
commits $HOME/coding/dots 1
# One of the owner's repos that repoPush.repos leaves out: a note, never pushed.
remote unlisted; repo coding/unlisted https://github.com/SwiftlyNoah/unlisted.git; publish coding/unlisted
commits $HOME/coding/unlisted 1
# ~/me: a module that somehow has a GitHub remote, one whose remote is GitHub under an SSH
# Host alias, one whose SSH remote is elsewhere, and a link to the first from ~/coding, which
# must count as ~/me too.
remote secret; repo me/secret https://github.com/SwiftlyNoah/secret.git; publish me/secret
commits $HOME/me/secret 1
mkdir -p $HOME/.ssh
print -l 'Host gh-alias' '  HostName GitHub.com' >$HOME/.ssh/config
repo me/aliased gh-alias:SwiftlyNoah/aliased.git
repo me/notes git@example.com:notes.git
ln -s $HOME/me/secret $HOME/coding/secret-link
# ~/me at any depth: a repo four folders down with a GitHub remote, and one inside
# node_modules, which is never looked in.
remote deep; repo me/academics/2026/fall/deep https://github.com/SwiftlyNoah/deep.git
repo me/site/node_modules/pkg https://github.com/SwiftlyNoah/pkg.git
# A downloaded package's .git file whose git dir is gone: git cannot read it, quietly.
mkdir -p $HOME/me/fonts/pkg; print -r -- 'gitdir: ../../nowhere/.git' >$HOME/me/fonts/pkg/.git
# Repos in repoPush.repos whose git dir is in ~/me, one through a .git link and one through a
# gitdir file (spelled as /System/Volumes/Data has it, where that exists): git works in ~/me's
# repo, so they are ~/me's, never pushed. Each is ahead of GitHub.
store=$HOME/me/store
mkdir -p $store
for name in linked gitfile; do
  remote $name
  git init -q --separate-git-dir $store/$name.git $HOME/projects/$name
  commits $HOME/projects/$name 1
  git -C $HOME/projects/$name remote add origin https://github.com/SwiftlyNoah/$name.git
  publish projects/$name
  commits $HOME/projects/$name 1
done
rm $HOME/projects/linked/.git
ln -s $store/linked.git $HOME/projects/linked/.git
data=/System/Volumes/Data${store:A}
[[ -d $data ]] || data=$store
print -r -- "gitdir: $data/gitfile.git" >$HOME/projects/gitfile/.git
# Listed repos with git data in ~/me some other way, each ahead of an empty GitHub repo or
# one it published to:
# a gitdir file spelling ~/me as /.nofollow does,
remote nofollow
git init -q --separate-git-dir $store/nofollow.git $HOME/projects/nofollow
git -C $HOME/projects/nofollow remote add origin https://github.com/SwiftlyNoah/nofollow.git
commits $HOME/projects/nofollow 2
data=/.nofollow${store:A}
[[ -d $data ]] || data=$store
print -r -- "gitdir: $data/nofollow.git" >$HOME/projects/nofollow/.git
# a work tree in ~/me (core.worktree),
remote cwt; repo coding/cwt https://github.com/SwiftlyNoah/cwt.git
mkdir -p $HOME/me/cwt-tree
git -C $HOME/coding/cwt config core.worktree $HOME/me/cwt-tree
commits $HOME/coding/cwt 1
# a linked worktree in ~/me where main is checked out and committed to,
remote wtmain; repo coding/wtmain https://github.com/SwiftlyNoah/wtmain.git; publish coding/wtmain
git -C $HOME/coding/wtmain switch -q -c side
git -C $HOME/coding/wtmain worktree add -q $HOME/me/wt main
commits $HOME/me/wt 1
# a ~/me repo whose git dir is the listed repo's (git init --separate-git-dir from ~/me),
remote sep; mkdir -p $HOME/coding/sep
git init -q --separate-git-dir $HOME/coding/sep/.git $HOME/me/sep
git -C $HOME/me/sep remote add origin https://github.com/SwiftlyNoah/sep.git
commits $HOME/me/sep 2
# objects borrowed from a ~/me repo (git clone --shared), directly and through another
# clone that borrows them in turn,
remote borrow; remote borrow2
repo me/vault; commits $HOME/me/vault 1
git clone -q --shared $HOME/me/vault $HOME/coding/borrow
git -C $HOME/coding/borrow remote set-url origin https://github.com/SwiftlyNoah/borrow.git
git clone -q --shared $HOME/me/vault $HOME/coding/mid
git clone -q --shared $HOME/coding/mid $HOME/coding/borrow2
git -C $HOME/coding/borrow2 remote set-url origin https://github.com/SwiftlyNoah/borrow2.git
# and another remote, given relative to the repo, in ~/me.
remote mirror; repo coding/mirror https://github.com/SwiftlyNoah/mirror.git; publish coding/mirror
commits $HOME/coding/mirror 1
git -C $HOME/coding/mirror remote add backup ../../me/backup.git

typeset -A before # each GitHub repo's main before any run
for bare in $github/*.git; before[${bare:t:r}]=$(git -C $bare rev-parse -q --verify refs/heads/main)
github_main() { git -C $github/$1.git rev-parse -q --verify refs/heads/main; }
github_tags() { git -C $github/$1.git tag --list | sort | tr '\n' ' '; }
unchanged() { # GitHub repos that no run may change
  local name moved=()
  for name; do
    [[ $(github_main $name) == ${before[$name]} ]] || moved+=($name)
  done
  if (( $#moved )); then fail "on GitHub unchanged: $*" "main moved: $moved"; else pass "on GitHub unchanged: $*"; fi
}

into="has git data in ~/me (its folder, work tree, git dir, a worktree, alternates or a remote); nothing pushed from it"
moved=(nofollow cwt wtmain sep borrow borrow2 mirror rewritten dotfiles unlisted) # ahead of GitHub, never pushed

# A dry run says what a push would send, and sends nothing.
run --dry-run
has "dry run: ahead" 'push    ~/coding/ahead  would push 2 commits, 1 tag'
has "dry run: GitHub without a main" 'push    ~/coding/fresh  would push 2 commits'
has "dry run: a new tag on a main GitHub has" 'push    ~/coding/tagged  would push 1 tag'
has "dry run: a repo from repoPush.repos" 'push    ~/projects/extra  would push 2 commits'
summary='pushed 4 repos, 17 failures (~/me/academics/2026/fall/deep, ~/me/aliased, ~/me/secret, ~/me/sep, ~/me/wt, ~/projects/later, ~/coding/borrow, ~/coding/borrow2, ~/coding/cwt, ~/coding/mirror, ~/coding/sep, ~/coding/wtmain, ~/projects/gitfile, ~/projects/linked, ~/projects/nofollow, ~/coding/declined, ~/github/SwiftlyNoah/diverged), 1 unlisted repo (~/coding/unlisted)'
has "dry run: summary" \
  'would have pushed 5 repos, 16 failures (~/me/academics/2026/fall/deep, ~/me/aliased, ~/me/secret, ~/me/sep, ~/me/wt, ~/projects/later, ~/coding/borrow, ~/coding/borrow2, ~/coding/cwt, ~/coding/mirror, ~/coding/sep, ~/coding/wtmain, ~/projects/gitfile, ~/projects/linked, ~/projects/nofollow, ~/github/SwiftlyNoah/diverged), 1 unlisted repo (~/coding/unlisted)'
unchanged ahead declined extra fresh Tagged deep linked gitfile $moved
check "dry run: no new tags on GitHub" '[[ -z $(github_tags ahead)$(github_tags Tagged) ]]'
check "dry run: no job health file" '[[ ! -e $health ]]'
check "dry run: exits 1 when something would fail" '(( run_status == 1 ))'
check "dry run: GitHub's main fetched into origin/main" \
  '[[ $(git -C $HOME/coding/behind rev-parse refs/remotes/origin/main) == ${before[behind]} ]]'
check "dry run: no FETCH_HEAD" '[[ ! -e $HOME/coding/behind/.git/FETCH_HEAD ]]'

# The run.
run
has "ahead: pushed" 'push    ~/coding/ahead  2 commits, 1 tag'
check "ahead: GitHub's main is the repo's" '[[ $(github_main ahead) == $(main $HOME/coding/ahead) ]]'
check "ahead: only main and the annotated tag on it" \
  '[[ $(git -C $github/ahead.git for-each-ref --format="%(refname)" | tr "\n" " ") == "refs/heads/main refs/tags/v1 " ]]'
check "ahead: uncommitted work stays uncommitted" \
  '[[ $(git -C $HOME/coding/ahead status --porcelain) == "?? draft.txt" ]]'
check "a linked worktree is not a repo of its own" '[[ $out != *ahead-wt* ]]'
has "equal: up to date" 'ok      ~/coding/equal  up to date'
has "tags: a new tag on a main GitHub has" 'push    ~/coding/tagged  1 tag'
check "tags: on GitHub" '[[ $(github_tags Tagged) == "v2 " ]]'
has "a repo from repoPush.repos" 'push    ~/projects/extra  2 commits'
has "a repoPush.repos entry that is not a repo" 'FAIL    ~/projects/later  is in repoPush.repos but is not a git repo'
has "behind: nothing to push" 'behind  ~/coding/behind  2 commits behind GitHub'"'"'s main, nothing to push'
has "diverged: a failure, never forced" \
  'FAIL    ~/github/SwiftlyNoah/diverged  main has diverged from GitHub'"'"'s (3 here, 1 there), left as it is'
has "GitHub without a main: pushed" 'push    ~/coding/fresh  2 commits'
check "GitHub without a main: has the repo's" '[[ $(github_main fresh) == $(main $HOME/coding/fresh) ]]'
has "a protected main is skipped" 'skip    ~/github/SwiftlyNoah/guarded  guarded takes pull requests only (repoPush.skip)'
has "a rejected push" 'FAIL    ~/coding/declined  GitHub rejected the push (pre-receive hook declined)'
has "another owner's repo is skipped" 'skip    ~/coding/elsewhere  origin is not github.com/SwiftlyNoah'
has "a push URL elsewhere is skipped" 'skip    ~/coding/mirrored  origin pushes somewhere other than its URL'
has "an origin with two URLs is skipped" 'skip    ~/coding/twourl  origin has more than one URL'
has "a repo with no origin is skipped" 'skip    ~/coding/local-only  no origin'
has "a repo with no main is skipped" 'skip    ~/coding/no-main  no main branch'
has "~/me: a GitHub remote is a failure" \
  'FAIL    ~/me/secret  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
has "~/me: GitHub under an SSH Host alias is a failure" \
  'FAIL    ~/me/aliased  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
check "~/me: an SSH remote elsewhere is not GitHub" '[[ $out != *"~/me/notes"* ]]'
has "~/me: counted, never pushed" 'never   ~/me  8 repos, checked for GitHub remotes only'
check "~/me: a link to it from ~/coding is ~/me too" '[[ $out != *secret-link* ]]'
has "~/me: a repo four folders down with a GitHub remote is a failure" \
  'FAIL    ~/me/academics/2026/fall/deep  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
check "~/me: nothing inside node_modules is looked at" '[[ $out != *node_modules* ]]'
check "~/me: a .git git cannot read prints nothing" '[[ $out != *"not a git repository"* ]]'
has "~/me: a .git link into it is ~/me's" \
  "FAIL    ~/projects/linked  $into"
has "~/me: a gitdir file into it is ~/me's" "FAIL    ~/projects/gitfile  $into"
for case in "nofollow:a gitdir file spelling ~/me with /.nofollow" "coding/cwt:a work tree in ~/me" \
  "coding/wtmain:a linked worktree in ~/me" "coding/sep:a ~/me repo's git dir" \
  "coding/borrow:objects borrowed from ~/me" "coding/borrow2:objects borrowed from ~/me through another clone" \
  "coding/mirror:a remote in ~/me"; do
  [[ ${case%%:*} == */* ]] && dir=${case%%:*} || dir=projects/${case%%:*}
  has "~/me: ${case#*:}" "FAIL    ~/$dir  $into"
done
has "~/me: a ~/me repo with its git dir elsewhere still counts" \
  'FAIL    ~/me/sep  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
has "git's pushInsteadOf counts" 'skip    ~/coding/rewritten  origin pushes somewhere other than its URL'
check "git's pushInsteadOf: nothing reaches where it points" '[[ -z $(github_main victim) ]]'
has "dotfiles is never pushed, even when listed" 'skip    ~/coding/dots  dotfiles takes pull requests only (always)'
has "an unlisted repo: a note" \
  'note    ~/coding/unlisted  origin is SwiftlyNoah/unlisted, but repoPush.repos does not list it; not pushed'
check "a link into ~/me from ~/coding gets no note" '[[ $out != *secret-link* ]]'
unchanged behind diverged guarded declined mirrored twourl secret deep linked gitfile $moved
check "the run exits 1" '(( run_status == 1 ))'
has "the run's summary" $summary
check "job health: the failures by name" \
  'jq -e ".label == \"repo-push\" and .ok == false and .every_minutes == 1440
    and (.summary | startswith(\"pushed 4 repos, 17 failures (~/me/academics/2026/fall/deep, ~/me/aliased, \"))
    and (.log | endswith(\"/Library/Logs/repo-push.log\"))" $health >/dev/null'

# Once the failures are gone, a second run finds everything up to date and passes.
rm -rf $HOME/github/SwiftlyNoah/diverged $HOME/coding/declined $HOME/me $HOME/projects/linked \
  $HOME/projects/gitfile $HOME/projects/nofollow $HOME/coding/(cwt|wtmain|sep|borrow|borrow2|mid|mirror|unlisted)
repos ${clean:#\~/github/SwiftlyNoah/diverged}
git init -q $HOME/projects/later
# Run as from a git hook or alias, with git's settings for one repo: they are dropped.
GIT_DIR=$tmp/nowhere GIT_CONFIG_PARAMETERS="'remote.origin.pushurl'='https://github.com/someone-else/x.git'" run
has "again: up to date" 'ok      ~/coding/ahead  up to date'
check "again: job health ok" \
  'jq -e ".ok and .summary == \"pushed 0 repos, 0 failures\" and .failing_since == null" $health >/dev/null'
check "again: exits 0" '(( run_status == 0 ))'

# A folder in ~/me that cannot be read: nothing is pushed at all.
commits $HOME/coding/ahead 1
mkdir -p $HOME/me/locked && chmod 000 $HOME/me/locked
run
check "unreadable ~/me: a failure, nothing pushed" \
  '(( run_status == 1 )) && [[ $out == *"could not read every folder in ~/me, so nothing was pushed"* ]] && [[ $(github_main ahead) != $(main $HOME/coding/ahead) ]]'
check "unreadable ~/me: job health" \
  'jq -e ".ok == false and (.summary | startswith(\"could not read every folder in ~/me\"))" $health >/dev/null'
chmod 700 $HOME/me/locked && rm -rf $tmp/home/me

# repoPush.meRemotes: the ~/me repos allowed a GitHub remote (course repos), each matched by
# device and inode. Each is shown as allowed and never pushed, even when ahead of GitHub or
# listed in repoPush.repos; every other ~/me repo with a GitHub remote is still a failure.
term=me/academics/terms/2026-fall
remote cs50; repo $term/cs50 https://github.com/SwiftlyNoah/cs50.git; publish $term/cs50
commits $HOME/$term/cs50 1
remote style50; repo $term/cs50/style50 https://github.com/SwiftlyNoah/style50.git; publish $term/cs50/style50
commits $HOME/$term/cs50/style50 1
remote cs1200; repo $term/cs1200 https://github.com/SwiftlyNoah/cs1200.git; publish $term/cs1200
commits $HOME/$term/cs1200 1
remote cs61; repo $term/cs61 https://github.com/SwiftlyNoah/cs61.git # not allowed
# An allowed course repo whose git dir is in ~/coding, the repo there that uses it, and a
# worktree of cs50 in ~/coding: both listed, both refused.
remote course; mkdir -p $HOME/coding/course
git init -q --separate-git-dir $HOME/coding/course/.git $HOME/$term/course
git -C $HOME/$term/course remote add origin https://github.com/SwiftlyNoah/course.git
commits $HOME/$term/course 2
git -C $HOME/$term/cs50 worktree add -q -b wt $HOME/coding/cs50-wt
commits $HOME/coding/cs50-wt 1
# Spellings: through a link from outside ~/me, and with ./ and a trailing slash. Widenings: a
# folder holding repos, a repo outside ~/me, a link in ~/me to one, a path that is not there,
# and a relative path.
ln -s $HOME/$term $HOME/school
ln -s $HOME/coding/equal $HOME/me/equal-link
for name in cs50 style50 cs1200 cs61 course; before[$name]=$(github_main $name)
me_remotes() { # repoPush.meRemotes becomes these
  jq '.repoPush.meRemotes = $ARGS.positional' --args "$@" <$DOTFILES_LOCAL_CONFIG >$tmp/config.next &&
    mv $tmp/config.next $DOTFILES_LOCAL_CONFIG
}
me_remotes "~/$term/cs50" "~/$term/cs50/./style50/" '~/school/cs1200' "~/$term/course" '~/me/academics' \
  '~/coding/ahead' '~/me/equal-link' '~/me/gone' "$term/cs61"
repos ${clean:#\~/github/SwiftlyNoah/diverged} "~/$term/cs50" '~/coding/course' '~/coding/cs50-wt'
run
allowed="has a GitHub remote, which repoPush.meRemotes allows; never pushed"
has "meRemotes: an allowed repo with a GitHub remote is shown, not failed" "allow   ~/$term/cs50  $allowed"
has "meRemotes: an allowed repo inside another one" "allow   ~/$term/cs50/style50  $allowed"
has "meRemotes: an entry spelled through a link from outside ~/me" "allow   ~/$term/cs1200  $allowed"
has "meRemotes: an allowed repo whose git dir is elsewhere" "allow   ~/$term/course  $allowed"
has "meRemotes: a ~/me repo it leaves out is still a failure" \
  "FAIL    ~/$term/cs61  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it"
has "meRemotes: a folder holding repos allows none of them" \
  'FAIL    ~/me/academics  is in repoPush.meRemotes but is not a repo in ~/me; it allows nothing'
has "meRemotes: a repo outside ~/me is refused" \
  'FAIL    ~/coding/ahead  is in repoPush.meRemotes but is not in ~/me; it allows nothing'
has "meRemotes: a link in ~/me to a repo outside is refused" \
  'FAIL    ~/me/equal-link  is in repoPush.meRemotes but is not in ~/me; it allows nothing'
has "meRemotes: a path that is not there is refused" \
  'FAIL    ~/me/gone  is in repoPush.meRemotes but is not a repo in ~/me; it allows nothing'
has "meRemotes: a relative path is refused" \
  "FAIL    $term/cs61  is in repoPush.meRemotes but is not a full path (/ or ~/); it allows nothing"
has "meRemotes: an allowed repo listed in repoPush.repos is never pushed" "FAIL    ~/$term/cs50  $into"
has "meRemotes: a repo using an allowed repo's git dir is refused" "FAIL    ~/coding/course  $into"
has "meRemotes: a worktree of an allowed repo is refused" "FAIL    ~/coding/cs50-wt  $into"
has "meRemotes: the rest is still pushed" 'push    ~/coding/ahead  1 commit'
unchanged cs50 style50 cs1200 cs61 course
check "meRemotes: the cs50 worktree's branch is not on GitHub" \
  '[[ -z $(git -C $github/cs50.git for-each-ref refs/heads/wt) ]]'
has "meRemotes: the summary names the allowed repos by folder" \
  "pushed 1 repo, 9 failures (~/me/academics, ~/coding/ahead, ~/me/equal-link, ~/me/gone, $term/cs61, ~/$term/cs61, ~/coding/course, ~/coding/cs50-wt, ~/$term/cs50), 4 ~/me repos allowed a GitHub remote (course, cs1200, cs50, style50)"
check "meRemotes: job health fails" \
  'jq -e ".ok == false and (.summary | startswith(\"pushed 1 repo, 9 failures (~/me/academics, ~/coding/ahead, \"))" $health >/dev/null'
# With only allowed repos left, the run passes and still pushes none of them.
rm -rf $tmp/home/$term/cs61 $tmp/home/coding/course $tmp/home/coding/cs50-wt
rm $tmp/home/me/equal-link
git -C $HOME/$term/cs50 worktree prune
me_remotes "~/$term/cs50" "~/$term/cs50/./style50/" '~/school/cs1200'
repos ${clean:#\~/github/SwiftlyNoah/diverged}
run
summary="pushed 0 repos, 0 failures, 3 ~/me repos allowed a GitHub remote (cs1200, cs50, style50)"
check "meRemotes: only allowed repos: the run passes" '(( run_status == 0 ))'
has "meRemotes: only allowed repos: the summary" $summary
check "meRemotes: only allowed repos: job health ok" 'jq -e --arg s $summary ".ok and .summary == \$s" $health >/dev/null'
unchanged cs50 style50 cs1200
# A meRemotes that is not a list of paths stops the run: nothing is pushed.
commits $HOME/coding/ahead 1
for bad in '"~/me/x"' '[1]' '[""]' '{"a": "~/me/x"}'; do
  jq --argjson bad $bad '.repoPush.meRemotes = $bad' <$DOTFILES_LOCAL_CONFIG >$tmp/config.next &&
    mv $tmp/config.next $DOTFILES_LOCAL_CONFIG
  run
  check "meRemotes $bad: the run stops, nothing pushed" \
    '(( run_status == 1 )) && [[ $out == *"repoPush.meRemotes in local/config.json is not a list of paths (README.md'"'"'s Repos on GitHub), so nothing was pushed" ]] && [[ $(github_main ahead) != $(main $HOME/coding/ahead) ]]'
done
check "meRemotes not a list: job health" \
  'jq -e ".ok == false and (.summary | startswith(\"repoPush.meRemotes in local/config.json is not a list of paths\"))" $health >/dev/null'
rm -rf $tmp/home/me
rm $tmp/home/school

# What stops a run: no repoPush settings, and GitHub that cannot be reached or signed in to.
print '{}' >$DOTFILES_LOCAL_CONFIG
run
check "no repoPush.owner: a failure, nothing pushed" \
  '(( run_status == 1 )) && jq -e ".ok == false and (.summary | startswith(\"repoPush.owner is not set\"))" $health >/dev/null'
config SwiftlyNoah
repos '~/coding/locked' '~/coding/next'
rm -rf $HOME/coding $HOME/github $HOME/projects $HOME/me
repo coding/locked https://github.com/SwiftlyNoah/locked.git
repo coding/next https://github.com/SwiftlyNoah/next.git
run
has "no sign-in: one line saying what is missing" \
  'git has no GitHub sign-in here (credential helper: !f()); run github-setup in a terminal; stopped there, pushed 0 repos, 1 failure (~/coding/locked)'
check "no sign-in: an inline credential helper's secret stays out" '[[ $out != *synthetic* && $(<$health) != *synthetic* ]]'
check "no sign-in: the run stops at the first repo it hits" '[[ $out != *"~/coding/next"* ]]'
check "no sign-in: job health" \
  'jq -e ".ok == false and (.summary | startswith(\"git has no GitHub sign-in here\"))" $health >/dev/null'
rm -rf $HOME/coding/locked $HOME/coding/next
repo coding/slow https://github.com/SwiftlyNoah/slow.git
repos '~/coding/slow'
REPO_PUSH_TIMEOUT=1 run
check "no answer: a time limit" \
  '[[ $out == *"git took over 1 s talking to GitHub (a keychain prompt waiting for an answer?); stopped there"* ]]'

run --verbose
check "an unknown option: usage, nothing run" '(( run_status == 64 )) && [[ $out == "usage: repo-push [--dry-run]" ]]'

(( fails == 0 ))
