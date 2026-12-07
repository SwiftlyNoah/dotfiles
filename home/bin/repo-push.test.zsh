#!/bin/zsh
# Checks repo-push against bare repos in a temp folder standing in for GitHub: the repos'
# origins say https://github.com/SwiftlyNoah/<name>.git (or the SSH form), and the test's own
# git config rewrites them to file:// URLs there (url.<base>.insteadOf), so the owner match
# applies as it does on a real Mac.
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
github=$tmp/github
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
[url \"locked::x/\"]
  insteadOf = https://github.com/SwiftlyNoah/locked
[url \"slow::x/\"]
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
repos '~/projects/extra' '~/projects/later' '~/projects/linked' '~/projects/gitfile'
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

typeset -A before # each GitHub repo's main before any run
for bare in $github/*.git; before[${bare:t:r}]=$(git -C $bare rev-parse -q --verify refs/heads/main)
github_main() { git -C $github/$1.git rev-parse -q --verify refs/heads/main; }
github_tags() { git -C $github/$1.git tag --list | sort | tr '\n' ' '; }
unchanged() { # GitHub repos that no run may change
  local name
  for name; do
    [[ $(github_main $name) == ${before[$name]} ]] || { fail "$name on GitHub unchanged" "main moved"; return; }
  done
  pass "on GitHub unchanged: $*"
}

# A dry run says what a push would send, and sends nothing.
run --dry-run
has "dry run: ahead" 'push    ~/coding/ahead  would push 2 commits, 1 tag'
has "dry run: GitHub without a main" 'push    ~/coding/fresh  would push 2 commits'
has "dry run: a new tag on a main GitHub has" 'push    ~/coding/tagged  would push 1 tag'
has "dry run: a repo from repoPush.repos" 'push    ~/projects/extra  would push 2 commits'
has "dry run: summary" \
  'would have pushed 5 repos, 7 failures (~/projects/later, ~/me/academics/2026/fall/deep, ~/me/aliased, ~/me/secret, ~/projects/gitfile, ~/projects/linked, ~/github/SwiftlyNoah/diverged)'
unchanged ahead declined extra fresh Tagged deep linked gitfile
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
has "~/me: counted, never pushed" 'never   ~/me  7 repos, checked for GitHub remotes only'
check "~/me: a link to it from ~/coding is ~/me too" '[[ $out != *secret-link* ]]'
has "~/me: a repo four folders down with a GitHub remote is a failure" \
  'FAIL    ~/me/academics/2026/fall/deep  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
check "~/me: nothing inside node_modules is looked at" '[[ $out != *node_modules* ]]'
check "~/me: a .git git cannot read prints nothing" '[[ $out != *"not a git repository"* ]]'
has "~/me: a .git link into it is ~/me's" \
  'FAIL    ~/projects/linked  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
has "~/me: a gitdir file into it is ~/me's" \
  'FAIL    ~/projects/gitfile  has a GitHub remote, and nothing in ~/me may reach GitHub; nothing pushed from it'
unchanged behind diverged guarded declined mirrored twourl secret deep linked gitfile
check "the run exits 1" '(( run_status == 1 ))'
check "job health: the failures by name" \
  'jq -e ".label == \"repo-push\" and .ok == false and .every_minutes == 1440
    and .summary == \"pushed 4 repos, 8 failures (~/projects/later, ~/me/academics/2026/fall/deep, ~/me/aliased, ~/me/secret, ~/projects/gitfile, ~/projects/linked, ~/coding/declined, ~/github/SwiftlyNoah/diverged)\"
    and (.log | endswith(\"/Library/Logs/repo-push.log\"))" $health >/dev/null'

# Once the failures are gone, a second run finds everything up to date and passes.
rm -rf $HOME/github/SwiftlyNoah/diverged $HOME/coding/declined $HOME/me/secret $HOME/me/aliased \
  $HOME/me/academics $store $HOME/projects/linked $HOME/projects/gitfile
repos '~/projects/extra' '~/projects/later'
git init -q $HOME/projects/later
# Run as from a git hook or alias, with git's settings for one repo: they are dropped.
GIT_DIR=$tmp/nowhere GIT_CONFIG_PARAMETERS="'remote.origin.pushurl'='https://github.com/someone-else/x.git'" run
has "again: up to date" 'ok      ~/coding/ahead  up to date'
check "again: job health ok" \
  'jq -e ".ok and .summary == \"pushed 0 repos, 0 failures\" and .failing_since == null" $health >/dev/null'
check "again: exits 0" '(( run_status == 0 ))'

# What stops a run: no repoPush settings, and GitHub that cannot be reached or signed in to.
print '{}' >$DOTFILES_LOCAL_CONFIG
run
check "no repoPush.owner: a failure, nothing pushed" \
  '(( run_status == 1 )) && jq -e ".ok == false and (.summary | startswith(\"repoPush.owner is not set\"))" $health >/dev/null'
config SwiftlyNoah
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
REPO_PUSH_TIMEOUT=1 run
check "no answer: a time limit" \
  '[[ $out == *"git took over 1 s talking to GitHub (a keychain prompt waiting for an answer?); stopped there"* ]]'

run --verbose
check "an unknown option: usage, nothing run" '(( run_status == 64 )) && [[ $out == "usage: repo-push [--dry-run]" ]]'

(( fails == 0 ))
