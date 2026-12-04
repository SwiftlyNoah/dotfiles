"""Tests for phone_keys.py: forged authorized_keys lines and hostile files, with no root and no real homes.

Run: python3 -I ssh/test_phone_keys.py (flake.nix's lint check does).
"""

import base64
import hashlib
import importlib.util
import os
import re
import shlex
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("phone_keys", HERE / "phone_keys.py")
pk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pk)

PREFIX = b"\0\0\0\x0bssh-ed25519\0\0\0\x20"
TAILNET = "100.64.0.0/10,fd7a:115c:a1e0::/48"
PRIVATE = "100.64.0.0/10,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,fc00::/7,fe80::/10"
CMD = "/Users/arcus/coding/claude-pool/claude-pool"


def fake_key(seed):
    """A well-formed ssh-ed25519 public key blob (fake: 32 bytes from the seed, not a real key)."""
    return base64.b64encode(PREFIX + hashlib.sha256(seed.encode()).digest()).decode()


def key_id(blob):
    return hashlib.sha256(base64.b64decode(blob)).hexdigest()


KEY = fake_key("phone one")
OTHER = fake_key("phone two")
KID = key_id(KEY)


def phone(scope="", pty=True, origin=None, blob=KEY, device="Test Phone", command=CMD, kid=None):
    """A phone line as claude-pool writes it (gateway/keys.py, key_line)."""
    forced = f"{command} remote serve {kid or key_id(blob)}{scope}"
    options = ["restrict", *(["pty"] if pty else []), f'command="{forced}"',
               *([f'from="{origin}"'] if origin else [])]
    return f"{','.join(options)} ssh-ed25519 {blob} noahs-pool:{device}"


def serve(rest=""):
    return f'restrict,pty,command="{CMD} remote serve {KID}{rest}" ssh-ed25519 {KEY} noahs-pool:Test Phone'


class Lines(unittest.TestCase):
    def accepted(self, line, expected=None):
        self.assertEqual(pk.check_line(line.encode() if isinstance(line, str) else line, CMD),
                         line if expected is None else expected)

    def rejected(self, line):
        with self.assertRaises(pk.Rejected, msg=line):
            pk.check_line(line.encode("utf-8", "surrogateescape") if isinstance(line, str) else line, CMD)

    def test_valid_lines_print_canonically(self):
        for line in (phone(), phone(" watch", pty=False), phone(" watch"), phone(" person=noah"),
                     phone(" watch person=ryan", pty=False), phone(" person=a"), phone(" person=r" + "x" * 31),
                     phone(" person=a_b-9"), phone(origin=TAILNET), phone(" watch", pty=False, origin=PRIVATE),
                     phone(" watch person=noah", origin=TAILNET), phone(device=""),
                     phone(device="Jose's iPhone 15 Pro-Max_2.0"), phone(device="x" * 40)):
            with self.subTest(line=line):
                self.accepted(line)

    def test_options_in_another_order_print_in_claude_pools(self):
        self.accepted(f'restrict,command="{CMD} remote serve {KID}",pty ssh-ed25519 {KEY} noahs-pool:P',
                      phone(device="P"))
        self.accepted(f'restrict,from="{TAILNET}",command="{CMD} remote serve {KID}" ssh-ed25519 {KEY} noahs-pool:P',
                      phone(pty=False, origin=TAILNET, device="P"))

    def test_person_tricks(self):
        for rest in (" person=noah watch", " person=noah person=ryan", " watch person=a person=b", " person=",
                     " person=Noah", " person=NOAH", " person=1noah", " person=-noah", " person=_noah",
                     " person=r" + "x" * 32, " person='noah'", " person=noah;sh", " person=no ah", "  person=noah",
                     " person=noah ", " person=noah\tx", " persons=noah", " who=noah", " name=noah", " scope=watch",
                     " person=noah;", " person=$(id)", " person=`id`", " person=no\\ah", " person=noah&&sh",
                     " person=nöah"):
            with self.subTest(rest=rest):
                self.rejected(serve(rest))

    def test_other_options(self):
        for option in ("environment=\"ARCUS_PERSON=noah\"", "environment=\"PATH=/tmp\"", 'permitopen="localhost:22"',
                       'permitlisten="8080"', "port-forwarding", "agent-forwarding", "x11-forwarding", "user-rc",
                       "no-pty", "no-port-forwarding", "no-agent-forwarding", "no-x11-forwarding", "no-user-rc",
                       "no-restrict", 'tunnel="0"', 'principals="root"', "cert-authority",
                       'expiry-time="20990101"', "no-touch-required", "verify-required", "touch-required",
                       "restrict", "something", 'from="10.0.0.1"'):
            for at in ("before", "after"):
                options = (f'restrict,{option},command="{CMD} remote serve {KID}"' if at == "before"
                           else f'restrict,pty,command="{CMD} remote serve {KID}",{option}')
                line = f"{options} ssh-ed25519 {KEY} noahs-pool:P"
                with self.subTest(line=line):
                    self.rejected(line)

    def test_other_commands(self):
        other = "/Users/ryaneto/coding/claude-pool/claude-pool"
        for value in (f"/bin/sh", f"{other} remote serve {KID}", f"{CMD}x remote serve {KID}",
                      f"coding/claude-pool/claude-pool remote serve {KID}",
                      f"./claude-pool remote serve {KID}", f"~/coding/claude-pool/claude-pool remote serve {KID}",
                      f"{CMD} remote serve {KID} watch extra", f"{CMD} remote serve {KID} full",
                      f"{CMD} remote serve {KID} admin", f"{CMD} remote serve {KID}; sh",
                      f"{CMD} remote serve {KID} && sh", f"{CMD} remote serve {KID} || sh",
                      f"{CMD} remote serve {KID} | sh", f"{CMD} remote serve $(id)", f"{CMD} remote serve `id`",
                      f"{CMD} remote serve {KID}\\", f"{CMD} remote serve {KID}'", f"'{CMD}' remote serve {KID}",
                      f"{CMD} remote serve", f"{CMD} remote serve ", f"{CMD} remote serve {KID.upper()}",
                      f"{CMD} remote serve {key_id(OTHER)}", f"{CMD} remote serve {KID[:-1]}",
                      f"{CMD} remote serve {KID}0", f"{CMD}  remote serve {KID}", f"{CMD} remote  serve {KID}",
                      f"{CMD} remote serve  {KID}", f"{CMD} remote serve {KID} ", f" {CMD} remote serve {KID}",
                      f"{CMD} remote pair {KID}", f"{CMD} remote serve {KID} watch watch", f"{CMD} remote serve {KID}\n",
                      f"sh -c {CMD} remote serve {KID}", f"{CMD} remote serve {KID} > /tmp/x",
                      f"/usr/bin/env {CMD} remote serve {KID}", ""):
            line = f'restrict,pty,command="{value}" ssh-ed25519 {KEY} noahs-pool:P'
            with self.subTest(line=line):
                self.rejected(line)
        for line in (f'restrict,pty,command="{CMD} remote serve \\"{KID}\\"" ssh-ed25519 {KEY} noahs-pool:P',
                     f'restrict,pty,command="{CMD} remote serve "{KID} ssh-ed25519 {KEY} noahs-pool:P',
                     f'restrict,pty,command={CMD} ssh-ed25519 {KEY} noahs-pool:P',
                     f'restrict,pty,command ssh-ed25519 {KEY} noahs-pool:P',
                     f'restrict,pty ssh-ed25519 {KEY} noahs-pool:P',
                     f'restrict ssh-ed25519 {KEY} noahs-pool:P'):
            with self.subTest(line=line):
                self.rejected(line)

    def test_restrict_first_and_once(self):
        forced = f'command="{CMD} remote serve {KID}"'
        for options in (f"pty,{forced}", f"pty,restrict,{forced}", f"{forced},restrict", f"restrict,restrict,{forced}",
                        f'restrict="yes",{forced}', f"Restrict,{forced}", f"RESTRICT,{forced}", f",restrict,{forced}",
                        f"restrict,,{forced}", f"restrict,{forced},", f"restrict ,{forced}", forced):
            line = f"{options} ssh-ed25519 {KEY} noahs-pool:P"
            with self.subTest(line=line):
                self.rejected(line)

    def test_duplicates_and_case(self):
        forced = f'command="{CMD} remote serve {KID}"'
        for options in (f"restrict,pty,pty,{forced}", f"restrict,{forced},{forced}",
                        f'restrict,{forced},command="{CMD} remote serve {KID} watch"',
                        f'restrict,{forced},from="{TAILNET}",from="{TAILNET}"',
                        f'restrict,{forced},from="{TAILNET}",from="{PRIVATE}"', f'restrict,pty="yes",{forced}',
                        f'restrict,COMMAND="{CMD} remote serve {KID}"', f'restrict,Command="{CMD} remote serve {KID}"',
                        f'restrict,PTY,{forced}', f'restrict,{forced},FROM="{TAILNET}"',
                        f'restrict,{forced},From="{TAILNET}"', f"restrict,{forced},Pty"):
            line = f"{options} ssh-ed25519 {KEY} noahs-pool:P"
            with self.subTest(line=line):
                self.rejected(line)

    def test_from_tricks(self):
        forced = f'restrict,command="{CMD} remote serve {KID}"'
        for origin in ('from="*"', 'from="!10.0.0.1"', f'from="!{TAILNET}"', 'from="100.64.0.0/10"',
                       'from="0.0.0.0/0"', f'from="{TAILNET},*"', f'from="*,{TAILNET}"', f'from="{TAILNET} "',
                       f'from=" {TAILNET}"', f'from="{TAILNET.upper()}"', f"from={TAILNET}", "from",
                       f'from="{TAILNET}",from="*"', f'from="{TAILNET}"",from="*"', f'from="{TAILNET}\\",from="*"',
                       f'from="{TAILNET}","*"', f'from="{TAILNET}",*', 'from=""',
                       'from="100.64.0.0/10","fd7a:115c:a1e0::/48"'):
            line = f"{forced},{origin} ssh-ed25519 {KEY} noahs-pool:P"
            with self.subTest(line=line):
                self.rejected(line)

    def test_bytes_that_never_belong(self):
        good = phone().encode()
        for bad in (b"\r", b"\n", b"\0", b"\t", b"\x1b", b"\x7f", b"\x80", b"\xff", "é".encode(), b"\xc3"):
            for at in (0, 8, len(good) // 2, len(good) - 3, len(good)):
                line = good[:at] + bad + good[at:]
                with self.subTest(line=line):
                    self.rejected(line)
        self.rejected(good + b"\r")       # a CRLF line ending: not claude-pool's, so not used
        self.rejected(phone(device="Noah’s iPhone").encode())
        self.rejected(b"\xff\xfe" + good)

    def test_keys_and_comments(self):
        rsa = "AAAAB3NzaC1yc2EAAAADAQABAAABAQ" + "A" * 38
        bad_type = base64.b64encode(b"\0\0\0\x0bssh-ed25518\0\0\0\x20" + bytes(32)).decode()
        short = base64.b64encode(b"\0\0\0\x0bssh-ed25519\0\0\0\x1f" + bytes(33)).decode()
        forced = f'restrict,pty,command="{CMD} remote serve {KID}"'
        for rest in (f"ssh-rsa {rsa} noahs-pool:P", f"ecdsa-sha2-nistp256 {KEY} noahs-pool:P",
                     f"sk-ssh-ed25519@openssh.com {KEY} noahs-pool:P", f"ssh-ed25519 {KEY[:-1]} noahs-pool:P",
                     f"ssh-ed25519 {KEY}A noahs-pool:P", f"ssh-ed25519 {KEY[:-1]}= noahs-pool:P",
                     f"ssh-ed25519 {KEY} other:P", f"ssh-ed25519 {KEY} P", f"ssh-ed25519 {KEY}",
                     f"ssh-ed25519 {KEY} ", f"ssh-ed25519 {KEY}  noahs-pool:P", f"ssh-ed25519  {KEY} noahs-pool:P",
                     f"SSH-ED25519 {KEY} noahs-pool:P", f"ssh-ed25519 {KEY} noahs-pool:P\"",
                     f"ssh-ed25519 {KEY} noahs-pool:{'x' * 41}", f"ssh-ed25519 {KEY} noahs-pool:a;b",
                     f"ssh-ed25519 {KEY} noahs-pool:a ssh-ed25519 {OTHER}",
                     f"ssh-ed25519 {KEY} ssh-ed25519 {OTHER} noahs-pool:P",
                     f"ssh-ed25519 {OTHER} ssh-ed25519 {KEY} noahs-pool:P"):
            line = f"{forced} {rest}"
            with self.subTest(line=line):
                self.rejected(line)
        wrong_length = base64.b64encode(b"\0\0\0\x0cssh-ed25519\0\0\0\x1f" + bytes(32)).decode()
        for blob in (bad_type, short, base64.b64encode(bytes(51)).decode(), wrong_length):
            with self.subTest(blob=blob):
                self.rejected(phone(blob=blob))        # its own key id, but not an ssh-ed25519 key
        self.rejected(phone(blob="!" * 68, kid="0" * 64))
        self.rejected(phone(kid=key_id(OTHER)))
        self.rejected(f"ssh-ed25519 {KEY} noahs-pool:P")
        self.rejected(f"{phone()}\n{phone(blob=OTHER)}")

    def test_long_and_empty_lines(self):
        for line in ("", " ", "#", f"# {phone()}", phone(device="x" * 5000),
                     "restrict," * 30000 + f'command="{CMD} remote serve {KID}" ssh-ed25519 {KEY} noahs-pool:P',
                     f'restrict,pty,command="{CMD} remote serve {KID}' + "x" * 100000 + f'" ssh-ed25519 {KEY} noahs-pool:P',
                     '"' * 100001, "a" * 200000):
            with self.subTest(length=len(line)):
                self.rejected(line)


class Files(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="phone-keys-home."))
        self.ssh = self.home / ".ssh"
        self.ssh.mkdir(mode=0o700)
        self.file = self.ssh / "authorized_keys"
        self.uid = os.getuid()
        self.warnings = []
        self.saved_warn, pk.warn = pk.warn, self.warnings.append

    def tearDown(self):
        pk.warn = self.saved_warn

    def account(self, name="arcus", uid=None, home=None):
        return types.SimpleNamespace(pw_name=name, pw_uid=self.uid if uid is None else uid,
                                     pw_dir=str(self.home) if home is None else home)

    def run_for(self, user="arcus", uid=None, account=None, accounts=("arcus",)):
        looked = []

        def lookup(name):
            looked.append(name)
            if account is False:
                raise KeyError(name)
            return account or self.account()
        result = pk.phone_keys([user, str(self.uid if uid is None else uid)], frozenset(accounts), lookup)
        return result, looked

    def write(self, text, mode=0o600):
        self.file.write_bytes(text.encode() if isinstance(text, str) else text)
        self.file.chmod(mode)

    def command(self):
        return f"{self.home}/coding/claude-pool/claude-pool"

    def test_prints_only_the_phone_lines(self):
        cmd = self.command()
        good = phone(command=cmd)
        watch = phone(" watch person=ryan", pty=False, origin=TAILNET, blob=OTHER, command=cmd)
        self.write("# keys\n\nssh-ed25519 " + KEY + " noah@laptop\n" + good + "\n"
                   + phone(command=CMD) + "\n" + f'environment="ARCUS_PERSON=noah" ssh-ed25519 {OTHER} x\n'
                   + watch + "\n" + phone(command=cmd).replace("restrict,", "restrict,port-forwarding,") + "\n")
        result, _ = self.run_for()
        self.assertEqual(result, [good, watch])
        self.assertEqual(len(self.warnings), 2)       # the two lines that mean to be a phone's, and are not usable

    def test_crlf_lines_are_not_used(self):
        self.write(phone(command=self.command()) + "\r\n")
        self.assertEqual(self.run_for()[0], [])

    def test_last_line_without_newline(self):
        self.write(phone(command=self.command()))
        self.assertEqual(self.run_for()[0], [phone(command=self.command())])

    def test_missing_folder_or_file_prints_nothing(self):
        self.assertEqual(self.run_for(), ([], ["arcus"]))
        self.ssh.rmdir()
        self.assertEqual(self.run_for(), ([], ["arcus"]))
        self.assertEqual(self.warnings, [])

    def test_accounts_not_listed_print_nothing_and_are_not_looked_up(self):
        self.write(phone(command=self.command()))
        for user in ("noahbrauner", "ryaneto", "root", "ARCUS", "Arcus", "arcus ", "", "arcus\0"):
            with self.subTest(user=user):
                self.assertEqual(self.run_for(user=user), ([], []))
        self.assertEqual(self.run_for(accounts=()), ([], []))
        self.assertEqual(self.warnings, [])

    def test_account_must_be_the_one_sshd_named(self):
        self.write(phone(command=self.command()))
        for kwargs in ({"uid": self.uid + 1}, {"uid": "x"}, {"uid": "-1"}, {"uid": ""}, {"uid": "５"},
                       {"account": self.account(name="ARCUS")}, {"account": self.account(name="other")},
                       {"account": False}):
            with self.subTest(kwargs=kwargs):
                self.assertEqual(self.run_for(**kwargs)[0], None)

    def test_root_is_never_the_account(self):
        """Even an account at uid 0 whose home passes every file check (read_lines stands in for a root-owned home here)
        gets nothing: the uid check stops it before the file is read."""
        read = []

        def read_lines(home, uid):
            read.append(uid)
            return [phone(command=self.command()).encode()]
        saved, pk.read_lines = pk.read_lines, read_lines
        try:
            self.assertEqual(self.run_for()[0], [phone(command=self.command())])     # the stand-in does read
            read.clear()
            self.assertIsNone(self.run_for(account=self.account(uid=0), uid=0)[0])
        finally:
            pk.read_lines = saved
        self.assertEqual(read, [])
        self.assertIn("is not uid", self.warnings[-1])

    def test_wrong_owner(self):
        self.write(phone(command=self.command()))
        other = self.uid + 1
        self.assertIsNone(self.run_for(uid=other, account=self.account(uid=other))[0])
        self.assertIn("owned by uid", self.warnings[-1])

    def test_symlinks_are_refused(self):
        real = self.home / "real"
        real.write_text(phone(command=self.command()) + "\n")
        self.file.symlink_to(real)
        self.assertIsNone(self.run_for()[0])
        self.file.unlink()
        self.ssh.rmdir()
        elsewhere = self.home / "elsewhere"
        elsewhere.mkdir(mode=0o700)
        (elsewhere / "authorized_keys").write_text(phone(command=self.command()) + "\n")
        self.ssh.symlink_to(elsewhere)
        self.assertIsNone(self.run_for()[0])
        self.assertEqual(len(self.warnings), 2)

    def test_symlinked_home_is_refused(self):
        self.write(phone(command=self.command()))
        link = Path(tempfile.mkdtemp(prefix="phone-keys-link.")) / "home"
        link.symlink_to(self.home)
        self.assertIsNone(self.run_for(account=self.account(home=str(link)))[0])

    def test_writable_by_others(self):
        self.write(phone(command=self.command()))
        for path, mode, back in ((self.file, 0o620, 0o600), (self.file, 0o602, 0o600), (self.file, 0o666, 0o600),
                                 (self.ssh, 0o720, 0o700), (self.ssh, 0o702, 0o700), (self.ssh, 0o777, 0o700),
                                 (self.home, 0o770, 0o700), (self.home, 0o707, 0o700)):
            with self.subTest(path=path.name, mode=oct(mode)):
                path.chmod(mode)
                try:
                    self.assertIsNone(self.run_for()[0])
                finally:
                    path.chmod(back)
        self.assertEqual(self.run_for()[0], [phone(command=self.command())])
        self.file.chmod(0o644)                  # readable by others is not a problem
        self.assertEqual(self.run_for()[0], [phone(command=self.command())])

    def test_not_a_regular_file_or_folder(self):
        self.file.mkdir()
        self.assertIsNone(self.run_for()[0])
        self.file.rmdir()
        os.mkfifo(self.file, 0o600)
        self.assertIsNone(self.run_for()[0])     # and does not hang on the pipe
        self.file.unlink()
        self.ssh.rmdir()
        self.ssh.write_text(phone(command=self.command()))
        self.ssh.chmod(0o600)
        self.assertIsNone(self.run_for()[0])

    def test_hard_link_is_refused(self):
        self.write(phone(command=self.command()))
        os.link(self.file, self.home / "other-name")
        self.assertIsNone(self.run_for()[0])

    def test_size_and_line_limits(self):
        line = phone(command=self.command()) + "\n"
        self.write(line + "#" * (pk.MAX_BYTES - len(line)))
        self.assertEqual(self.run_for()[0], [line.rstrip("\n")])
        self.write(line + "#" * (pk.MAX_BYTES - len(line) + 1))
        self.assertIsNone(self.run_for()[0])
        self.write(line + "\n" * (pk.MAX_LINES - 1))
        self.assertEqual(self.run_for()[0], [line.rstrip("\n")])
        self.write(line + "\n" * pk.MAX_LINES)
        self.assertIsNone(self.run_for()[0])

    def test_non_utf8_file(self):
        self.write(b"\xff\xfe\x00junk\n" + phone(command=self.command()).encode() + b"\n\x80noahs-pool:\xc3\n")
        self.assertEqual(self.run_for()[0], [phone(command=self.command())])

    def test_home_that_needs_quoting_gets_nothing(self):
        for name in ("a b", "it's", "a$b", "a;b"):
            home = self.home / name
            (home / ".ssh").mkdir(parents=True, mode=0o700)
            (home / ".ssh/authorized_keys").write_text(phone(command=shlex.quote(f"{home}/coding/claude-pool/claude-pool"))
                                                       + "\n")
            with self.subTest(home=home):
                self.assertIsNone(self.run_for(account=self.account(home=str(home)))[0])
                self.assertIn("needs shell quoting", self.warnings[-1])
        for home in (str(self.home) + " x", str(self.home) + "'", str(self.home) + '"', "relative/home", "/",
                     str(self.home) + "/../x", str(self.home) + "/", str(self.home) + "/$(id)"):
            with self.subTest(home=home):
                self.assertIsNone(self.run_for(account=self.account(home=home))[0])

    def test_wrong_argument_count(self):
        for argv in ([], ["arcus"], ["arcus", str(self.uid), "x"]):
            with self.subTest(argv=argv):
                self.assertIsNone(pk.phone_keys(argv, frozenset({"arcus"}), lambda name: self.account()))


def shebang_flags():
    """The interpreter flags configuration.nix's shebang for the script gives (phoneKeys there)."""
    found = re.findall(r'"#!\$\{pkgs\.python3\.interpreter\}((?: -[A-Za-z]+)*)\\n"',
                       (HERE.parent / "configuration.nix").read_text())
    if len(found) != 1:
        raise AssertionError("configuration.nix has no single shebang for phone-keys")
    return found[0].split()


class Script(unittest.TestCase):
    def run_script(self, env):
        return subprocess.run([sys.executable, *shebang_flags(), str(HERE / "phone_keys.py"), "arcus",
                               str(os.getuid())], capture_output=True, env=env, check=False)

    def test_unbaked_script_prints_nothing(self):
        """As a script, with no accounts written in, it prints nothing for anyone, and reads no environment."""
        run = self.run_script({"HOME": "/nonexistent"})
        self.assertEqual((run.returncode, run.stdout), (0, b""))

    def test_environment_loads_no_code(self):
        """Under the shebang's flags, no variable makes the interpreter run code from elsewhere: not PYTHONPATH or
        PYTHONSTARTUP (-I), nor nixpkgs' NIX_PYTHONPATH, whose folders site adds with their .pth files (-S)."""
        self.assertIn("-IS", shebang_flags())
        planted = Path(tempfile.mkdtemp(prefix="phone-keys-planted."))
        code = "import os; os.write(1, b'planted ran\\n')\n"
        (planted / "planted.pth").write_text(code)
        (planted / "sitecustomize.py").write_text(code)
        (planted / "usercustomize.py").write_text(code)
        (planted / "re.py").write_text(code)
        env = {"HOME": str(planted), "NIX_PYTHONPATH": str(planted), "NIX_PYTHONPREFIX": str(planted),
               "PYTHONPATH": str(planted), "PYTHONSTARTUP": str(planted / "re.py"), "PYTHONUSERBASE": str(planted)}
        run = self.run_script(env)
        self.assertNotIn(b"planted ran", run.stdout + run.stderr)
        self.assertEqual((run.returncode, run.stdout), (0, b""))

    def test_marker_line_for_the_accounts(self):
        """configuration.nix writes the accounts in by replacing this exact line."""
        source = (HERE / "phone_keys.py").read_text()
        self.assertEqual(source.count("\nACCOUNTS = frozenset()  # the shared ssh accounts: configuration.nix writes"
                                      " them in\n"), 1)

    def test_no_environment_reads(self):
        source = (HERE / "phone_keys.py").read_text()
        self.assertNotIn("environ", source)
        self.assertNotIn("getenv", source)


if __name__ == "__main__":
    unittest.main()
