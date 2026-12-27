// Has a session check with me before the few things that can't be undone, whatever its
// permission mode. Everything else runs as before.
//
// Sessions run with permissions skipped, often unattended, next to mail and a browser
// signed in to real accounts, so one instruction hidden in a page or an email could steer
// one. When I asked for the action, approving it is one click; when I didn't, it waits:
//
//   - sending, replying to or forwarding mail, and trashing mail, events or Drive files
//   - sharing a Google Drive file
//   - a force push to main or master (including a push with no branch named, from main)
//   - deleting a GitHub repo
//   - rm -r on /, my home folder, or a folder directly in either (~/Documents, /Users)
//   - erasing a disk (diskutil erase*, dd to a device)
//
// Reading the claude-pool key is refused outright (see ~/.claude/CLAUDE.md), and so is a
// launchd plist whose StartCalendarInterval names a Day (which fires again every month) or a
// Month (every year): recurring jobs belong in home.nix, one-shot jobs go through home/bin/once.
// On the external drive /Volumes/T9, Ryan's sessions never delete (see checkT9Delete), and its
// private folders ask first.
//
// rm -r is judged on the path it would really remove. Variables assigned earlier in the
// same command line (D=..., export D=..., D=$(mktemp -d), for D in ...) are filled in, and
// so are $HOME, $PWD, $TMPDIR and $CLAUDE_*; cd is followed. Anything under a temp folder
// (/tmp, /private/tmp, /var/folders, $TMPDIR) is fine. A target that still can't be worked
// out (an unknown variable, a command substitution) is refused with a reason, never asked
// about: a refusal comes back at once and the session rewrites the command, while a
// question to me stalls a subagent until I happen to look.
//
// Wired up as a PreToolUse hook in home/.claude/settings.json, which runs it from this
// repo (no rebuild needed). Emitting nothing leaves the decision alone. A session with
// no one to ask (claude -p) is refused instead. Tests: node --test (guard.test.mjs).
import { execFileSync } from "node:child_process";
import { appendFileSync, readFileSync, realpathSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, isAbsolute, join, resolve } from "node:path";

const HOME = homedir();
const OUTWARD = {
  mcp__claude_ai_Gmail__send_message: "sending mail",
  mcp__claude_ai_Gmail__reply: "replying to mail",
  mcp__claude_ai_Gmail__forward: "forwarding mail",
  mcp__claude_ai_Gmail__trash_message: "trashing mail",
  mcp__claude_ai_Gmail__trash_thread: "trashing mail",
  mcp__claude_ai_Google_Calendar__delete_event: "deleting a calendar event",
  mcp__claude_ai_Google_Drive__trash_file: "trashing a Drive file",
  mcp__claude_ai_Google_Drive__share_file: "sharing a Drive file",
};
// The claude-pool folder holds the age key that opens every teammate's token, so nothing an
// agent runs may name the folder, the key file or the key's own text, however it is spelled:
// read off the raw text (also with quotes and backslashes taken out, so age-ide''ntity and
// "$HOME/.config/claude-pool/"age-identity count), and off every parsed word, globs included
// (cat ~/.config/claude-pool/age-*, cat ~/.config/*/age-identity). claude-pool itself reads
// the folder in its own process, which never passes through this hook.
const POOL_DIR = resolve(process.env.XDG_CONFIG_HOME || join(HOME, ".config"), "claude-pool");
const POOL_KEY = /age-identity|AGE-SECRET-KEY|(?:\.config|CONFIG_HOME\}?)\/+claude-pool(?![\w.-])/i;
const POOL_REFUSAL = "the claude-pool folder and its key are never read, listed, copied or searched by an agent (~/.claude/CLAUDE.md)";
// ~/.config and a bare claude-pool in one simple command (tar -C ~/.config claude-pool, rg x claude-pool ~/.config).
const POOL_NEAR = /\.config(?=$|[\s'"])[^\n;|&]*?(?<![\w./=-])claude-pool(?![\w.-])|(?<![\w./=-])claude-pool(?![\w.-])[^\n;|&]*?\.config(?=$|[\s'"])/;
const poolText = (text) => [text, text.replace(/["'\\]/g, "")].some((t) => POOL_KEY.test(t) || POOL_NEAR.test(t));
const atOrUnderPool = (p) => p === POOL_DIR || p.startsWith(`${POOL_DIR}/`);
const TMP = process.env.TMPDIR ? resolve(process.env.TMPDIR) : "/tmp";
const TEMP_ROOTS = [...new Set(["/tmp", "/private/tmp", "/var/folders", "/private/var/folders", TMP])];
const SHELLS = new Set(["sh", "bash", "zsh", "dash", "ksh"]);
const RESERVED = new Set(["if", "then", "else", "elif", "do", "while", "until", "!", "{", "}", "done", "fi", "esac", "time"]);
// timeout, stdbuf, caffeinate and noglob also just run their argument (the permission system strips
// the same ones), so timeout 60 git push -f origin main is judged as git push.
const WRAPPERS = new Set(["command", "builtin", "exec", "nohup", "time", "sudo", "env", "nice", "timeout", "stdbuf", "caffeinate", "noglob"]);
// Wrapper options that take a value as the next word (nice -n 10, env -u NAME, sudo -u user).
const WRAPPER_VALUES = { timeout: /^-[sk]$/, caffeinate: /^-[tw]$/, nice: /^-n$/, env: /^-u$/, sudo: /^-[ugC]$/ };
const DECLARE = new Set(["export", "declare", "local", "readonly", "typeset"]);
const MAX_VALUES = 64;
const MAX_DEPTH = 8;

// Every refusal and question also goes to a local log for later audits: when, which session,
// the tool, the decision and reason, and at most 300 characters of the command or path with
// anything that looks like a secret masked. Logging never changes or delays the decision: any
// error in it is ignored. GUARD_LOG moves the log (the tests send it to /dev/null).
const LOG = process.env.GUARD_LOG || join(HOME, "Library/Logs/claude-guard.jsonl");
const SECRET_SHAPES = [
  /-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|$)/g,
  /AGE-SECRET-KEY-[A-Z0-9]+/gi,
  /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/g,
  /\bsk-ant-[A-Za-z0-9_-]+/g,
  /\b(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}/g,
  /\bxox[abprs]-[A-Za-z0-9-]+/g,
  /\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{4,}/g,
  /(?<![\w/.-])[A-Za-z0-9+_=-]{41,}(?![\w/.-])/g,
];
const SECRET_VALUE = /\b(authorization|bearer|token|password|passwd|secret|api[_-]?key|access[_-]?key|private[_-]?key)(\s*[:=]\s*|\s+)("[^"]*"|'[^']*'|\S+)/gi;
function mask(text, limit = 300) {
  let out = String(text);
  for (const shape of SECRET_SHAPES) out = out.replace(shape, "[masked]");
  out = out.replace(SECRET_VALUE, (_, name, sep) => `${name}${sep}[masked]`);
  return out.length > limit ? `${out.slice(0, limit)}...[${out.length - limit} more]` : out;
}

function logDecision(permissionDecision, reason) {
  try {
    const { session_id, agent_id, tool_name, tool_input = {}, cwd } = input;
    const what = tool_input.command ?? tool_input.file_path ?? tool_input.notebook_path ?? tool_input.path ?? "";
    const row = { ts: new Date().toISOString(), by: "guard", decision: permissionDecision, reason: mask(reason), tool: tool_name, what: mask(what), cwd, session_id, agent_id, person: process.env.ARCUS_PERSON };
    appendFileSync(LOG, `${JSON.stringify(row)}\n`, { mode: 0o600 });
  } catch {
    // The log is for audits only; the decision stands without it.
  }
}

function decide(permissionDecision, reason) {
  logDecision(permissionDecision, reason);
  process.stdout.write(
    JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision,
        permissionDecisionReason: `guard: ${reason}`,
      },
    }),
  );
  process.exit(0);
}

// ---------------------------------------------------------------------------------------
// Parsing. A command line becomes a flat list of items: { words, heredocs } for a simple
// command, and "(" or ")" around a subshell. A word is a list of parts:
//   { text, quoted }       literal text (quoted: no tilde expansion or word splitting)
//   { name, op, quoted }   a parameter: $NAME or ${NAME<op>}
//   { sub, quoted }        a command substitution, $(...) or `...` (null for $((...)))
// It follows the shell where it matters here: quotes, escapes, ; && || | & and newlines,
// subshells, comments, redirections and here-documents.

const upTo = (k, s) => (k === -1 ? s.length : k);

function closeDouble(s, i) {
  for (let j = i + 1; j < s.length; j++) {
    if (s[j] === "\\") j++;
    else if (s[j] === '"') return j;
  }
  return s.length;
}

// Index of the bracket closing the one at i.
function closeBracket(s, i, open, close) {
  let depth = 0;
  for (let j = i; j < s.length; j++) {
    const c = s[j];
    if (c === "\\") j++;
    else if (c === "'") j = upTo(s.indexOf("'", j + 1), s);
    else if (c === '"') j = closeDouble(s, j);
    else if (c === open) depth++;
    else if (c === close && --depth === 0) return j;
  }
  return s.length;
}

// Reads the expansion at the "$" at i: returns [part, index of its last character].
function dollar(s, i, quoted) {
  const next = s[i + 1];
  if (next === "(") {
    const close = closeBracket(s, i + 1, "(", ")");
    return [{ sub: s[i + 2] === "(" ? null : s.slice(i + 2, close), quoted }, close];
  }
  if (next === "{") {
    const close = closeBracket(s, i + 1, "{", "}");
    const m = /^([A-Za-z_]\w*|\d+|[@*#?$!-])([\s\S]*)$/.exec(s.slice(i + 2, close));
    return [m ? { name: m[1], op: m[2], quoted } : { sub: null, quoted }, close];
  }
  if (!quoted && next === "'") {
    let j = i + 2;
    let text = "";
    for (; j < s.length && s[j] !== "'"; j++) text += s[j] === "\\" ? s[++j] : s[j];
    return [{ text, quoted: true }, j];
  }
  if (!quoted && next === '"') return [{ text: "", quoted: true }, i];
  const name = /^(?:[A-Za-z_]\w*|[0-9@*#?$!-])/.exec(s.slice(i + 1));
  if (name) return [{ name: name[0], op: "", quoted }, i + name[0].length];
  return [{ text: "$", quoted }, i];
}

function parse(line) {
  const items = [];
  let cmd = { words: [], heredocs: [], redirects: [] };
  let word = null;
  let redirect = false; // the next word is a redirection target, not an argument
  let heredocNext = null; // the next word is a here-document delimiter
  let pending = []; // here-documents whose bodies start after the next newline

  const add = (part) => {
    word ??= [];
    const last = word.at(-1);
    if ("text" in part && last && "text" in last && last.quoted === part.quoted) last.text += part.text;
    else word.push(part);
  };
  const endWord = () => {
    if (word === null) return;
    if (heredocNext) {
      // Any quoting in the delimiter (<<'EOF', <<"EOF", <<\EOF, <<E"OF") turns expansion off in the body.
      const doc = { ...heredocNext, delim: word.map((p) => p.text ?? "").join(""), quoted: word.some((p) => p.quoted), body: "" };
      cmd.heredocs.push(doc);
      pending.push(doc);
      heredocNext = null;
    } else if (redirect) {
      cmd.redirects.push(word); // kept for the claude-pool check only (cat < path)
      redirect = false;
    }
    else cmd.words.push(word);
    word = null;
  };
  const endCmd = () => {
    endWord();
    if (cmd.words.length) items.push(cmd);
    cmd = { words: [], heredocs: [], redirects: [] };
    redirect = false;
  };

  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (c === "'") {
      const close = upTo(line.indexOf("'", i + 1), line);
      add({ text: line.slice(i + 1, close), quoted: true });
      i = close;
    } else if (c === '"') {
      const close = closeDouble(line, i);
      add({ text: "", quoted: true });
      for (let j = i + 1; j < close; j++) {
        if (line[j] === "\\" && /[$`"\\\n]/.test(line[j + 1] ?? "")) add({ text: line[++j], quoted: true });
        else if (line[j] === "$") {
          const [part, last] = dollar(line, j, true);
          add(part);
          j = last;
        } else if (line[j] === "`") {
          const k = Math.min(upTo(line.indexOf("`", j + 1), line), close);
          add({ sub: line.slice(j + 1, k), quoted: true });
          j = k;
        } else add({ text: line[j], quoted: true });
      }
      i = close;
    } else if (c === "\\") {
      if (line[i + 1] === "\n") i++;
      else if (i + 1 < line.length) add({ text: line[++i], quoted: true });
    } else if (c === "$") {
      const [part, last] = dollar(line, i, false);
      add(part);
      i = last;
    } else if (c === "`") {
      const close = upTo(line.indexOf("`", i + 1), line);
      add({ sub: line.slice(i + 1, close), quoted: false });
      i = close;
    } else if (c === "#" && word === null) {
      i = upTo(line.indexOf("\n", i), line) - 1;
    } else if (c === "<" && line[i + 1] === "<" && line[i + 2] !== "<") {
      endWord();
      i++;
      const strip = line[i + 1] === "-";
      if (strip) i++;
      heredocNext = { strip };
    } else if (c === ">" || c === "<" || (c === "&" && line[i + 1] === ">")) {
      // 2>&1, >>file, &>file, <<<word: drop the operator and its target.
      if (word?.length === 1 && !word[0].quoted && /^\d+$/.test(word[0].text ?? "")) word = null;
      else endWord();
      while (/[<>&|]/.test(line[i + 1] ?? "")) i++;
      redirect = true;
    } else if (c === "\n") {
      endCmd();
      let j = i + 1;
      for (const doc of pending) {
        while (j < line.length) {
          const stop = upTo(line.indexOf("\n", j), line);
          const text = line.slice(j, stop);
          j = stop + 1;
          if ((doc.strip ? text.replace(/^\t+/, "") : text) === doc.delim) break;
          doc.body += `${text}\n`;
        }
      }
      i = j - 1;
      pending = [];
    } else if (c === ";" || c === "&" || c === "|") {
      endCmd();
    } else if (c === "(" || c === ")") {
      endCmd();
      items.push(c);
    } else if (/\s/.test(c)) {
      endWord();
    } else {
      add({ text: c, quoted: false });
    }
  }
  endCmd();
  return items;
}

// ---------------------------------------------------------------------------------------
// Expansion. A state is what the shell would know at a point in the line: the variables
// assigned so far (name to its possible values, or null when assigned something the guard
// can't work out), which of them are exported, and the working folder (null after a cd
// to somewhere unknown).

const copy = (state) => ({ ...state, vars: new Map(state.vars), exported: new Set(state.exported) });

class Unresolved extends Error {}

function lookup(name, op, state) {
  // ${D:?message}, ${D:-default} and ${D=value} are $D when D is known; other forms aren't.
  if (op && !/^:?[-=?]/.test(op)) throw new Unresolved(`\${${name}${op}}`);
  if (state.vars.has(name)) {
    const values = state.vars.get(name);
    if (values === null) throw new Unresolved(`$${name}`);
    return values;
  }
  if (name === "HOME") return [HOME];
  if (name === "PWD" && state.cwd) return [state.cwd];
  if ((name === "TMPDIR" || name.startsWith("CLAUDE_")) && process.env[name] !== undefined) return [process.env[name]];
  throw new Unresolved(`$${name}`);
}

// What $(inner) prints, where the guard can tell: mktemp and pwd.
function substitute(inner, state) {
  const what = inner === null ? "$((...))" : `$(${inner.trim()})`;
  const items = inner === null ? [] : parse(inner);
  if (items.length !== 1 || typeof items[0] === "string") throw new Unresolved(what);
  const [name, ...args] = items[0].words.map((w) => {
    const values = expand(w, state);
    if (values.length !== 1) throw new Unresolved(what);
    return values[0];
  });
  if (name === "pwd" && state.cwd) return [state.cwd];
  const path = name === "mktemp" ? mktemp(args, state.cwd) : null;
  if (path) return [path];
  throw new Unresolved(what);
}

// Where mktemp makes its file or folder: in $TMPDIR, unless given a template or a folder.
function mktemp(args, cwd) {
  let dir = null;
  let temp = false;
  const templates = [];
  for (let k = 0; k < args.length; k++) {
    const a = args[k];
    if (a === "--tmpdir") temp = true;
    else if (a.startsWith("--tmpdir=")) dir = a.slice("--tmpdir=".length);
    else if (a.startsWith("--")) continue;
    else if (/^-[a-zA-Z]+$/.test(a)) {
      if (a.includes("t")) temp = true;
      if (a.endsWith("p")) dir = args[++k] ?? null;
    } else templates.push(a);
  }
  const name = basename(templates[0] ?? "tmp.XXXXXXXXXX");
  if (dir) return isAbsolute(dir) || cwd ? resolve(cwd ?? "/", dir, name) : null;
  if (temp || !templates.length) return join(TMP, name);
  return isAbsolute(templates[0]) || cwd ? resolve(cwd ?? "/", templates[0]) : null;
}

// Every value a word could take, or throws Unresolved naming what isn't known.
function expand(word, state) {
  let values = [""];
  let split = false;
  word.forEach((part, k) => {
    let options;
    if ("text" in part) {
      const tilde = k === 0 && !part.quoted && /^~(?=\/|$)/.test(part.text);
      options = [tilde ? HOME + part.text.slice(1) : part.text];
    } else {
      options = "name" in part ? lookup(part.name, part.op, state) : substitute(part.sub, state);
      if (!part.quoted && options.some((v) => /\s/.test(v))) split = true;
    }
    values = values.flatMap((v) => options.map((o) => v + o));
    if (values.length > MAX_VALUES) throw new Unresolved(raw(word));
  });
  // An unquoted expansion with spaces in it splits into several words: judge those too.
  if (split) values = [...values, ...values.flatMap((v) => v.split(/\s+/).filter(Boolean))];
  return [...new Set(values)];
}

// The word as written, for messages and for words the guard can't expand.
const raw = (word) =>
  word.map((p) => ("text" in p ? p.text : "name" in p ? (p.op ? `\${${p.name}${p.op}}` : `$${p.name}`) : `$(${p.sub ?? "(...)"})`)).join("");

// The one value a word has, or else how it was written.
function single(word, state) {
  try {
    const values = expand(word, state);
    return values.length === 1 ? values[0] : raw(word);
  } catch (e) {
    if (e instanceof Unresolved) return raw(word);
    throw e;
  }
}

const literal = (word) => (word?.every((p) => "text" in p) ? word.map((p) => p.text).join("") : null);

// For a NAME=value word: the name, and the value as a word.
function assignment(word) {
  const first = word[0];
  if (!first || !("text" in first) || first.quoted) return null;
  const m = /^([A-Za-z_]\w*)\+?=/.exec(first.text);
  if (!m) return null;
  const rest = first.text.slice(m[0].length);
  return { name: m[1], value: [...(rest ? [{ text: rest, quoted: false }] : []), ...word.slice(1)] };
}

function assign(state, word, exported) {
  const { name, value } = assignment(word);
  let values = [""];
  try {
    if (value.length) values = expand(value, state);
  } catch (e) {
    if (!(e instanceof Unresolved)) throw e;
    values = null;
  }
  state.vars.set(name, values);
  if (exported) state.exported.add(name);
}

// ---------------------------------------------------------------------------------------
// Checks.

const top = (p) => p === "/" || p === HOME;
const underTemp = (p) => TEMP_ROOTS.some((root) => p.startsWith(`${root}/`));
const atOrUnderTemp = (p) => TEMP_ROOTS.some((root) => p === root || p.startsWith(`${root}/`));

function unresolvedRm(target, what) {
  decide(
    "deny",
    `can't tell what rm -r ${target} would remove, because ${what} isn't known to the guard. Write the path out literally, or assign the variable earlier in this same command (D=/full/path; rm -r "$D"), and run it again.`,
  );
}

function checkRm(words, state) {
  let recursive = false;
  let options = true;
  const targets = [];
  for (const word of words.slice(1)) {
    const text = literal(word);
    if (options && text === "--") options = false;
    else if (options && text?.startsWith("-") && text !== "-") {
      if (text === "--recursive" || (/^-[a-zA-Z]*[rR]/.test(text) && !text.startsWith("--"))) recursive = true;
    } else targets.push(word);
  }
  if (!recursive) return;
  for (const word of targets) {
    let values;
    try {
      values = expand(word, state);
    } catch (e) {
      if (!(e instanceof Unresolved)) throw e;
      unresolvedRm(raw(word), e.message);
    }
    for (const value of values) {
      if (value === "") continue;
      // A glob could match anything in the folder it starts in: judge that folder.
      const prefix = value.split(/[*?[]/)[0];
      const glob = prefix !== value;
      if (!isAbsolute(prefix) && !state.cwd) unresolvedRm(raw(word), "the folder an earlier cd moved to");
      const path = resolve(state.cwd ?? "/", prefix || ".");
      if (glob ? atOrUnderTemp(prefix === "" || prefix.endsWith("/") ? path : dirname(path)) : underTemp(path)) continue;
      if (top(path) || top(dirname(path))) decide("deny", `rm -r ${raw(word)}${raw(word) === value ? "" : ` (${value})`}`);
    }
  }
}

// The external drive /Volumes/T9 (the arcus account's, on the Studio). Sessions may read, add
// and edit files there without asking (settings.json), but in Ryan's sessions
// ($ARCUS_PERSON=ryan) nothing on it is deleted: rm, rmdir, unlink, find -delete, moving a file
// off the drive, rsync --delete into it, git clean or git rm there, and file-removing calls in
// inline scripts are refused. Its private folders (medical, appier-archive) ask first, for
// everyone.
const T9 = "/Volumes/T9";
const onT9 = (p) => p === T9 || p.startsWith(`${T9}/`);
const T9_PRIVATE = /\/Volumes\/T9\/(?:medical|appier-archive)(?=$|[/\s'"`;|&)*])/;
const NO_DELETE_ON_T9 = process.env.ARCUS_PERSON === "ryan";
const DELETERS = new Set(["rm", "rmdir", "unlink", "trash", "srm", "shred"]);
const SCRIPT_DELETE = /\b(?:shutil\.rmtree|os\.(?:remove|unlink|rmdir|removedirs)|send2trash|unlinkSync|rmSync|rmdirSync|fs\.(?:rm|unlink|rmdir)|FileUtils\.rm\w*|File\.delete|\.unlink\(|\.rmdir\()/;

function noDeleteOnT9(what) {
  decide("deny", `${what}: Ryan's sessions never delete anything on ${T9}, only add and edit files there. Leave the file, or ask Ryan to remove it himself.`);
}

// Every path an argument word could name, resolved against the working folder; null when the
// guard can't tell.
function paths(word, state) {
  let values;
  try {
    values = expand(word, state);
  } catch (e) {
    if (!(e instanceof Unresolved)) throw e;
    return null;
  }
  const cwd = state.cwd ?? state.base;
  return values.filter((v) => v !== "").map((v) => {
    const prefix = v.split(/[*?[]/)[0];
    return isAbsolute(prefix) || cwd ? resolve(cwd ?? "/", prefix || ".") : null;
  });
}

// Whether a word could name something on T9. A word the guard can't work out counts when it is
// written with T9 in it or the command runs on the drive.
function mayBeOnT9(word, state) {
  const found = paths(word, state);
  const cwd = state.cwd ?? state.base;
  if (found === null || found.includes(null)) return raw(word).includes(T9) || (cwd !== null && onT9(cwd));
  return found.some(onT9);
}

function checkT9Delete(name, words, strings, state) {
  const args = words.slice(1);
  const operandWords = args.filter((w) => !literal(w)?.startsWith("-"));
  const cwd = state.cwd ?? state.base;
  if (DELETERS.has(name) && operandWords.some((w) => mayBeOnT9(w, state))) noDeleteOnT9(name);
  if (name === "find") {
    const deletes = strings.includes("-delete") || strings.some((s, k) => /^-(exec|execdir|ok|okdir)$/.test(s) && DELETERS.has(basename(strings[k + 1] ?? "")));
    const starts = [];
    for (const w of args) {
      if (literal(w)?.startsWith("-") || literal(w) === "!" || literal(w) === "(") break;
      starts.push(w);
    }
    const onDrive = starts.length ? starts.some((w) => mayBeOnT9(w, state)) : cwd !== null && onT9(cwd);
    if (deletes && onDrive) noDeleteOnT9("find -delete");
  }
  if (name === "mv" && operandWords.length >= 2) {
    const dest = operandWords.at(-1);
    const destOnT9 = !mayBeOnT9(dest, state) ? false : (paths(dest, state) ?? [null]).every((p) => p !== null && onT9(p));
    if (!destOnT9 && operandWords.slice(0, -1).some((w) => mayBeOnT9(w, state))) noDeleteOnT9("moving a file off the drive");
  }
  if (name === "rsync" && strings.some((s) => s.startsWith("--delete") || s.startsWith("--remove-source-files")) && operandWords.some((w) => mayBeOnT9(w, state)))
    noDeleteOnT9("rsync --delete");
  if (name === "git") {
    const at = strings.findIndex((s, k) => k > 0 && !s.startsWith("-") && strings[k - 1] !== "-C");
    const sub = strings[at];
    const c = strings.indexOf("-C");
    const dir = c !== -1 && strings[c + 1] ? resolve(cwd ?? "/", strings[c + 1]) : cwd;
    if ((sub === "clean" || sub === "rm") && dir !== null && onT9(dir)) noDeleteOnT9(`git ${sub}`);
  }
}

function currentBranch(cwd) {
  try {
    return execFileSync("git", ["-C", cwd, "branch", "--show-current"], { encoding: "utf8" }).trim();
  } catch {
    return "";
  }
}

const flags = (words) => words.filter((w) => w.startsWith("-"));
const operands = (words) => words.filter((w) => !w.startsWith("-"));

function checkGitPush(words, cwd) {
  // git [-C dir] push ...
  const at = words.indexOf("push");
  if (words[0] !== "git" || at === -1) return;
  const args = words.slice(at + 1);
  const forced =
    args.some((w) => w === "--force" || w.startsWith("--force-with-lease") || w === "--force-if-includes") ||
    flags(args).some((w) => /^-[a-zA-Z]*f/.test(w) && !w.startsWith("--")) ||
    operands(args).some((w) => w.startsWith("+"));
  if (!forced) return;
  const dir = words[1] === "-C" ? resolve(cwd, words[2]) : cwd;
  const refspecs = operands(args).slice(1);
  const targets = refspecs.length ? refspecs.map((r) => r.replace(/^\+/, "").split(":").at(-1)) : [currentBranch(dir)];
  const protectedBranch = targets.find((t) => /^(refs\/heads\/)?(main|master)$/.test(t));
  if (protectedBranch) decide("ask", `force push to ${protectedBranch}`);
}

// ---------------------------------------------------------------------------------------
// The claude-pool folder, on parsed words: every argument and redirection target, after the
// guard fills in variables, tildes and cd, and with globs and braces judged on what they could
// match (cat ~/.config/claude-pool/age-*, cat < ~/.config/*/age-identity, ~/.config/claude-{pool,x}).

// {a,b} written in a word, opened out (no nesting; at most MAX_VALUES results).
function braces(value) {
  const m = /^(.*?)\{([^{}]*,[^{}]*)\}(.*)$/.exec(value);
  if (!m) return [value];
  const out = m[2].split(",").flatMap((choice) => braces(`${m[1]}${choice}${m[3]}`));
  return out.slice(0, MAX_VALUES);
}

// One path segment of a glob as a regular expression: * ? and [...] as the shell reads them.
function globSegment(segment) {
  let re = "";
  for (let i = 0; i < segment.length; i++) {
    const c = segment[i];
    const close = c === "[" ? segment.indexOf("]", i + 2) : -1;
    if (c === "*") re += "[^/]*";
    else if (c === "?") re += "[^/]";
    else if (close !== -1) {
      let set = segment.slice(i + 1, close).replace(/\\/g, "\\\\");
      if (set[0] === "!") set = `^${set.slice(1)}`;
      re += `[${set}]`;
      i = close;
    } else re += c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  }
  try {
    return new RegExp(`^${re}$`);
  } catch {
    return /^\b$/; // a pattern that can't be read matches nothing
  }
}

// Whether an absolute path, globs included, names the claude-pool folder or something in it.
function reachesPool(path) {
  const target = POOL_DIR.split("/").filter(Boolean);
  const segments = path.split("/").filter(Boolean);
  for (let i = 0; i < target.length; i++) {
    const s = segments[i];
    if (s === undefined) return false; // a folder above it, not it
    // ** stands for any run of folders: it reaches the key when nothing follows it, or when a
    // later segment could be the folder's or the key's name (~/**/age-*), not for ~/**/*.md.
    if (s === "**") {
      const rest = segments.slice(i + 1);
      return !rest.length || rest.some((r) => globSegment(r).test("claude-pool") || globSegment(r).test("age-identity"));
    }
    // As in the shell, a glob reaches a dot-name (.config) only when it starts with a dot itself.
    const glob = /[*?[]/.test(s);
    if (!(glob ? (!target[i].startsWith(".") || s.startsWith(".")) && globSegment(s).test(target[i]) : s === target[i])) return false;
  }
  return true;
}

function checkPoolWords(cmd, state) {
  const cwd = state.cwd ?? state.base;
  for (const word of [...cmd.words, ...cmd.redirects]) {
    let values;
    try {
      values = expand(word, state);
    } catch (e) {
      if (!(e instanceof Unresolved)) throw e;
      continue; // an unknown variable: the raw text check already ran
    }
    for (const value of values.flatMap(braces)) {
      // --file=PATH and NAME=PATH name PATH too.
      for (const candidate of new Set([value, value.slice(value.lastIndexOf("=") + 1)])) {
        // A bare name counts only where it could reach the folder (cd ~/.config && ls claude-p*).
        if (!candidate.includes("/") && !(cwd && (atOrUnderPool(cwd) || ancestorOfPool(cwd)))) continue;
        if (!isAbsolute(candidate) && !cwd) continue;
        const path = resolve(cwd ?? "/", candidate);
        if (atOrUnderPool(path) || reachesPool(path)) decide("deny", POOL_REFUSAL);
      }
    }
  }
}

// A recursive search from a folder above the pool folder (grep -r KEY ~/.config, rg . ~) reads
// the key file too: refused when its pattern would match the key's line and nothing filters
// the key file out. rg and ag skip dot-folders unless told otherwise, so from above ~/.config
// they pass.
const ancestorOfPool = (p) => p === "/" || POOL_DIR.startsWith(`${p}/`);
// The shape of an age key's line, built in parts so no secret scanner takes this file for a key.
const KEY_LINE = ["AGE", "SECRET", "KEY", `1${"QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L".repeat(2)}`].join("-");
function patternReadsKey(pattern, ignoreCase) {
  try {
    return new RegExp(pattern, ignoreCase ? "i" : "").test(KEY_LINE);
  } catch {
    return KEY_LINE.includes(pattern);
  }
}
const GREPS = new Set(["grep", "egrep", "fgrep", "ggrep", "rg", "ag", "ack"]);
const GREP_TAKES_VALUE = /^(?:-[ABCmdDf]|--(?:context|after-context|before-context|max-count|devices|directories|file|max-depth|threads|sort|type-add|color|colors))$/;
const GREP_FILTER = /^(?:-[gt]|--(?:include|glob|iglob|type|exclude|exclude-dir))(?:=(.*))?$/;

function checkPoolSearch(name, strings, cwd) {
  if (!GREPS.has(name)) return;
  const dotSkipping = (name === "rg" || name === "ag") && !strings.some((a) => a === "--hidden" || a === "-." || /^-u+$/.test(a));
  let recursive = name === "rg" || name === "ag" || name === "ack";
  let ignoreCase = false;
  let pattern = null;
  let filteredOut = false;
  const operands = [];
  for (let k = 1; k < strings.length; k++) {
    const a = strings[k];
    const filter = GREP_FILTER.exec(a);
    if (a === "--") {
      operands.push(...strings.slice(k + 1));
      break;
    } else if (a === "-e" || a === "--regexp") pattern ??= strings[++k] ?? "";
    else if (a.startsWith("--regexp=")) pattern ??= a.slice("--regexp=".length);
    else if (filter) {
      const value = filter[1] ?? strings[++k] ?? "";
      const names = (v) => ["claude-pool", "age-identity"].some((n) => globSegment(basename(v.replace(/^!/, ""))).test(n));
      // --include, -g and -t keep only what they name; --exclude and -g '!x' drop what they name.
      const drops = a.startsWith("--exclude") || value.startsWith("!");
      if (drops ? names(value) : !names(value)) filteredOut = true;
    } else if (a === "-f" || a === "--file") {
      pattern ??= ".";
      k++; // patterns read from a file: judged as matching anything
    } else if (GREP_TAKES_VALUE.test(a)) k++;
    else if (a.startsWith("-")) {
      if (a === "--recursive" || a === "--dereference-recursive" || (/^-[a-zA-Z]+$/.test(a) && /[rR]/.test(a))) recursive = true;
      if (a === "--ignore-case" || (/^-[a-zA-Z]+$/.test(a) && a.includes("i"))) ignoreCase = true;
    } else operands.push(a);
  }
  if (pattern === null) pattern = operands.shift() ?? "";
  if (!recursive || filteredOut || !patternReadsKey(pattern, ignoreCase)) return;
  const folders = operands.length ? operands : ["."];
  for (const folder of folders) {
    if (!isAbsolute(folder) && !cwd) continue;
    const path = resolve(cwd ?? "/", folder);
    const above = ancestorOfPool(path) && !(dotSkipping && path !== dirname(POOL_DIR));
    if (above || atOrUnderPool(path))
      decide("deny", `${POOL_REFUSAL}. This search covers ${folder}, which holds the pool folder, and its pattern would match the key's line: search a narrower folder, or leave the pool folder out (--exclude-dir=claude-pool).`);
  }
}

// find from a folder above the pool folder that runs a command on what it finds
// (find ~/.config -type f -exec cat {} +): refused unless a -name or -path filter leaves the
// key out. Piping find into xargs is not judged (see guard-gaps.md).
function checkPoolFind(name, strings, cwd) {
  if (name !== "find") return;
  const starts = [];
  let k = 1;
  while (k < strings.length && !strings[k].startsWith("-") && strings[k] !== "!" && strings[k] !== "(") starts.push(strings[k++]);
  const rest = strings.slice(k);
  if (!rest.some((s) => /^-(?:exec|execdir|ok|okdir)$/.test(s))) return;
  const filters = rest.flatMap((s, j) => (/^-i?(?:name|path|wholename)$/.test(s) ? [rest[j + 1] ?? ""] : []));
  const names = (v) => ["claude-pool", "age-identity"].some((n) => globSegment(basename(v)).test(n));
  if (filters.length && !filters.some(names)) return;
  for (const start of starts.length ? starts : ["."]) {
    if (!isAbsolute(start) && !cwd) continue;
    const path = resolve(cwd ?? "/", start);
    if (ancestorOfPool(path) || atOrUnderPool(path))
      decide("deny", `${POOL_REFUSAL}. This find runs a command on everything under ${start}, which holds the pool folder: add a -name filter, or start in a narrower folder.`);
  }
}

// ---------------------------------------------------------------------------------------
// Waits on pgrep -f <name> whose own command line holds <name> never end: pgrep -f matches
// against full command lines, and the shell running this very command has <name> in its own
// (memory "pgrep -f matches itself": a lane deadlocked 1 h 45 min on 2026-12-26; 482 such loops
// in 23 days). Only the condition of a while or until loop is judged; a pattern that can't match
// its own line ('[s]uite_ec2', or a variable set elsewhere) passes.
let COMMAND = ""; // the whole Bash command, as the shell that runs it sees it
const PGREP_TAKES_VALUE = /^-[a-zA-Z]*[FGgPtUudsJ]$/; // -u euid, -P ppid, -F pidfile and the like

function pgrepFullPatterns(words, state) {
  const strings = words.map((w) => single(w, state));
  if (basename(strings[0] ?? "") !== "pgrep") return [];
  let full = false;
  const operands = [];
  for (let k = 1; k < strings.length; k++) {
    const s = strings[k];
    if (s === "--full" || (/^-[a-zA-Z]+$/.test(s) && s.includes("f"))) full = true;
    if (s.startsWith("-")) {
      if (PGREP_TAKES_VALUE.test(s) && !s.includes("f")) k++;
      continue;
    }
    operands.push(s);
  }
  return full ? operands : [];
}

function matchesOwnLine(pattern) {
  try {
    return new RegExp(pattern).test(COMMAND);
  } catch {
    return COMMAND.includes(pattern);
  }
}

function checkSelfWait(words, state, loop) {
  const negated = literal(words[0]) === "!";
  const condition = negated ? words.slice(1) : words;
  const found = [...pgrepFullPatterns(condition, state)];
  // while [ -n "$(pgrep -f X)" ], until test -z "`pgrep -f X`"
  for (const word of condition)
    for (const part of word)
      if (part.sub)
        for (const item of parse(part.sub)) if (typeof item !== "string") found.push(...pgrepFullPatterns(item.words, copy(state)));
  const pattern = found.find(matchesOwnLine);
  if (pattern !== undefined)
    decide(
      "deny",
      `this ${loop} loop waits on pgrep -f '${pattern}', and this command's own shell has '${pattern}' in its command line, so pgrep always finds it and the loop ${(loop === "while") !== negated ? "never ends" : "ends at once, before the process does"}. Wait on the process id instead (while kill -0 "$pid" 2>/dev/null; do sleep 5; done), or on a done-marker file, or let the Monitor tool or run_in_background tell you when it exits. If you must match by name, bracket one letter so the pattern can't match itself: pgrep -f '[${pattern[0]}]${pattern.slice(1)}'.`,
    );
}

// ---------------------------------------------------------------------------------------
// git fetch with an explicit refspec into a local-only namespace, while pruning is on (this
// account sets fetch.prune true): git deletes every local ref under that destination that the
// source lacks (2026-12-27: a fetch into refs/audit/* deleted the overseer's train refs).
const FETCH_TAKES_VALUE = new Set(["--depth", "--deepen", "--shallow-since", "--shallow-exclude", "--upload-pack", "--refmap", "--negotiation-tip", "-j", "--jobs", "-o", "--server-option", "--filter", "--recurse-submodules-default", "--submodule-prefix"]);

function gitPruneOn(dir, remote) {
  try {
    const get = (key) => execFileSync("git", ["-C", dir, "config", "--bool", "--get", key], { encoding: "utf8" }).trim();
    const read = (key) => {
      try {
        return get(key);
      } catch {
        return ""; // not set
      }
    };
    const own = remote ? read(`remote.${remote}.prune`) : "";
    return (own || read("fetch.prune")) === "true";
  } catch {
    return true; // can't tell: judge as if pruning is on
  }
}

function checkFetch(strings, cwd) {
  let k = 1;
  let dir = cwd;
  let configured = null; // -c fetch.prune=... on the command line
  while (k < strings.length && strings[k].startsWith("-")) {
    if (strings[k] === "-C") dir = resolve(dir ?? "/", strings[k + 1] ?? ".");
    if (strings[k] === "-c" && /^(?:fetch|remote\.[^.]+)\.prune=/i.test(strings[k + 1] ?? "")) configured = /=(?:true|yes|on|1)$/i.test(strings[k + 1]);
    k += strings[k] === "-C" || strings[k] === "-c" ? 2 : 1;
  }
  if (strings[k] !== "fetch") return;
  const args = strings.slice(k + 1);
  if (args.includes("--multiple") || args.includes("--stdin")) return;
  const operands = [];
  for (let j = 0; j < args.length; j++) {
    if (FETCH_TAKES_VALUE.has(args[j])) j++;
    else if (!args[j].startsWith("-")) operands.push(args[j]);
  }
  const [remote, ...refspecs] = operands;
  const risky = refspecs.find((spec) => {
    const r = spec.replace(/^\+/, "");
    const colon = r.indexOf(":");
    if (r.startsWith("^") || colon === -1) return false;
    const dst = r.slice(colon + 1);
    return dst.startsWith("refs/audit/") || (dst.includes("*") && !/^refs\/(?:remotes|tags)\//.test(dst));
  });
  if (!risky) return;
  // The last of --prune / -p / --no-prune on the line wins; else -c, else the repo's config.
  const flag = args.filter((a) => a === "--prune" || a === "-p" || a === "--no-prune").at(-1);
  const prune = flag ? flag !== "--no-prune" : configured ?? gitPruneOn(dir ?? "/", remote);
  if (prune)
    decide(
      "deny",
      `git fetch with the refspec ${risky} while pruning is on deletes every local ref under ${risky.replace(/^\+/, "").split(":")[1]} that ${remote ?? "the source"} doesn't have (fetch.prune is true on this account). Add --no-prune, and fetch one exact ref rather than a wildcard: git fetch --no-prune ${remote ?? "origin"} refs/audit/<name>:refs/audit/<name>.`,
    );
}

// ---------------------------------------------------------------------------------------
// The here-document check of hardRefusals, again on the parsed command. The text search there
// misses a second here-document on one line (cat <<'A' <<B), a delimiter it can't spell
// (<<END-1, <<1EOF), and a body that runs past a line it takes for the end (an indented "EOF"
// in a plain <<EOF). Both checks run; either one refuses.
const HEREDOC_FIX = (delim) =>
  `this here-document (<<${delim}) is unquoted and its body holds backticks or $( ), which the shell would run. If the text is literal (markdown with code spans, a script), quote the delimiter: <<'${delim}'. If you need a value in it (a time, a commit), compute it first and use the variable, which is allowed: T=$(date -u +%FT%TZ); H=$(git rev-parse --short HEAD); then $T and $H in the unquoted body. Or write the file with the Write tool. Don't retry the same command.`;

function checkHeredocs(cmd) {
  for (const doc of cmd.heredocs) if (!doc.quoted && /`|\$\(/.test(doc.body)) decide("deny", HEREDOC_FIX(doc.delim));
}

// launchd has no year or month, so a plist whose StartCalendarInterval names a Day fires again
// every month, and one that names a Month fires again every year. Such a plist is refused in
// ~/Library/LaunchAgents and in launchctl bootstrap or load, unless it is a job home/bin/once
// wrote: com.noahbrauner.once.<label>.plist, running `once run <label>`, which checks the full
// date and removes the job after it runs.
const AGENTS = join(HOME, "Library/LaunchAgents").toLowerCase();
const ONCE_FIX =
  "launchd has no year or month: a StartCalendarInterval with a Day fires again every month, and with a Month every year. A recurring job belongs in ~/.dotfiles/home.nix (launchd.agents). For a one-shot job use once (once 2026-12-25T07:58 -- <command>, in ~/.dotfiles/home/bin): it runs the command once, then removes its job.";
// XML (the dict or array after the key), PlistBuddy Add or Set, plutil -insert or -replace, and JSON or Python.
// The XML search stops 4000 characters past the key, so text with thousands of unclosed
// <dict> openers is read in linear time, not quadratic.
const PINNED = new RegExp(
  [
    String.raw`<key>\s*StartCalendarInterval\s*</key>\s*(?:<dict>(?:(?!</dict>)[\s\S]){0,4000}|<array>(?:(?!</array>)[\s\S]){0,4000})<key>\s*(?:Month|Day)\s*</key>`,
    String.raw`(?:\b(?:Add|Set)\s+:|-(?:insert|replace)\s+)StartCalendarInterval(?:[:.]\d+)?[:.](?:Month|Day)\b`,
    String.raw`["']StartCalendarInterval["']\s*:\s*[[{][^\]}]*["'](?:Month|Day)["']`,
  ].join("|"),
);
const ONCE_PLIST = /^com\.noahbrauner\.once\.([A-Za-z0-9][A-Za-z0-9._-]*)\.plist$/;

const inAgents = (path) => resolve(path).toLowerCase().startsWith(`${AGENTS}/`);

// A plist file's bytes, or null when it is missing, not a regular file or over 1 MB: reading
// /dev/zero or a FIFO would hang the hook, so such a file is let through unread.
function readPlist(path) {
  try {
    const stat = statSync(path);
    return stat.isFile() && stat.size <= 1024 * 1024 ? readFileSync(path) : null;
  } catch {
    return null;
  }
}

// A plist file pinned to a date, unless once wrote it (judged under the name it will have).
function pinnedFile(path, name = basename(path)) {
  let text;
  try {
    const bytes = readPlist(path);
    if (!bytes) return false;
    text = bytes.subarray(0, 6).toString() === "bplist" ? execFileSync("/usr/bin/plutil", ["-convert", "xml1", "-o", "-", path], { encoding: "utf8" }) : bytes.toString();
  } catch {
    return false; // missing, a folder, or not a plist
  }
  if (!PINNED.test(text)) return false;
  const label = ONCE_PLIST.exec(name)?.[1]?.replaceAll(".", "\\.");
  return !label || !new RegExp(String.raw`<key>ProgramArguments</key>\s*<array>\s*<string>[^<]*/once</string>\s*<string>run</string>\s*<string>${label}</string>\s*</array>`).test(text);
}

// launchctl bootstrap <domain> <plist>..., launchctl load [-S session] [-D domain] <plist>...,
// and cp or mv of a plist into LaunchAgents.
function checkLaunchd(name, strings, cwd) {
  const [, sub, ...rest] = strings;
  let paths = [];
  let into = null; // cp or mv: the folder or file it writes in LaunchAgents
  if (name === "launchctl" && sub === "bootstrap") paths = rest.slice(1);
  else if (name === "launchctl" && sub === "load") paths = rest.filter((w, k) => !w.startsWith("-") && !/^-[SD]$/.test(rest[k - 1] ?? ""));
  else if (name === "cp" || name === "mv") {
    const operands = strings.slice(1).filter((w) => !w.startsWith("-"));
    const last = operands.at(-1) ?? "";
    into = operands.length > 1 && (cwd || isAbsolute(last)) ? resolve(cwd ?? "/", last) : null;
    if (!into || !(inAgents(into) || into.toLowerCase() === AGENTS)) return;
    // launchd loads only *.plist there, so a rename like x.plist to x.plist.disabled turns a job off.
    if (into.toLowerCase() !== AGENTS && !into.toLowerCase().endsWith(".plist")) return;
    paths = operands.slice(0, -1);
  }
  for (const path of paths) {
    if (!isAbsolute(path) && !cwd) continue;
    const full = resolve(cwd ?? "/", path);
    const target = into && into.toLowerCase() !== AGENTS ? basename(into) : basename(full);
    const what = into ? `${name} ${path} into ~/Library/LaunchAgents` : `launchctl ${sub} ${path}`;
    if (pinnedFile(full, target)) decide("deny", `${what}: ${ONCE_FIX}`);
  }
}

function checkSimple(cmd, state) {
  let words = cmd.words;
  // Substitutions run first, each in a subshell.
  for (const word of words) for (const part of word) if (part.sub) checkLine(part.sub, copy(state));
  checkHeredocs(cmd);
  checkPoolWords(cmd, state);
  let at = 0; // a loop nested after do, then, else or {
  while (["do", "then", "else", "{"].includes(literal(words[at]))) at++;
  const loop = literal(words[at]);
  if (loop === "while" || loop === "until") checkSelfWait(words.slice(at + 1), state, loop);

  while (words.length && RESERVED.has(literal(words[0]))) words = words.slice(1);
  if (!words.length) return;
  const keyword = literal(words[0]);
  if (keyword === "for" || keyword === "select") {
    const name = literal(words[1]);
    if (!name) return;
    try {
      if (literal(words[2]) !== "in") throw new Unresolved(name);
      state.vars.set(name, [...new Set(words.slice(3).flatMap((w) => expand(w, state)))]);
    } catch (e) {
      if (!(e instanceof Unresolved)) throw e;
      state.vars.set(name, null);
    }
    return;
  }
  if (keyword === "case") return;

  // NAME=value on its own sets a variable for the rest of the line. Before a command it
  // only reaches that command's environment, after its arguments are expanded.
  let lead = 0;
  while (lead < words.length && assignment(words[lead])) lead++;
  if (lead === words.length) {
    for (const word of words) assign(state, word, false);
    return;
  }
  const child = copy(state);
  for (const word of words.slice(0, lead)) assign(child, word, true);
  words = words.slice(lead);
  while (WRAPPERS.has(literal(words[0]))) {
    const wrapper = literal(words[0]);
    words = words.slice(1);
    while (words.length && (literal(words[0])?.startsWith("-") || (wrapper === "env" && assignment(words[0])))) {
      if (assignment(words[0])) assign(child, words[0], true);
      if (WRAPPER_VALUES[wrapper]?.test(literal(words[0]) ?? "")) words = words.slice(1);
      words = words.slice(1);
    }
    // timeout 60 git push -f origin main runs git push: drop the duration too.
    if (wrapper === "timeout" && /^\d+(?:\.\d+)?[smhd]?$/.test(literal(words[0]) ?? "")) words = words.slice(1);
  }
  if (!words.length) return;

  const strings = words.map((w) => single(w, state));
  const name = basename(strings[0]);
  const args = words.slice(1);

  if (DECLARE.has(name)) {
    const exported = name === "export" || strings.slice(1).some((s) => /^-\w*x/.test(s));
    for (const word of args) {
      if (assignment(word)) assign(state, word, exported);
      else if (exported && /^[A-Za-z_]\w*$/.test(literal(word) ?? "")) state.exported.add(literal(word));
    }
    return;
  }
  if (name === "unset") {
    for (const s of strings.slice(1)) if (!s.startsWith("-")) state.vars.set(s, [""]);
    return;
  }
  if (name === "read") {
    for (const s of strings.slice(1)) if (/^[A-Za-z_]\w*$/.test(s)) state.vars.set(s, null);
    return;
  }
  if (name === "cd" || name === "pushd") {
    const dirs = args.filter((w) => !/^-[LPe@]+$/.test(literal(w) ?? ""));
    let to = null;
    if (!dirs.length) to = HOME;
    else if (literal(dirs[0]) !== "-") {
      try {
        const values = expand(dirs[0], state);
        if (values.length === 1) to = values[0];
      } catch (e) {
        if (!(e instanceof Unresolved)) throw e;
      }
    }
    state.cwd = to !== null && (isAbsolute(to) || state.cwd) ? resolve(state.cwd ?? "/", to) : null;
    return;
  }
  if (name === "popd") {
    state.cwd = null;
    return;
  }

  if (name === "rm") checkRm(words, state);
  if (NO_DELETE_ON_T9) checkT9Delete(name, words, strings, state);
  if (name === "launchctl" || name === "cp" || name === "mv") checkLaunchd(name, strings, state.cwd);
  checkGitPush(strings, state.cwd ?? state.base);
  if (name === "git") checkFetch(strings, state.cwd ?? state.base);
  checkPoolSearch(name, strings, state.cwd ?? state.base);
  checkPoolFind(name, strings, state.cwd ?? state.base);
  const [, sub, sub2] = strings;
  if (name === "gh" && sub === "repo" && sub2 === "delete") decide("ask", "deleting a GitHub repo");
  if (name === "gh" && sub === "api" && strings.some((w) => /^(-X|--method)=?DELETE$/i.test(w) || w === "DELETE") && strings.some((w) => /^\/?repos\/[^/]+\/[^/]+\/?$/.test(w)))
    decide("ask", "deleting a GitHub repo");
  if (name === "diskutil" && /^(erase|zero|randomDisk|secureErase|partitionDisk)/i.test(sub ?? "")) decide("ask", `diskutil ${sub}`);
  if (name === "dd" && strings.some((w) => /^of=\/dev\//.test(w))) decide("ask", "dd to a device");

  // A command handed to another shell runs there: check it too, with what that shell inherits.
  if (SHELLS.has(name)) {
    const inherited = { ...child, vars: new Map([...child.vars].filter(([k]) => child.exported.has(k))) };
    const c = strings.findIndex((s, k) => k > 0 && /^-[a-zA-Z]*c[a-zA-Z]*$/.test(s));
    if (c !== -1 && words[c + 1]) checkLine(strings[c + 1], inherited);
    else for (const doc of cmd.heredocs) checkLine(doc.body, inherited);
  }
  if (name === "eval") checkLine(strings.slice(1).join(" "), copy(state));
}

function checkLine(line, state) {
  if (state.depth >= MAX_DEPTH) return;
  state = { ...state, depth: state.depth + 1 };
  const outer = [];
  for (const item of parse(line)) {
    if (item === "(") {
      outer.push(state);
      state = copy(state);
    } else if (item === ")") {
      if (outer.length) state = outer.pop();
    } else checkSimple(item, state);
  }
}

// Hard refusals, read off the raw command text before any parsing, so they also catch text
// inside here-documents, quotes and command substitutions (2026-11-16: an unquoted
// here-document's backticks ran `rm -rf ~` and wiped most of the home folder). These are
// "deny", never "ask": a skipped-permissions or auto-accepting session can't approve them.
const HOME_RE = HOME.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const ROOTISH = String.raw`(?:~|\$\{?HOME\}?|${HOME_RE}|/Users|/System|/Library|/Applications|/Volumes(?:/[^\s/'"\`;|&)]+)?|/private|/opt|/nix|/usr|/etc|/var)`;
const CHILD = String.raw`(?:/+[^\s/'"\`;|&)]*)?`; // the root itself, or one level under it (~/me, ~/Library)
const END = String.raw`/*\*?["']?(?=$|[\s;|&)\`"'])`;
const RM_FLAGS = String.raw`\brm\b(?:\s+-[a-zA-Z-]*)*\s+-[a-zA-Z]*[rRf][a-zA-Z]*(?:\s+-[a-zA-Z-]*)*`;
const RM_HARD = new RegExp(String.raw`${RM_FLAGS}[^\n;|&]*?(?:^|\s)["']?(?:/|${ROOTISH}${CHILD})${END}`);
const FIND_DELETE = new RegExp(String.raw`\bfind\s+["']?(?:/|${ROOTISH}${CHILD})${END}[^\n;|&]*-delete\b`);
function hardRefusals(command) {
  if (RM_HARD.test(command))
    decide("deny", "rm -r or rm -f on /, a system folder, my home folder or a folder directly in it is never run by an agent, in any form (also inside quotes, here-documents or backticks). Name the exact path inside a project or temp folder instead.");
  if (FIND_DELETE.test(command)) decide("deny", "find -delete from /, my home folder or a folder directly in it is never run by an agent");
  // An unquoted here-document expands `...` and $(...) in its body: refuse any body that holds them.
  const re = /<<-?\s*(["']?)([A-Za-z_][A-Za-z0-9_]*)\1[^\n]*\n([\s\S]*?)\n\s*\2\s*(?:\n|$)/g;
  for (const m of command.matchAll(re))
    if (!m[1] && /`|\$\(/.test(m[3])) decide("deny", HEREDOC_FIX(m[2]));
}

function checkBash(command, cwd) {
  COMMAND = command;
  if (poolText(command)) decide("deny", POOL_REFUSAL);
  hardRefusals(command);
  // Inline scripts (python -c, node -e, here-documents) that remove files on T9.
  if (NO_DELETE_ON_T9 && SCRIPT_DELETE.test(command) && (command.includes(T9) || onT9(cwd)))
    noDeleteOnT9("a script that removes files");
  if (command.includes("StartCalendarInterval") && /library\/launchagents/i.test(command) && PINNED.test(command))
    decide("deny", `this command writes a plist into ~/Library/LaunchAgents with a dated StartCalendarInterval. ${ONCE_FIX}`);
  checkLine(command, { vars: new Map(), exported: new Set(), cwd, base: cwd, depth: 0 });
  if (T9_PRIVATE.test(command)) decide("ask", `this command touches a private folder on ${T9} (medical or appier-archive)`);
}

// Write, or Edit judged on the file it leaves.
function checkPlistWrite({ file_path: path, content, old_string: from, new_string: to = "" }) {
  let text = content ?? to;
  const bytes = content === undefined && from ? readPlist(path) : null;
  if (bytes) text = bytes.toString().split(from).join(to);
  if (PINNED.test(text)) decide("deny", `${path} would have a dated StartCalendarInterval. ${ONCE_FIX}`);
}

const input = JSON.parse(readFileSync(0, "utf8"));
const { tool_name: tool, tool_input: args = {}, cwd = process.cwd() } = input;
// A file tool's path, judged on where it really points: normalized (claude-pool/./age-identity,
// claude-pool//age-identity) and with symlinks followed.
function realPaths(path) {
  const full = resolve(cwd, path);
  try {
    return [full, realpathSync(full)];
  } catch {
    return [full]; // a path that doesn't exist yet is judged as written
  }
}
const poolPath = (path) => Boolean(path) && realPaths(path).some((p) => atOrUnderPool(p) || reachesPool(p));

// The Grep tool over a folder above the pool folder (/, /Users, ~, ~/.config) reads the key file
// too when its glob doesn't leave it out: refused when its pattern would match the key's line.
function checkSearchTool({ path, glob, pattern = "", "-i": ignoreCase }) {
  const where = path ?? cwd;
  const target = tool === "Glob" ? pattern : glob;
  if (poolPath(where) || (target && realPaths(where).some((p) => reachesPool(join(p, target)))))
    decide("deny", POOL_REFUSAL);
  if (tool === "Grep" && realPaths(where).some(ancestorOfPool) && (/AGE-SECRET-KEY/i.test(pattern) || (patternReadsKey(pattern, ignoreCase) && (!glob || globSegment(basename(glob)).test("age-identity")))))
    decide("deny", `${POOL_REFUSAL}. This search covers ${where}, which holds the pool folder, and its pattern would match the key's line: search a narrower folder, or add a glob that leaves the pool folder out.`);
}

if (tool === "Bash") checkBash(args.command ?? "", cwd);
else if (["Read", "Edit", "Write", "NotebookEdit"].includes(tool) && (poolText(args.file_path ?? args.notebook_path ?? "") || poolPath(args.file_path ?? args.notebook_path)))
  decide("deny", POOL_REFUSAL);
else if (["Read", "Edit", "Write"].includes(tool) && T9_PRIVATE.test(resolve(args.file_path ?? "")))
  decide("ask", `a private folder on ${T9} (medical or appier-archive)`);
else if (tool === "Grep" || tool === "Glob") checkSearchTool(args);
else if (OUTWARD[tool]) decide("ask", OUTWARD[tool]);
else if ((tool === "Write" || tool === "Edit") && inAgents(args.file_path ?? "")) checkPlistWrite(args);
