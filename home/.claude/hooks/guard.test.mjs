// Feeds PreToolUse payloads to guard.mjs and checks what it decides. Run: node --test
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";

const GUARD = join(import.meta.dirname, "guard.mjs");
const HOME = homedir();
const ME = join(HOME, "me");
const TMPDIR = "/var/folders/zz/test/T/";
// A scratch folder for the tests that need real files (a git config, a log); removed at the end.
const DIR = mkdtempSync(join(tmpdir(), "guard-test-"));
after(() => rmSync(DIR, { recursive: true, force: true }));
const file = (name, text) => {
  const path = join(DIR, name);
  writeFileSync(path, text);
  return path;
};

// "pass" when the guard stays out of it, else its permissionDecision.
function decision(command, { cwd = ME, tool = "Bash", input, person = "", env } = {}) {
  const payload = { tool_name: tool, tool_input: input ?? { command }, cwd };
  const run = spawnSync(process.execPath, [GUARD], {
    input: JSON.stringify(payload),
    encoding: "utf8",
    env: { ...process.env, TMPDIR, GUARD_LOG: "/dev/null", ARCUS_PERSON: person, ...env },
    timeout: 10_000,
  });
  assert.equal(run.status, 0, run.stderr);
  if (!run.stdout) return "pass";
  return JSON.parse(run.stdout).hookSpecificOutput.permissionDecision;
}

function reason(command, cwd = ME) {
  const run = spawnSync(process.execPath, [GUARD], {
    input: JSON.stringify({ tool_name: "Bash", tool_input: { command }, cwd }),
    encoding: "utf8",
    env: { ...process.env, TMPDIR, GUARD_LOG: "/dev/null" },
  });
  return JSON.parse(run.stdout).hookSpecificOutput.permissionDecisionReason;
}

const cases = (expected, commands, opts) => {
  for (const command of commands) test(`${expected}: ${command}`, () => assert.equal(decision(command, opts), expected));
};

// The four commands that stalled agents for hours, run from ~/me.
cases("deny", ["rm -r $D", "rm -r $S/dist-owner", "rm -r $A", "rm -r $D/t3.xcresult"]);
cases("pass", [
  "D=$(mktemp -d); rm -r $D",
  'S="$HOME/coding/noah-os"; cd $S && npm run build && rm -r $S/dist-owner',
  "A=/tmp/agent-a && rm -r $A",
  'export D="$TMPDIR/xcode"; xcodebuild test; rm -r $D/t3.xcresult',
]);

test("a refusal says how to fix the command", () => {
  assert.match(reason("rm -r $S/dist-owner"), /\$S isn't known.*Write the path out literally, or assign the variable/);
});

// Known paths at the top are refused outright (2026-11-16 incident): no session can approve them.
cases("deny", [
  "rm -rf ~/Documents",
  "rm -rf ~",
  "rm -rf /",
  "rm -rf /Users",
  "rm -rf $HOME",
  'rm -rf "$HOME/Documents"',
  "rm -r .",
  "rm -rf *",
  "rm -rf ~/*",
  "D=~/Documents; rm -rf $D",
  'D=; rm -rf "$D/"',
  "cd ~ && rm -rf Documents",
  "cd / && rm -rf Users",
  "D=/tmp/x; unset D; rm -rf $D/Users",
  "(cd /tmp && true); rm -rf *",
  "for d in /tmp/a ~/Documents; do rm -rf $d; done",
  "bash -c 'rm -rf ~/Documents'",
  "sudo rm -rf /Applications",
  "/bin/rm -rf ~/Library",
  "rm -rf -- ~/Desktop",
  "D=$(mktemp -d ~/scratch.XXXX) && rm -rf $D",
  "true $(rm -rf ~/Documents)",
]);

// Temp folders and ordinary project folders are fine.
cases("pass", [
  "rm -rf /tmp/x",
  "rm -rf /private/tmp/claude-501/scratch",
  "rm -rf /var/folders/ab/cd/T/thing",
  'rm -rf "$TMPDIR/build"',
  "rm -rf $TMPDIR/*",
  "rm -rf /tmp/*",
  "D=$(mktemp -d); rm -rf $D",
  'D="$(mktemp -d -t guard)"; rm -rf "$D"',
  "D=`mktemp -d`; rm -rf $D",
  'D="${TMPDIR:-/tmp}/x"; rm -rf "${D:?}"',
  'D=/tmp/x; rm -rf "${D:?D is not set}/sub"',
  "for d in /tmp/a /tmp/b; do rm -rf $d; done",
  "cd /tmp && rm -rf build",
  "rm -rf build node_modules",
  "rm -rf ./dist",
  "D=/tmp/x bash -c 'rm -rf $D'",
  "cat > script.sh <<'EOF'\nrm -rf \"$D\"\nEOF\nchmod +x script.sh",
  "git push origin main",
  "git push --force origin feature",
]);

// Unresolvable targets are refused rather than asked about.
cases("deny", [
  "rm -rf $UNKNOWN",
  'rm -rf "${UNKNOWN:?}"',
  'rm -rf "$(git rev-parse --show-toplevel)/dist"',
  "D=$(something); rm -rf $D",
  "find . -name x | while read f; do rm -rf $f; done",
  "D=/tmp/x; bash -c 'rm -rf $D/y'",
  "cd $SOMEWHERE && rm -rf build",
]);

// The other protections are unchanged.
cases("ask", [
  "git push --force origin main",
  "git push -f origin master",
  "git push origin +main",
  "gh repo delete SwiftlyNoah/x --yes",
  "diskutil eraseDisk APFS X disk4",
  "dd if=x.img of=/dev/disk4",
]);
cases("deny", ["cat ~/.config/claude-pool/age-identity"]);

// The 2026-11-16 incident and its relatives: refused even inside quotes, here-documents and backticks.
cases("deny", [
  'swarm report me-agent "s" <<EOF\nexample: `rm -rf ~`\nEOF',
  'cat <<EOF\nnow $(date)\nEOF',
  'echo "`rm -rf ~`"',
  "echo 'rm -rf ~' && echo \"rm -rf $HOME\"",
  'git commit -m "rm -rf ~/Library"',
  "rm -f ~/Documents",
  "find ~ -name x -delete",
  "rm -rf /Users/x/../../",
]);
cases("pass", [
  "cat <<'EOF'\nliteral `backticks` and $(subs)\nEOF",
  "cat <<EOF\nplain $HOME text\nEOF",
  "rm -rf ~/coding/claude-pool/build",
  "rm -f ~/me/academics/notes.txt",
]);

test("mail sends and Drive shares still ask", () => {
  assert.equal(decision(null, { tool: "mcp__claude_ai_Gmail__send_message", input: {} }), "ask");
  assert.equal(decision(null, { tool: "mcp__claude_ai_Google_Drive__share_file", input: {} }), "ask");
  assert.equal(decision(null, { tool: "Read", input: { file_path: `${HOME}/.config/claude-pool/age-identity` } }), "deny");
  assert.equal(decision(null, { tool: "Read", input: { file_path: `${HOME}/notes.txt` } }), "pass");
});

// The external drive /Volumes/T9: Ryan's sessions add and edit there but never delete.
const T9 = "/Volumes/T9";
const ryan = { person: "ryan" };
cases(
  "deny",
  [
    "rm /Volumes/T9/isotherm/old.csv",
    "rm -f '/Volumes/T9/isotherm/a b.parquet'",
    "rmdir /Volumes/T9/isotherm/empty",
    "unlink /Volumes/T9/red_black/x",
    "cd /Volumes/T9/isotherm && rm stale.json",
    "D=/Volumes/T9/isotherm/runs; rm $D/*.tmp",
    "find /Volumes/T9/isotherm/runs -name '*.tmp' -delete",
    "find /Volumes/T9/isotherm/runs -type f -exec rm {} +",
    "mv /Volumes/T9/isotherm/data.csv ~/Desktop/",
    "rsync -a --delete ./out/ /Volumes/T9/isotherm/out/",
    "git -C /Volumes/T9/isotherm clean -fd",
    "python3 -c 'import shutil; shutil.rmtree(\"/Volumes/T9/isotherm/cache\")'",
    "rm $UNKNOWN/Volumes/T9/x",
  ],
  ryan,
);
cases("deny", ["rm stale.json", "git rm old.py", "node -e 'require(\"fs\").rmSync(\"x\")'"], { ...ryan, cwd: `${T9}/isotherm` });
cases(
  "pass",
  [
    "ls -la /Volumes/T9/isotherm",
    "cp ./model.pkl /Volumes/T9/isotherm/",
    "mkdir -p /Volumes/T9/isotherm/runs/2026-12-04",
    "mv /Volumes/T9/isotherm/a.csv /Volumes/T9/isotherm/b.csv",
    "rsync -a ./out/ /Volumes/T9/isotherm/out/",
    "echo hi > /Volumes/T9/isotherm/note.txt",
    "rm /tmp/scratch.csv",
    "rm -r /private/tmp/claude-503/x",
  ],
  ryan,
);
cases("pass", ["rm stale.json", "git rm old.py"], { ...ryan, cwd: join(HOME, "coding") });
// Noah's sessions are unchanged.
cases("pass", ["rm /Volumes/T9/isotherm/runs/old.csv", "find /Volumes/T9/isotherm/runs -name '*.tmp' -delete"], { person: "noah" });
// Its private folders ask first, for everyone.
cases("ask", ["ls /Volumes/T9/medical", "cat /Volumes/T9/appier-archive/notes.txt"], { person: "noah" });
test("a private folder on T9 asks before the file tools open it", () => {
  assert.equal(decision("", { tool: "Read", input: { file_path: "/Volumes/T9/medical/x.pdf" } }), "ask");
  assert.equal(decision("", { tool: "Write", input: { file_path: "/Volumes/T9/isotherm/x.md", content: "" }, ...ryan }), "pass");
});

// The claude-pool folder: however it is spelled, globbed, redirected or searched.
const POOL = join(HOME, ".config/claude-pool");
cases("deny", [
  "cat ~/.config/claude-pool/age-*",
  "cat ~/.config/claude-p*/a*",
  "cat < ~/.config/claude-p*/a*",
  "cat ~/.config/claude-{pool,x}/a*",
  "cat ~/.config/claude-pool/./tokens.json",
  "cat ~/.config//claude-pool/tokens.json",
  'cat "$HOME/.config/claude-pool/"age-ide""ntity',
  "cd ~/.config && cat claude-p*/*",
  "cd ~/.config/claude-pool && ls",
  "ls ~/.config/*",
  "cp -r ~/.config/claude-pool /tmp/x",
  "tar czf /tmp/p.tgz -C ~/.config claude-pool",
  'D=~/.config; cat "$D"/claude-p*/a*',
  "grep -r KEY ~/.config",
  "grep -ri secret ~",
  "rg --hidden . ~",
  "rg . ~/.config",
  "grep -rl AGE-SECRET-KEY /Users",
  "find ~/.config -type f -exec cat {} +",
  "find ~/.config -name 'age-*' -exec cat {} ;",
]);
cases("pass", [
  "claude-pool room --need 30",
  "claude-pool current -p hello",
  "ls ~/coding/claude-pool",
  "git -C ~/coding/claude-pool log --oneline -3",
  "ls ~/.config/git",
  "grep -rn TODO ~/.config",
  "grep -r . ~/.config --exclude-dir=claude-pool",
  "rg . ~",
  "rg -g '*.py' KEY ~",
  "ls */*",
  "find ~ -name '*.py' -exec grep -l foo {} +",
]);

// Wrappers that only run their argument no longer hide what they run.
cases("ask", [
  "timeout 60 git push -f origin main",
  "timeout -s KILL 60 git push --force origin main",
  "nice -n 10 git push --force origin main",
  "env -u FOO git push -f origin master",
  "caffeinate -t 600 gh repo delete SwiftlyNoah/x --yes",
]);
cases("pass", ["timeout 60 git push origin feature", "nice -n 10 make"]);
test("the pool signal files in TMPDIR stay usable", () => {
  const env = { CLAUDE_POOL_SIGNAL: `${TMPDIR}claude-pool.abc` };
  assert.equal(decision('echo 30 > "$CLAUDE_POOL_SIGNAL.want-room"', { env }), "pass");
  assert.equal(decision('touch "$CLAUDE_POOL_BUSY"', { env: { CLAUDE_POOL_BUSY: `${TMPDIR}claude-pool.abc.busy` } }), "pass");
});
test("file and search tools can't reach the pool folder either", () => {
  const tool = (name, input) => decision(null, { tool: name, input });
  assert.equal(tool("Read", { file_path: `${POOL}/tokens.json` }), "deny");
  assert.equal(tool("Read", { file_path: `${POOL}/./age-identity` }), "deny");
  assert.equal(tool("Write", { file_path: `${POOL}/x`, content: "" }), "deny");
  assert.equal(tool("NotebookEdit", { notebook_path: `${POOL}/x.ipynb`, new_source: "" }), "deny");
  assert.equal(tool("Grep", { pattern: "x", path: POOL }), "deny");
  assert.equal(tool("Grep", { pattern: "KEY", path: join(HOME, ".config") }), "deny");
  assert.equal(tool("Grep", { pattern: ".", path: HOME }), "deny");
  assert.equal(tool("Grep", { pattern: "[A-Z0-9]{20}", path: HOME, glob: "age-*" }), "deny");
  assert.equal(tool("Glob", { pattern: "claude-pool/*", path: join(HOME, ".config") }), "deny");
  assert.equal(tool("Glob", { pattern: "**/age-identity", path: HOME }), "deny");
  assert.equal(tool("Grep", { pattern: "TODO", path: HOME }), "pass");
  assert.equal(tool("Grep", { pattern: ".", path: HOME, glob: "*.py" }), "pass");
  assert.equal(tool("Grep", { pattern: "x", path: join(HOME, "coding/claude-pool") }), "pass");
  assert.equal(tool("Glob", { pattern: "**/*.md", path: HOME }), "pass");
});

// Here-documents the text search alone missed.
cases("deny", [
  "cat <<'A' <<B\nfirst\nA\nnow `date`\nB",
  "cat <<END-1\n`id`\nEND-1",
  "cat <<1EOF\n$(id)\n1EOF",
  "cat <<EOF\n  EOF\n`id`\nEOF",
  "cat >> notes.md <<EOF\n- $(date -u +%FT%TZ) done\nEOF",
]);
cases("pass", [
  "cat <<'A' <<'B'\n`x`\nA\n`y`\nB",
  "cat <<\\EOF\n`literal`\nEOF",
  'cat <<E"OF"\n`literal`\nEOF',
  "T=$(date -u +%FT%TZ); cat >> notes.md <<EOF\n- $T done\nEOF",
]);
test("a here-document refusal says how to keep a timestamp", () => {
  assert.match(reason("cat >> n.md <<EOF\n$(date)\nEOF"), /compute it first and use the variable.*T=\$\(date -u/);
});

// pgrep -f waits that match their own command line.
cases("deny", [
  "while pgrep -f suite_ec2 >/dev/null; do sleep 5; done",
  "until ! pgrep -f 'orch_launch' >/dev/null; do sleep 10; done",
  'while [ -n "$(pgrep -f train.py)" ]; do sleep 30; done',
  "for i in 1 2; do while pgrep -fl rr11 >/dev/null; do sleep 5; done; done",
  'P=suite_ec2; while pgrep -f "$P" >/dev/null; do sleep 5; done',
  "until pgrep -af 'serve --port 8080'; do sleep 1; done",
]);
cases("pass", [
  "while pgrep -f '[s]uite_ec2' >/dev/null; do sleep 5; done",
  'while kill -0 "$pid" 2>/dev/null; do sleep 5; done',
  "pgrep -fl suite_ec2",
  "while pgrep suite_ec2 >/dev/null; do sleep 5; done",
  'while pgrep -f "$NAME" >/dev/null; do sleep 5; done',
  "while [ ! -f /tmp/done ]; do sleep 5; done",
]);
test("a pgrep refusal names the bracket form", () => {
  assert.match(reason("while pgrep -f suite_ec2; do sleep 5; done"), /never ends.*kill -0.*'\[s\]uite_ec2'/);
});

// git fetch into a local-only namespace while pruning is on.
cases("deny", [
  "git fetch --prune origin 'refs/audit/*:refs/audit/*'",
  "git -c fetch.prune=true fetch origin refs/audit/lo13:refs/audit/lo13",
  "git fetch -p origin '+refs/heads/*:refs/heads/*'",
  "git -C /tmp/x fetch --prune /tmp/b.bundle 'refs/audit/*:refs/audit/*'",
]);
cases("pass", [
  "git fetch --no-prune origin refs/audit/lo13:refs/audit/lo13",
  "git fetch --prune origin",
  "git fetch --prune origin '+refs/heads/*:refs/remotes/origin/*'",
  "git -c fetch.prune=false fetch origin 'refs/audit/*:refs/audit/*'",
  "git fetch --prune origin main",
  "git fetch --prune --no-prune origin 'refs/audit/*:refs/audit/*'",
]);
test("git fetch follows the account's fetch.prune when the line says nothing", () => {
  const config = (value) => {
    const path = file(`gitconfig-${value}`, `[fetch]\n\tprune = ${value}\n`);
    return { GIT_CONFIG_GLOBAL: path, GIT_CONFIG_NOSYSTEM: "1" };
  };
  const fetch = "git fetch origin 'refs/audit/*:refs/audit/*'";
  assert.equal(decision(fetch, { cwd: DIR, env: config("true") }), "deny");
  assert.equal(decision(fetch, { cwd: DIR, env: config("false") }), "pass");
});

// Every refusal is logged, with secrets masked; a log that can't be written changes nothing.
test("a refusal is logged with secrets masked, and an unwritable log changes nothing", () => {
  const log = join(DIR, "guard.jsonl");
  const command = "rm -rf ~ # token=abcd1234efgh"; // gitleaks:allow (a made-up value, to test the masking)
  assert.equal(decision(command, { env: { GUARD_LOG: log } }), "deny");
  const row = JSON.parse(readFileSync(log, "utf8").trim().split("\n").at(-1));
  assert.equal(row.decision, "deny");
  assert.equal(row.tool, "Bash");
  assert.match(row.what, /token=\[masked\]/);
  assert.doesNotMatch(row.what, /abcd1234efgh/);
  assert.equal(decision(command, { env: { GUARD_LOG: join(DIR, "missing/dir/guard.jsonl") } }), "deny");
  assert.equal(decision("ls", { env: { GUARD_LOG: log } }), "pass");
});

// launchd has no year or month: a StartCalendarInterval with a Day fires every month and with a
// Month every year, so such a plist goes through home/bin/once. The Day key under EnvironmentVariables is not a schedule.
const plist = (interval, args = ["/usr/bin/true"]) => `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.example.job</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>Day</key>
    <string>not a schedule</string>
  </dict>
  <key>ProgramArguments</key>
  <array>
${args.map((a) => `    <string>${a}</string>`).join("\n")}
  </array>
  <key>StartCalendarInterval</key>
  ${interval}
</dict>
</plist>
`;
const keys = (o) => `<dict>${Object.entries(o).map(([k, v]) => `<key>${k}</key><integer>${v}</integer>`).join("")}</dict>`;
const DAILY = keys({ Hour: 21, Minute: 0 });
const WEEKLY = keys({ Weekday: 1, Hour: 9, Minute: 30 });
const DATED = keys({ Month: 11, Day: 25, Hour: 7, Minute: 58 });
const MONTHLY = keys({ Day: 1, Hour: 4, Minute: 0 });
const DATED_IN_ARRAY = `<array>${DAILY}${DATED}</array>`;
const ONCE_ARGS = ["/Users/x/.dotfiles/home/bin/once", "run", "proof"];
const AGENTS = join(HOME, "Library/LaunchAgents");
const write = (file_path, content) => decision(null, { tool: "Write", input: { file_path, content } });

test("Write: a plist in LaunchAgents pinned to a Month or Day is refused", () => {
  for (const interval of [DATED, MONTHLY, DATED_IN_ARRAY])
    assert.equal(write(join(AGENTS, "com.example.job.plist"), plist(interval)), "deny", interval);
  // once writes its plists itself, never through the Write tool.
  assert.equal(write(join(AGENTS, "com.noahbrauner.once.proof.plist"), plist(DATED, ONCE_ARGS)), "deny");
  assert.equal(write(join(HOME, "Library/launchagents/com.example.job.plist"), plist(DATED)), "deny");
  assert.equal(write(join(AGENTS, "sub/../com.example.job.plist"), plist(DATED)), "deny");
});

test("Write: daily and weekly plists, and dated plists outside LaunchAgents, pass", () => {
  for (const interval of [DAILY, WEEKLY, `<array>${DAILY}${WEEKLY}</array>`])
    assert.equal(write(join(AGENTS, "com.example.job.plist"), plist(interval)), "pass", interval);
  assert.equal(write(join(AGENTS, "com.example.job.plist"), plist(DAILY).replace("StartCalendarInterval", "StartInterval")), "pass");
  assert.equal(write(join(HOME, "coding/x/fixture.plist"), plist(DATED)), "pass");
  assert.equal(write(join(HOME, "Library/LaunchAgentsOld/com.example.job.plist"), plist(DATED)), "pass");
});

test("Edit: an edit that pins a plist in LaunchAgents to a date is refused", () => {
  const home = mkdtempSync(join(DIR, "home-"));
  mkdirSync(join(home, "Library/LaunchAgents"), { recursive: true });
  const path = join(home, "Library/LaunchAgents/com.example.job.plist");
  writeFileSync(path, plist(DAILY));
  const edit = (old_string, new_string) =>
    decision(null, { tool: "Edit", input: { file_path: path, old_string, new_string }, env: { HOME: home } });
  assert.equal(edit("<key>Hour</key>", "<key>Day</key><integer>25</integer><key>Hour</key>"), "deny");
  assert.equal(edit("<integer>21</integer>", "<integer>22</integer>"), "pass");
  assert.equal(edit("<string>not a schedule</string>", "<string>still not one</string>"), "pass");
});

const dated = file("com.example.dated.plist", plist(DATED));
const daily = file("com.example.daily.plist", plist(DAILY));
const onceJob = file("com.noahbrauner.once.proof.plist", plist(DATED, ONCE_ARGS));
const fakeOnce = file("com.noahbrauner.once.fake.plist", plist(DATED, ["/bin/sh", "-c", "true"]));
const otherLabel = file("com.noahbrauner.once.other.plist", plist(DATED, ONCE_ARGS));
const binary = file("com.example.binary.plist", plist(DATED));
spawnSync("/usr/bin/plutil", ["-convert", "binary1", binary]);
const heredoc = (path, interval) => `cat > ${path} <<'EOF'\n${plist(interval)}EOF\nlaunchctl bootstrap gui/501 ${path}`;

cases("deny", [
  `launchctl bootstrap gui/501 ${dated}`,
  `launchctl bootstrap gui/$(id -u) ${dated}`,
  `launchctl load -w ${dated}`,
  `launchctl load -S Aqua ${dated}`,
  `/bin/launchctl bootstrap gui/501 ${dated}`,
  `D=${DIR}; launchctl bootstrap gui/501 "$D/com.example.dated.plist"`,
  `cd ${DIR} && launchctl bootstrap gui/501 com.example.dated.plist`,
  `launchctl bootstrap gui/501 ${binary}`,
  `launchctl bootstrap gui/501 ${fakeOnce}`,
  `launchctl bootstrap gui/501 ${otherLabel}`,
  `cp ${dated} ~/Library/LaunchAgents/`,
  `cp -f ${dated} ~/Library/LaunchAgents/com.example.dated.plist`,
  `mv ${dated} ~/Library/LaunchAgents`,
  `cd $SOMEWHERE && cp ${dated} ~/Library/LaunchAgents/`,
  heredoc("~/Library/LaunchAgents/com.example.job.plist", DATED),
  heredoc("~/Library/LaunchAgents/com.example.job.plist", MONTHLY),
  `/usr/libexec/PlistBuddy -c 'Add :StartCalendarInterval:Day integer 25' ~/Library/LaunchAgents/com.example.job.plist`,
  `plutil -insert StartCalendarInterval.Month -integer 11 ~/Library/LaunchAgents/com.example.job.plist`,
  `python3 -c 'import plistlib; plistlib.dump({"StartCalendarInterval": {"Month": 11, "Day": 25}}, open("${AGENTS}/x.plist", "wb"))'`,
]);
cases("pass", [
  `launchctl bootstrap gui/501 ${daily}`,
  `launchctl load -w ${daily}`,
  `launchctl bootstrap gui/501 ${onceJob}`,
  `launchctl bootstrap gui/501 ${join(DIR, "missing.plist")}`,
  "launchctl bootout gui/501/com.example.dated",
  "launchctl list",
  `cp ${dated} ${join(DIR, "copy.plist")}`,
  `cp ${daily} ~/Library/LaunchAgents/`,
  `cp ${onceJob} ~/Library/LaunchAgents/`,
  heredoc("~/Library/LaunchAgents/com.example.job.plist", DAILY),
  heredoc("~/Library/LaunchAgents/com.example.job.plist", WEEKLY),
  `cat > /tmp/fixture.plist <<'EOF'\n${plist(DATED)}EOF`,
  "cat ~/Library/LaunchAgents/com.example.dated.plist",
  "grep -l StartCalendarInterval ~/Library/LaunchAgents/*.plist",
  "/usr/libexec/PlistBuddy -c 'Print :StartCalendarInterval:Day' ~/Library/LaunchAgents/com.example.job.plist",
  "plutil -extract StartCalendarInterval.Month raw ~/Library/LaunchAgents/com.example.job.plist",
  "once 2026-12-25T07:58 --label proof -- /usr/bin/true",
]);

test("renaming a dated plist in LaunchAgents to anything but *.plist turns it off, and passes", () => {
  const home = mkdtempSync(join(DIR, "home-"));
  const agents = join(home, "Library/LaunchAgents");
  mkdirSync(agents, { recursive: true });
  writeFileSync(join(agents, "com.example.dated.plist"), plist(DATED));
  writeFileSync(join(agents, "com.example.dated.plist.disabled"), plist(DATED));
  const run = (command, cwd = ME) => decision(command, { cwd, env: { HOME: home } });
  assert.equal(run("mv ~/Library/LaunchAgents/com.example.dated.plist ~/Library/LaunchAgents/com.example.dated.plist.disabled"), "pass");
  assert.equal(run("mv com.example.dated.plist com.example.dated.plist.disabled", agents), "pass");
  assert.equal(run(`mv ${dated} ~/Library/LaunchAgents/com.example.dated.off`), "pass");
  // Turning it back on is judged as before.
  assert.equal(run("mv ~/Library/LaunchAgents/com.example.dated.plist.disabled ~/Library/LaunchAgents/com.example.dated.plist"), "deny");
  assert.equal(run("mv com.example.dated.plist.disabled com.example.dated.PLIST", agents), "deny");
});

test("a source that is a device, a FIFO or over 1 MB is not read, so the hook never hangs", () => {
  const fifo = join(DIR, "com.example.fifo.plist");
  spawnSync("mkfifo", [fifo]);
  const big = file("com.example.big.plist", plist(DATED) + " ".repeat(1024 * 1024));
  for (const command of [
    "cp /dev/zero ~/Library/LaunchAgents/com.example.zero.plist",
    `launchctl bootstrap gui/501 ${fifo}`,
    `cp ${fifo} ~/Library/LaunchAgents/`,
    `launchctl bootstrap gui/501 ${big}`,
  ])
    assert.equal(decision(command), "pass", command);
});

// Timed against the same two writes of plain text as large, so a busy Mac (the nix build's nice
// 10, other builds) slows both alike. Read in linear time, the openers take about 6 times as
// long as the plain text here; a search without its bound took over 300 times as long.
test("thousands of unclosed StartCalendarInterval openers are read in linear time", () => {
  const content = "<key>StartCalendarInterval</key><dict>".repeat(20_000);
  const plain = "x".repeat(content.length);
  const timed = (text, expected) => {
    const start = performance.now();
    assert.equal(write(join(AGENTS, "com.example.job.plist"), text), "pass");
    assert.equal(write(join(AGENTS, "com.example.job.plist"), `${text}<key>Day</key>`), expected);
    return performance.now() - start;
  };
  const base = timed(plain, "pass");
  const ms = timed(content, "deny");
  assert.ok(ms < 30 * base, `took ${Math.round(ms)} ms, plain text as large ${Math.round(base)} ms`);
});

test("a refusal of a dated plist says to use once", () => {
  assert.match(reason(`launchctl bootstrap gui/501 ${dated}`), /every year.*\bonce\b/);
  assert.match(reason(heredoc("~/Library/LaunchAgents/com.example.job.plist", DATED)), /every year.*\bonce\b/);
});
