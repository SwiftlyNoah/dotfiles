// Feeds PreToolUse payloads to guard.mjs and checks what it decides. Run: node --test
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";

const GUARD = join(import.meta.dirname, "guard.mjs");
const HOME = homedir();
const ME = join(HOME, "me");
const TMPDIR = "/var/folders/zz/test/T/";

// "pass" when the guard stays out of it, else its permissionDecision.
function decision(command, { cwd = ME, tool = "Bash", input, env } = {}) {
  const payload = { tool_name: tool, tool_input: input ?? { command }, cwd };
  const run = spawnSync(process.execPath, [GUARD], {
    input: JSON.stringify(payload),
    encoding: "utf8",
    env: { ...process.env, TMPDIR, ...env },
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
    env: { ...process.env, TMPDIR },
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
const DIR = mkdtempSync(join(tmpdir(), "guard-launchd-"));
after(() => rmSync(DIR, { recursive: true, force: true }));
const file = (name, text) => {
  const path = join(DIR, name);
  writeFileSync(path, text);
  return path;
};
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
