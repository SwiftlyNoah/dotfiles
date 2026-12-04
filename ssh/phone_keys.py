"""sshd's AuthorizedKeysCommand for the shared accounts (`sharedAccounts` with `ssh` in local/config.json).

Such an account's SSH keys come only from the root-owned /etc/ssh/authorized_keys.d/<user>, so sshd never reads the
account's own ~/.ssh/authorized_keys. claude-pool pairs a phone by writing the phone's key there, in one fixed form: a
key that can only run claude-pool's `remote serve`. This command prints exactly those lines from that file, rebuilt
from their checked parts, and nothing else, so the account can let its paired phones in but can never give itself an
ordinary key, or a phone key with an option that widens it.

sshd runs it as `phone-keys <user> <uid>` (%u %U: the account's own name, however it was typed, and its uid) as an
unprivileged user of its own, and reads every line it prints as an authorized_keys line. A line is accepted only in
the form claude-pool writes (gateway/keys.py, key_line):

    restrict[,pty],command="<claude-pool> remote serve <key id>[ watch][ person=<p>]"[,from="<origin>"]
        ssh-ed25519 <key> noahs-pool:<device>

with option names in lower case, the key id that of the line's own key, <claude-pool> that account's own copy
(<home>/coding/claude-pool/claude-pool, which claude-setup clones), and <origin> one of claude-pool's ORIGINS. The
account owns the file, so everything in it is hostile: a symlink anywhere below the home, a file or folder someone
else may write, an oversized file or any line in another shape prints nothing for it. Problems go to syslog (auth),
since sshd sends the command's stderr to /dev/null, and to stderr for a run by hand.

configuration.nix installs it root-owned in /etc/ssh with the shared ssh accounts written in below, and runs it on
the store's python3 in isolated mode without site (-IS). Its tests are test_phone_keys.py, beside it.
"""

import base64
import binascii
import hashlib
import os
import pwd
import re
import shlex
import stat
import sys
import syslog

ACCOUNTS = frozenset()  # the shared ssh accounts: configuration.nix writes them in

# claude-pool's copy in a shared account, below its home: where claude-setup clones it (home/bin/claude-setup), and
# the path claude-pool resolves itself to (gateway/core.py, SELF).
POOL = "coding/claude-pool/claude-pool"
COMMENT = "noahs-pool:"
# claude-pool's from= values (gateway/keys.py, ORIGINS): only these, written exactly so, narrow a phone's key.
ORIGINS = frozenset({
    "100.64.0.0/10,fd7a:115c:a1e0::/48",
    "100.64.0.0/10,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,fc00::/7,fe80::/10",
})
MAX_BYTES = 256 * 1024
MAX_LINES = 2048

# The whole line, once it is known to be printable ASCII: the options (a space only inside double quotes), the key,
# and the pool's comment with a device name in the form claude-pool stores (gateway/phones.py, clean_device).
LINE = re.compile(r'(?P<options>[^ "]*(?:"[^"]*"[^ "]*)*) ssh-ed25519 (?P<blob>[A-Za-z0-9+/]{68}) '
                  + re.escape(COMMENT) + r"(?P<device>[A-Za-z0-9 ._'-]{0,40})")
# Options: lower-case names, each alone or with a double-quoted value that holds no quote or backslash.
OPTION = r'[a-z-]+(?:="[^"\\]*")?'
OPTIONS = re.compile(f"{OPTION}(?:,{OPTION})*")
NAMED = re.compile(r'([a-z-]+)(?:="([^"\\]*)")?')
ED25519 = b"\0\0\0\x0bssh-ed25519\0\0\0\x20"


class Rejected(Exception):
    """A line that is not a pool phone's line in the one accepted form."""


class Unusable(Exception):
    """A reason the account's file can't be trusted, or read, at all."""


def warn(message):
    syslog.openlog("phone-keys", syslog.LOG_PID, syslog.LOG_AUTH)
    syslog.syslog(syslog.LOG_WARNING, message)
    print(f"phone-keys: {message}", file=sys.stderr)


def check_line(raw, command):
    """The canonical form of an authorized_keys line (bytes, without its newline) that is a pool phone's line whose
    forced command runs `command` (the account's claude-pool, by absolute path); Rejected otherwise."""
    if not all(0x20 <= byte <= 0x7E for byte in raw):
        raise Rejected("a control or non-ASCII byte")
    found = LINE.fullmatch(raw.decode("ascii"))
    if not found:
        raise Rejected("not an ssh-ed25519 key with the pool's comment")
    options = found["options"]
    if not OPTIONS.fullmatch(options):
        raise Rejected("malformed options")
    named = [(m[1], m[2]) for m in NAMED.finditer(options)]
    if ",".join(name if value is None else f'{name}="{value}"' for name, value in named) != options:
        raise Rejected("malformed options")
    if named[0] != ("restrict", None):
        raise Rejected("restrict is not the first option")
    seen = {}
    for name, value in named:
        if name not in ("restrict", "pty", "command", "from"):
            raise Rejected(f"option {name} is not allowed")
        if name in seen:
            raise Rejected(f"option {name} is there twice")
        if (value is None) != (name in ("restrict", "pty")):
            raise Rejected(f"option {name} has the wrong form")
        seen[name] = value
    if "command" not in seen:
        raise Rejected("no forced command")
    origin = seen.get("from")
    if origin is not None and origin not in ORIGINS:
        raise Rejected("from= is not one of claude-pool's networks")
    blob = found["blob"]
    try:
        key = base64.b64decode(blob, validate=True)
    except (binascii.Error, ValueError):
        raise Rejected("the key is not base64") from None
    if len(key) != 51 or not key.startswith(ED25519):
        raise Rejected("the key is not an ssh-ed25519 public key")
    key_id = hashlib.sha256(key).hexdigest()
    serve = re.fullmatch(re.escape(command) + r" remote serve ([0-9a-f]{64})( watch)?( person=[a-z][a-z0-9_-]{0,31})?",
                         seen["command"])
    if not serve:
        raise Rejected("the forced command is not this account's claude-pool remote serve")
    if serve[1] != key_id:
        raise Rejected("the forced command names another key")
    forced = f"{command} remote serve {key_id}{serve[2] or ''}{serve[3] or ''}"
    out = ["restrict", *(["pty"] if "pty" in seen else []), f'command="{forced}"',
           *([f'from="{origin}"'] if origin is not None else [])]
    return f"{','.join(out)} ssh-ed25519 {base64.b64encode(key).decode()} {COMMENT}{found['device']}"


SEARCH = getattr(os, "O_SEARCH", os.O_RDONLY) | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC


def trusted(fd, uid, what, kind):
    """Checks an open file or folder the way sshd's StrictModes would: of the kind expected, owned by the account (or
    root), and not writable by its group or anyone else; a file with no other name (hard link) either."""
    st = os.fstat(fd)
    if stat.S_IFMT(st.st_mode) != kind:
        raise Unusable(f"{what} is not a {'folder' if kind == stat.S_IFDIR else 'regular file'}")
    if st.st_uid not in (uid, 0):
        raise Unusable(f"{what} is owned by uid {st.st_uid}")
    if st.st_mode & 0o022:
        raise Unusable(f"{what} is writable by its group or others")
    if kind == stat.S_IFREG and st.st_nlink != 1:
        raise Unusable(f"{what} has more than one name")


def read_lines(home, uid):
    """The lines of <home>/.ssh/authorized_keys (bytes, newlines cut), opened without following a symlink below the
    home, after `trusted` checks of the home, ~/.ssh and the file; [] when ~/.ssh or the file is not there. Unusable for
    anything else."""
    opened = []

    def step(name, flags, at, what):
        try:
            fd = os.open(name, flags, dir_fd=at)
        except FileNotFoundError:
            return None
        except OSError as error:
            raise Unusable(f"cannot open {what}: {error.strerror}") from None
        opened.append(fd)
        return fd

    try:
        try:
            top = os.open(home, SEARCH)
        except OSError as error:
            raise Unusable(f"cannot open the home folder: {error.strerror}") from None
        opened.append(top)
        trusted(top, uid, "the home folder", stat.S_IFDIR)
        ssh = step(".ssh", SEARCH, top, "~/.ssh")
        if ssh is None:
            return []
        trusted(ssh, uid, "~/.ssh", stat.S_IFDIR)
        keys = step("authorized_keys", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, ssh,
                    "~/.ssh/authorized_keys")
        if keys is None:
            return []
        trusted(keys, uid, "~/.ssh/authorized_keys", stat.S_IFREG)
        data = b""
        while len(data) <= MAX_BYTES:
            chunk = os.read(keys, MAX_BYTES + 1 - len(data))
            if not chunk:
                break
            data += chunk
        if len(data) > MAX_BYTES:
            raise Unusable(f"~/.ssh/authorized_keys is over {MAX_BYTES} bytes")
    finally:
        for fd in opened:
            os.close(fd)
    lines = data.split(b"\n")
    if lines[-1] == b"":
        lines.pop()
    if len(lines) > MAX_LINES:
        raise Unusable(f"~/.ssh/authorized_keys has over {MAX_LINES} lines")
    return lines


def phone_keys(argv, accounts, lookup):
    """The lines to print for sshd's arguments (user, uid), for the accounts given, finding an account with `lookup`
    (pwd.getpwnam). [] for an account not listed, None when something is wrong (said with warn)."""
    if len(argv) != 2:
        warn(f"expects a user and a uid, got {len(argv)} arguments")
        return None
    user, uid = argv
    if user not in accounts:
        return []
    try:
        account = lookup(user)
    except KeyError:
        warn(f"{user}: no such account")
        return None
    # sshd passes the account's own name and uid (%u %U, from its passwd entry): both must be the listed account's.
    if (account.pw_name != user or not re.fullmatch("[0-9]{1,10}", uid) or account.pw_uid != int(uid)
            or account.pw_uid == 0):
        warn(f"{user}: the account found is not uid {uid}")
        return None
    home = account.pw_dir
    if not home.startswith("/") or os.path.normpath(home) != home or home == "/":
        warn(f"{user}: unusable home folder")
        return None
    command = f"{home}/{POOL}"
    # sshd runs the forced command through the login shell; claude-pool quotes the path for it (shlex.quote), and a
    # path that needs quoting is one this check would have to unquote. None does here; such a home gets no phone.
    if shlex.quote(command) != command:
        warn(f"{user}: {command} needs shell quoting, so no phone key is accepted")
        return None
    try:
        lines = read_lines(home, account.pw_uid)
    except Unusable as problem:
        warn(f"{user}: {problem}")
        return None
    out = []
    for number, raw in enumerate(lines, 1):
        try:
            out.append(check_line(raw, command))
        except Rejected as problem:
            # Only a line that means to be a phone's is worth a word; any other line is simply not for sshd here.
            if COMMENT.encode() in raw:
                warn(f"{user}: ~/.ssh/authorized_keys line {number} is not used: {problem}")
    return out


def main():
    lines = phone_keys(sys.argv[1:], ACCOUNTS, pwd.getpwnam)
    if lines:
        sys.stdout.write("".join(line + "\n" for line in lines))
    return 0 if lines is not None else 1


if __name__ == "__main__":
    sys.exit(main())
