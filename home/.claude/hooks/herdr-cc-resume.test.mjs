// Runs herdr-cc-resume.sh against a fake herdr and checks what it reports and logs.
// Run: node --test
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import { setTimeout as sleep } from "node:timers/promises";

const HOOK = join(import.meta.dirname, "herdr-cc-resume.sh");
const DIR = mkdtempSync(join(tmpdir(), "herdr-resume-test-"));
after(() => rmSync(DIR, { recursive: true, force: true }));

const REFUSED = '{"error":{"code":"resume_not_accepted","message":"resume_argv requires the reporter to hold the pane; report its state with pane.report_agent first"}}';

// A fake herdr that refuses the first `refusals` reports with `error`, then accepts. Each call
// is one line in calls.txt: its arguments, space separated.
function setup(name, { refusals = 0, error = REFUSED } = {}) {
  const root = join(DIR, name);
  const bin = join(root, "bin");
  mkdirSync(bin, { recursive: true });
  writeFileSync(join(root, "error.txt"), error);
  const herdr = join(bin, "herdr");
  writeFileSync(
    herdr,
    `#!/bin/sh
echo "$*" >>"${root}/calls.txt"
n=$(wc -l <"${root}/calls.txt")
if [ "$n" -le ${refusals} ]; then cat "${root}/error.txt" >&2; exit 1; fi
exit 0
`,
  );
  chmodSync(herdr, 0o755);
  const pool = join(bin, "claude-pool");
  writeFileSync(pool, "#!/bin/sh\nexit 0\n");
  chmodSync(pool, 0o755);
  mkdirSync(join(root, "tmp"));
  return { root, bin, calls: join(root, "calls.txt"), log: join(root, "resume.log"), tmp: join(root, "tmp") };
}

function run(t, { id = "s-1", pane = "w1:p1", payload, env = {} } = {}) {
  const input = JSON.stringify(payload ?? { session_id: id, transcript_path: `/x/${id}.jsonl`, source: "startup" });
  const result = spawnSync("/bin/sh", [HOOK], {
    input,
    encoding: "utf8",
    env: {
      PATH: `${t.bin}:${process.env.PATH}`,
      HOME: t.root,
      TMPDIR: t.tmp,
      HERDR_ENV: "1",
      HERDR_PANE_ID: pane,
      HERDR_CC_RESUME_LOG: t.log,
      HERDR_CC_RESUME_DELAYS: "0.1 0.1 0.1 0.1",
      ...env,
    },
    timeout: 10_000,
  });
  assert.equal(result.status, 0, result.stderr);
  return result;
}

const lines = (path) => (existsSync(path) ? readFileSync(path, "utf8").trim().split("\n").filter(Boolean) : []);

// The tries run in the background: wait until `done` holds, or fail after 5 s.
async function until(done) {
  for (let i = 0; i < 100; i++) {
    if (done()) return;
    await sleep(50);
  }
  assert.fail("timed out waiting for the hook's background tries");
}

test("an accepted report is sent once, with the session's resume command, and logs nothing", async () => {
  const t = setup("accepted");
  run(t, { id: "abc" });
  await until(() => lines(t.calls).length === 1);
  await sleep(500);
  const calls = lines(t.calls);
  assert.equal(calls.length, 1);
  assert.match(calls[0], /^pane report-agent-session w1:p1 --source herdr:claude --agent claude --seq \d+ --agent-session-id abc /);
  assert.match(calls[0], /--agent-session-path \/x\/abc\.jsonl --session-start-source startup -- claude-pool abc$/);
  assert.deepEqual(lines(t.log), []);
});

test("refusals before the pane is held are tried again until one is accepted", async () => {
  const t = setup("retry", { refusals: 2 });
  run(t);
  await until(() => lines(t.calls).length === 3);
  await sleep(500);
  assert.equal(lines(t.calls).length, 3);
  assert.deepEqual(lines(t.log), []);
});

test("refused every time: four tries, then one log line with herdr's words", async () => {
  const t = setup("refused", { refusals: 99 });
  run(t, { id: "zzz" });
  await until(() => lines(t.log).length === 1);
  assert.equal(lines(t.calls).length, 4);
  const [line] = lines(t.log);
  assert.match(line, /pane w1:p1, session zzz \(startup\): report failed on try 4: /);
  assert.match(line, /resume_not_accepted/);
});

test("any other error is not retried", async () => {
  const t = setup("other", { refusals: 99, error: "herdr: no server running" });
  run(t);
  await until(() => lines(t.log).length === 1);
  await sleep(500);
  assert.equal(lines(t.calls).length, 1);
  assert.match(lines(t.log)[0], /no server running/);
});

test("a newer session in the same pane stops the older one's retries", async () => {
  const t = setup("newer", { refusals: 1 });
  run(t, { id: "old", env: { HERDR_CC_RESUME_DELAYS: "0.3 0.3 0.3 0.3" } });
  run(t, { id: "new", env: { HERDR_CC_RESUME_DELAYS: "0.05" } });
  await sleep(2000);
  const calls = lines(t.calls);
  assert.ok(calls.some((c) => c.endsWith("claude-pool new")), calls.join("\n"));
  assert.ok(!calls.some((c) => c.endsWith("claude-pool old")), calls.join("\n"));
});

test("subagents, sessions outside herdr and payloads without an id report nothing", async () => {
  const t = setup("skips");
  run(t, { payload: { session_id: "a", agent_id: "sub-1" } });
  run(t, { payload: { transcript_path: "/x" } });
  run(t, { env: { HERDR_ENV: "" } });
  run(t, { env: { HERDR_PANE_ID: "" } });
  await sleep(800);
  assert.deepEqual(lines(t.calls), []);
});
