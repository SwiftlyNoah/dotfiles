#!/bin/zsh
# Checks home/bin/clip: each target flag, the text from arguments and from stdin, text that is not
# ASCII and has many lines arriving byte for byte on every Mac, a Mac that is down or hangs, the
# 1 MB limit, a config clip can't use, --check touching no clipboard, and the exit codes.
# Run: zsh home/bin/clip.test.zsh
# clip runs as its own zsh -f with PATH set to a temp bin folder holding only stubs of pbcopy,
# ssh and scutil and a link to jq, so no folder with the real pbcopy or ssh is on it and a broken
# stub fails instead of touching a clipboard or another Mac. The ssh stub plays the other Mac: it
# runs the remote command with zsh, under a PATH whose only tool is the same pbcopy stub, which
# writes what it is given to a file named for the Mac it plays. The local config, HOME and every
# file the stubs write are in one temp folder. The Macs and hosts are made up.
emulate -L zsh
setopt no_multibyte # lengths count bytes, as in clip
zmodload zsh/system zsh/datetime
script=${0:A:h}/clip
zsh_bin=$(whence -p zsh)
jq_bin=$(whence -p jq) || { print "FAIL  jq is not on PATH"; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export HOME=$tmp/home DOTFILES_LOCAL_CONFIG=$tmp/config.json STUB=$tmp/stub STUB_REMOTE_PATH=$tmp/remote
export STUB_LOCAL_HOST=Desk-Mac
mkdir -p $HOME $STUB $tmp/bin $tmp/remote $tmp/nopbcopy $tmp/empty
ln -s $jq_bin $tmp/bin/jq
ln -s $jq_bin $tmp/nopbcopy/jq
stub() { # folder, name, body: a zsh -f script
  print -rl -- "#!$zsh_bin -f" $3 >$1/$2
  chmod +x $1/$2
}
# pbcopy writes its stdin, byte for byte, to clipboard.<Mac> (here, or the host ssh played) and
# its LC_ALL to locale.<Mac>, and notes the call. With the Mac in STUB_PBCOPY_FAIL it fails.
pbcopy='setopt no_multibyte
zmodload zsh/system
where=${STUB_WHERE:-here}
print -r -- "pbcopy $where $#" >>$STUB/calls
if [[ " ${STUB_PBCOPY_FAIL:-} " == *" $where "* ]]; then print -u2 "pbcopy: could not write to the pasteboard"; exit 1; fi
print -r -- "${LC_ALL-unset}" >$STUB/locale.$where
text=
while sysread -s 65536 chunk; do text+=$chunk; done
print -rn -- $text >$STUB/clipboard.$where'
stub $tmp/bin pbcopy $pbcopy
stub $tmp/remote pbcopy $pbcopy
# ssh notes its arguments and plays the host after --: down (STUB_DOWN), hanging (STUB_HANG),
# without pbcopy (STUB_NOPBCOPY), or running the command with the remote PATH.
ssh='zmodload zsh/zselect
print -r -- "ssh $*" >>$STUB/calls
args=("$@")
integer i=${args[(ie)--]}
dest=${args[i+1]} command=${(j: :)args[i+2,-1]}
host=${dest#*@}
if [[ " ${STUB_DOWN:-} " == *" $host "* ]]; then
  print -u2 -r -- "ssh: connect to host $host port 22: Operation timed out"; exit 255
fi
if [[ " ${STUB_HANG:-} " == *" $host "* ]]; then zselect -t 1000; exit 0; fi
remote=$STUB_REMOTE_PATH
[[ " ${STUB_NOPBCOPY:-} " != *" $host "* ]] || remote=/nonexistent
STUB_WHERE=$host PATH=$remote exec '$zsh_bin' -fc $command'
stub $tmp/bin ssh $ssh
stub $tmp/nopbcopy ssh $ssh
stub $tmp/bin scutil '[[ $* == "--get LocalHostName" ]] && print -r -- $STUB_LOCAL_HOST'
stub $tmp/nopbcopy scutil '[[ $* == "--get LocalHostName" ]] && print -r -- $STUB_LOCAL_HOST'

integer fails=0 st
pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2\n      exit $st\n      out: $out\n      err: $err\n      calls: $(calls)"; fi
}
slurp() { # a file's exact bytes in REPLY; fails when there is no file
  local chunk
  REPLY=
  [[ -f $1 ]] || return 1
  { while sysread -s 65536 chunk; do REPLY+=$chunk; done } <$1
}
none() { print -r -- $STUB/clipboard.*(N); } # the clipboards written, if any
calls() { slurp $STUB/calls && print -rn -- $REPLY; }
clipboard() { slurp $STUB/clipboard.$1 && print -rn -- $REPLY; } # here or a host
reset() { rm -f $STUB/*(N); }
clip() { # runs clip with PATH=${run_path:-$tmp/bin} and stdin from $input (a file) or /dev/null; sets st, out, err
  reset
  PATH=${run_path:-$tmp/bin} $zsh_bin -f $script "$@" <${input:-/dev/null} >$tmp/out 2>$tmp/err
  st=$?
  slurp $tmp/out; out=$REPLY
  slurp $tmp/err; err=$REPLY
}
input() { print -rn -- $1 >$tmp/in; input=$tmp/in; } # stdin for the next runs
config() { print -r -- $1 >$DOTFILES_LOCAL_CONFIG; }
macs='{"clip": [
  {"name": "desk", "host": "Desk-Mac", "ssh": "desk-mac"},
  {"name": "mbp", "host": "Lap-Mac", "ssh": "me@lap-mac"}]}'
config $macs

# The targets.
clip hello world
check "with no flag the text goes here and to the other Mac" '(( st == 0 )) &&
  [[ $(clipboard here) == "hello world" && $(clipboard lap-mac) == "hello world" && -z $err ]]'
check "a line for each, this Mac first" '[[ $out == "clip: copied 11 bytes here (desk)
clip: copied 11 bytes to mbp (me@lap-mac)
" ]]'
check "this Mac is never reached over ssh" '[[ $(calls) != *desk-mac* && $(calls) == *" -- me@lap-mac LC_ALL=en_US.UTF-8 pbcopy"* ]]'
check "ssh never prompts, gives up on a dead link and takes no forwarding" '[[ $(calls) == *"ssh -T -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 -o ClearAllForwardings=yes -o LogLevel=ERROR -- me@lap-mac "* ]]'
check "pbcopy gets a UTF-8 locale on both Macs" '[[ $(<$STUB/locale.here) == en_US.UTF-8 && $(<$STUB/locale.lap-mac) == en_US.UTF-8 ]]'
clip --all hello
check "--all is the same" '(( st == 0 )) && [[ $(clipboard here) == hello && $(clipboard lap-mac) == hello ]]'
clip --here hello
check "--here copies on this Mac only" '(( st == 0 )) && [[ $(clipboard here) == hello && $out == "clip: copied 5 bytes here (desk)
" && $(calls) != *ssh* ]]'
clip --mbp hello
check "--mbp copies on the MacBook only" '(( st == 0 )) && [[ $(clipboard lap-mac) == hello && ! -e $STUB/clipboard.here &&
  $out == "clip: copied 5 bytes to mbp (me@lap-mac)
" ]]'
clip --desk hello
check "the flag of the Mac running clip is here" '(( st == 0 )) && [[ $(clipboard here) == hello && $(calls) != *ssh* ]]'
clip --mbp --here --mbp hello
check "flags add up, each Mac once, this Mac first" '(( st == 0 )) && [[ $out == "clip: copied 5 bytes here (desk)
clip: copied 5 bytes to mbp (me@lap-mac)
" ]] && lines=(${(f)"$(calls)"}) && (( $#lines == 3 )) &&
  [[ $lines[1] == "pbcopy here 0" && $lines[2] == "ssh "* && $lines[3] == "pbcopy lap-mac 0" ]]'
STUB_LOCAL_HOST=Lap-Mac clip hello
check "on the MacBook, the other Mac is the desk" '(( st == 0 )) && [[ $out == "clip: copied 5 bytes here (mbp)
clip: copied 5 bytes to desk (desk-mac)
" && $(clipboard desk-mac) == hello ]]'
STUB_LOCAL_HOST=lap-mac clip --mbp hello
check "LocalHostName matches in any case" '(( st == 0 )) && [[ $(calls) != *ssh* ]]'

# The text.
clip -- --all '  two  spaces ' -n
check "arguments are joined by spaces, as given, after --" '(( st == 0 )) &&
  [[ $(clipboard here) == "--all   two  spaces  -n" && $(clipboard lap-mac) == "--all   two  spaces  -n" ]]'
input $'from stdin\n'
clip
check "stdin drops the final newline a heredoc adds" '(( st == 0 )) && [[ $(clipboard here) == "from stdin" && $(clipboard lap-mac) == "from stdin" ]]'
input $'two\n\n'
clip
want=$'two\n'
check "and only one" 'slurp $STUB/clipboard.here && [[ $REPLY == $want ]]'
input "no newline"
clip
check "stdin without one is copied as is" '[[ $(clipboard here) == "no newline" ]]'
input "from stdin"
clip from args
check "arguments win over stdin" '[[ $(clipboard here) == "from args" ]]'
# Not ASCII, several lines, a tab, CRLF, quotes, backslashes and shell syntax, with a leading dash
# and no final newline. UTF-8 is spelled in bytes, so the test reads the same in any locale.
text=$'-Caf\xc3\xa9 na\xc3\xafve \xf0\x9f\x8c\x99 cr\xc3\xa8me br\xc3\xbbl\xc3\xa9e\n'
text+=$'\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e \xd7\xa9\xd7\x9c\xd7\x95\xd7\x9d e\xcc\x81 \xf0\x9f\x91\x8d\xf0\x9f\x8f\xbd\n'
text+=$'\tit\'s "quoted" \\back\\slash $(echo no) `echo no` ${HOME} *.txt ~ ; | & > <\r\n'
text+=$'\n  last line, spaced  '
input $text
clip
check "text that is not ASCII, on many lines, arrives byte for byte here" '(( st == 0 )) && slurp $STUB/clipboard.here && [[ $REPLY == $text ]]'
check "and on the MacBook" 'slurp $STUB/clipboard.lap-mac && [[ $REPLY == $text ]]'
check "the count is of bytes" '[[ $out == *"copied $#text bytes here"* ]]'
check "the text is on no command line" '[[ $(calls) != *Caf* && $(calls) != *quoted* ]]'
input $text$'\n'
clip
check "and from a heredoc too" 'slurp $STUB/clipboard.lap-mac && [[ $REPLY == $text ]]'
clip -- $text
check "and from an argument" 'slurp $STUB/clipboard.here && [[ $REPLY == $text ]]'
input ""

# Nothing to copy.
clip
check "empty stdin copies nothing" '(( st == 2 )) && [[ $err == *"nothing to copy"* && -z $(calls) ]]'
input $'\n'
clip
check "a newline alone is nothing" '(( st == 2 )) && [[ $err == *"nothing to copy"* && -z $(calls) ]]'
input ""
clip ""
check "an empty argument is nothing" '(( st == 2 )) && [[ $err == *"nothing to copy"* && -z $(calls) ]]'

# The 1 MB limit.
integer mb=$(( 1 << 20 ))
input ${(l:mb::x:)}
clip
check "exactly 1 MB is copied to both" '(( st == 0 )) && [[ $out == *"copied $mb bytes here"* && $out == *"copied $mb bytes to mbp"* ]] &&
  slurp $STUB/clipboard.lap-mac && (( $#REPLY == mb ))'
input ${(l:mb::x:)}$'\n'
clip
check "and 1 MB with a heredoc newline" '(( st == 0 )) && [[ $out == *"copied $mb bytes here"* ]]'
input ${(l:mb+1::x:)}
clip
check "one byte more is refused, copying nothing" '(( st == 2 )) && [[ $err == "clip: the text is over 1 MB, the most clip copies, so nothing was copied
" && -z $(calls) && -z $out ]]'
input ${(l:3*mb::x:)}
clip
check "and so is much more" '(( st == 2 )) && [[ $err == *"over 1 MB"* && -z $(calls) ]]'
input ""

# A Mac that is down or hangs, and pbcopy failing.
STUB_DOWN=lap-mac clip hello
check "a Mac that is down: the rest is copied, and its line says why" '(( st == 0 )) && [[ $(clipboard here) == hello &&
  $out == "clip: copied 5 bytes here (desk)
" && $err == "clip: could not copy to mbp (me@lap-mac): ssh: connect to host lap-mac port 22: Operation timed out
" ]]'
input ${(l:mb::x:)}
STUB_DOWN=lap-mac clip
check "a Mac that is down before reading 1 MB gets the one line" '(( st == 0 )) && [[ $err == "clip: could not copy to mbp (me@lap-mac): ssh: connect to host lap-mac port 22: Operation timed out
" ]]'
input ""
STUB_DOWN=lap-mac clip --mbp hello
check "fails when the only Mac asked for is down" '(( st == 1 )) && [[ $err == *"could not copy to mbp"* ]]'
STUB_PBCOPY_FAIL=here clip hello
check "pbcopy failing here: the MacBook still gets it" '(( st == 0 )) && [[ $(clipboard lap-mac) == hello &&
  $err == "clip: could not copy here (desk): pbcopy: could not write to the pasteboard
" ]]'
STUB_PBCOPY_FAIL=here STUB_DOWN=lap-mac clip hello
check "fails when every target fails, with a line for each" '(( st == 1 )) && [[ -z $out && ${#${(f)err}} == 2 ]]'
STUB_NOPBCOPY=lap-mac clip --mbp hello
check "a Mac without pbcopy fails, saying so" '(( st == 1 )) && [[ $err == "clip: could not copy to mbp (me@lap-mac): "*pbcopy* ]]'
typeset -F started=$EPOCHREALTIME
CLIP_TIMEOUT=1 STUB_HANG=lap-mac clip hello
typeset -F took=$(( EPOCHREALTIME - started ))
check "a Mac that hangs is given up on after CLIP_TIMEOUT" '(( st == 0 && took < 5 )) && [[ $(clipboard here) == hello &&
  $err == "clip: could not copy to mbp (me@lap-mac): no answer in 1 s
" && $(calls) == *"ConnectTimeout=1 "* ]]'
CLIP_TIMEOUT=soon clip hello
check "CLIP_TIMEOUT is whole seconds" '(( st == 2 )) && [[ $err == *CLIP_TIMEOUT* && -z $(calls) ]]'
run_path=$tmp/empty clip hello
check "with nothing on PATH (no scutil, jq or pbcopy), it fails, saying why" '(( st == 1 )) && [[ -z $out &&
  $err == "clip: could not copy here ("*"): no pbcopy on PATH
clip: only this Mac: clip in local/config.json: could not read it: "*jq* ]]'

# --check touches no clipboard.
clip --check
check "--check says both are ready" '(( st == 0 )) && [[ $out == "clip: here (desk): ready (pbcopy is $tmp/bin/pbcopy)
clip: mbp (me@lap-mac): ready (pbcopy is $tmp/remote/pbcopy there)
" && -z $err ]]'
check "--check runs no pbcopy, only command -v over ssh, with no stdin" '[[ $(calls) != *pbcopy\ here* && $(calls) != *pbcopy\ lap-mac* &&
  $(calls) == *" -- me@lap-mac command -v pbcopy"* && ! -n $(none) ]]'
input "secret"
clip --check
check "--check never reads stdin into a clipboard" '(( st == 0 )) && [[ ! -n $(none) ]]'
input ""
STUB_DOWN=lap-mac clip --check
check "--check names a Mac that is down" '(( st == 0 )) && [[ $err == "clip: mbp (me@lap-mac): ssh failed: ssh: connect to host lap-mac port 22: Operation timed out
" ]]'
STUB_NOPBCOPY=lap-mac clip --check --mbp
check "--check names a Mac without pbcopy, and fails when it was the only one" '(( st == 1 )) && [[ $err == "clip: mbp (me@lap-mac): reached, but it has no pbcopy
" ]]'
CLIP_TIMEOUT=1 STUB_HANG=lap-mac clip --check --mbp
check "--check gives up on a Mac that hangs" '(( st == 1 )) && [[ $err == "clip: mbp (me@lap-mac): no answer in 1 s
" ]]'
run_path=$tmp/nopbcopy STUB_DOWN=lap-mac clip --check
check "--check fails when nothing is ready" '(( st == 1 )) && [[ $err == "clip: here (desk): no pbcopy on PATH
clip: mbp (me@lap-mac): ssh failed: "* ]]'
clip --check hello
check "--check takes no text" '(( st == 2 )) && [[ $err == *"takes no text"* && -z $(calls) ]]'

# Usage.
clip --nope hello
check "an unknown Mac is a usage error naming the flags" '(( st == 2 )) && [[ $err == "clip: no Mac named nope
usage: clip [--here|--desk|--mbp|--all] [--] [text...]"* && -z $(calls) ]]'
clip -x hello
check "an unknown option too" '(( st == 2 )) && [[ $err == *"unknown option -x"* && -z $(calls) ]]'
clip --help
check "--help shows the usage" '(( st == 2 )) && [[ $err == *"usage: clip"* && -z $(calls) ]]'

# The config.
config '{"git": null}'
clip hello
check "with no Macs in the config, this Mac only, and it says so" '(( st == 0 )) && [[ $out == "clip: copied 5 bytes here (Desk-Mac)
" && $err == "clip: only this Mac: no other Macs in clip in local/config.json
" && $(calls) != *ssh* ]]'
clip --check
check "--check says so too" '(( st == 0 )) && [[ $err == *"no other Macs in clip"* ]]'
clip --mbp hello
check "a Mac the config does not have is a usage error" '(( st == 2 )) && [[ $err == "clip: no Mac named mbp
usage: clip [--here|--all]"* ]]'
bad() { # what, config, the problem clip names
  problem=$3
  config $2
  clip hello
  check "a config with $1 is not used, and the line says why" '(( st == 0 )) && [[ $(calls) != *ssh* &&
    $err == "clip: only this Mac: clip in local/config.json: $problem
" ]]'
}
bad "clip not a list" '{"clip": {"mbp": "lap-mac"}}' "it is not a list"
bad "an unknown key" '{"clip": [{"name": "mbp", "host": "Lap-Mac", "ssh": "lap-mac", "user": "me"}]}' "unknown key user"
bad "a name that is not a flag" '{"clip": [{"name": "My Mac", "host": "Lap-Mac", "ssh": "lap-mac"}]}' \
  "each Mac needs a name (lowercase letters, digits and -), its LocalHostName (host) and its ssh host (ssh)"
bad "an ssh host that is an option" '{"clip": [{"name": "mbp", "host": "Lap-Mac", "ssh": "-oProxyCommand=x"}]}' \
  "each Mac needs a name (lowercase letters, digits and -), its LocalHostName (host) and its ssh host (ssh)"
bad "a user that is an option" '{"clip": [{"name": "mbp", "host": "Lap-Mac", "ssh": "-oProxyCommand=x@lap-mac"}]}' \
  "each Mac needs a name (lowercase letters, digits and -), its LocalHostName (host) and its ssh host (ssh)"
bad "no host" '{"clip": [{"name": "mbp", "ssh": "lap-mac"}]}' \
  "each Mac needs a name (lowercase letters, digits and -), its LocalHostName (host) and its ssh host (ssh)"
bad "a name clip uses itself" '{"clip": [{"name": "all", "host": "Lap-Mac", "ssh": "lap-mac"}]}' \
  "here, all, check and help are flags of clip itself"
bad "two Macs of one name" '{"clip": [{"name": "mbp", "host": "Lap-Mac", "ssh": "lap-mac"}, {"name": "mbp", "host": "Desk-Mac", "ssh": "desk-mac"}]}' \
  "two Macs have the same name"
config '{"clip": ['
clip hello
check "a config that is not JSON is not used" '(( st == 0 )) && [[ $(clipboard here) == hello && $(calls) != *ssh* &&
  $err == "clip: only this Mac: clip in local/config.json: could not read it: "* ]]'
clip --here hello
check "and --here, which needs no config, does not mention it" '(( st == 0 )) && [[ -z $err ]]'
clip --mbp hello
check "and --mbp says why there is no such Mac" '(( st == 2 )) && [[ $err == "clip: no Mac named mbp (clip in local/config.json: could not read it: "* ]]'

(( fails == 0 ))
