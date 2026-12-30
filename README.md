# dotfiles

<p align="center">
  <img src=".github/readme/hero.webp" alt="WezTerm, translucent over a misty forest, running herdr with Claude Code agents, all in Rosé Pine Moon and Maple Mono">
</p>

This is my whole Mac, written down. One command takes a brand new Mac to my exact setup:
system settings, apps, shell, terminal, and the way my coding agents work. One more command
applies every change after that.

I don't really read code anymore. I run a company, I'm in school, and most of my
software gets written by Claude Code and Codex while I steer. So this setup is less about a
perfect editor and more about making agents fast, safe and boring to run, and making the
Mac itself calm and something I never have to babysit.

This started as a copy of [Kun Chen's dotfiles](https://github.com/kunchenguid/dotfiles)
("dotfiles for agentic engineering"). The bones are his: nix-darwin plus home-manager in one
flake, the live-linked `home/` folder, one `AGENTS.md` shared by every agent. His
[walkthrough video](https://youtu.be/5N-okeDdIuI) is the best intro to the idea. Thanks, Kun.

## The look

I call it **Lilac Moon**: dark, calm and soft. Everything on screen shares one palette and
one font, and the same crescent moon shows up on the wallpaper, my desk mat and the wall.
**[See the whole setup](https://noahbrauner.com/lilac-moon/)**, from the keyboard
to the chimes.

<p align="center">
  <img src=".github/readme/palette.svg" alt="The Lilac Moon palette: love, gold, rose, pine, foam and iris, over base, surface and overlay tones">
</p>

- **[Rosé Pine Moon](https://rosepinetheme.com), made my own** in WezTerm, herdr, Claude
  Code, VS Code and the prompt: a deeper purple-grey ground, softer lilac-grey text, a quiet
  grey cursor and a lilac selection. herdr only ships Rosé Pine's main and Dawn variants,
  so its config lays Moon's colors over main.
- **[Maple Mono](https://github.com/subframe7536/maple-font)** at 14.5 pt: round and soft,
  with Nerd Font icons.
- **See-through:** [WezTerm](https://wezterm.org) at 82% opacity with a macOS blur, and
  herdr's panels transparent too, so the wallpaper's lilac moon glows through.
- **A wallpaper that follows the sun:** [`wallpaper/`](wallpaper) paints a lilac crescent
  over a pine lake in twelve frames, from midnight through dawn, day, sunset and blue hour,
  and packs them into one dynamic wallpaper. macOS shows the frame that matches where the
  sun really is, so the lake goes dark at the actual dusk, in any season. Displays standing
  side by side share one panorama (`./build.sh --span`): the pines frame the row's outer
  corners, the cabin's lamp is on the left display and the moon on the right, and the strip
  the bezels hide is left out, so the shoreline carries on across the gap. Any other display
  gets one built for its size. All on its own: plug in a new monitor and Hammerspoon has it
  wearing Lilac Moon about a minute later. `wallpaper/deskmat.py` paints the same night lake
  as the print file for the desk mat.
- **Noah's Mac in the menu bar** (the moon, [`apps/noahs-mac`](apps/noahs-mac)): my room's
  lights and automations, live from noah-os's `noah room` (the moon takes the light bars'
  color, and fills with amber during wind down), with Focus (⌃⌥F), Watch (⌃⌥W) and Party
  (⌃⌥P, once the room has it) from anywhere, the other scenes (the fun ones in a family of
  their own), Room off, Leaving, Going to bed, an hour's pause and the wake-up time (tomorrow
  half an hour either way or an hour later in one click, any minute through Pick a time); whether
  my portal is up, with Open portal and Copy link (on a Mac that doesn't serve it, the
  portal on the tailnet machine named by `portalHost` in my settings); and the wallpaper
  following the sun or held at any of its twelve times. Opening the menu checks the room, the portal and the scene
  colors again, so it never shows an old answer for long. Built from source with
  `swiftc` on every rebuild that changes it, and started at login. On a Mac without noah-os
  (my laptop), the Room section runs the same `noah room` commands on the Mac named by
  `roomHost` in my settings, over ssh. `test.sh` builds it without installing it and runs the
  room's tests against a fake `noah` (and a fake `ssh`), then the menu's and the bar guard's.
- **A bar of my own in place of the menu bar** ([`home/.config/sketchybar`](home/.config/sketchybar),
  [SketchyBar](https://github.com/FelixKratz/SketchyBar) in Lua): a translucent, blurred Lilac
  Moon band across the top that runs on around the screen as a thin frame with rounded inner
  corners, so the desktop sits inside it, with pills on the band. Every pill's popup opens as the
  pointer rests on it and hands off to the next pill's at once, as the system menu bar's menus do,
  and stays open while the pointer is in it; a click pins one ([`menus.lua`](home/.config/sketchybar/menus.lua)).
  With two displays each bar has a role ([`room.lua`](home/.config/sketchybar/room.lua)): the
  main one carries the day (what's now, exams, concerns, people, Awake, the clipboard), the
  other the machines (the pool, the Studio, the alerts), both the moon, their Spaces, Controls
  and the clock, and the app's menus ride on the display with the focused window. A popup opens
  under the pill the pointer is on, on either display (a SketchyBar patch), and the now pill
  fits its title to the room the pills either side leave.
  Nothing redraws that didn't change: every set sends only what changed, and every subscription
  adds to the others ([`api.lua`](home/.config/sketchybar/api.lua)).
  The moon (Noah's Mac's, with its menu) and any Focus, the Spaces as colored chips once there are two or more,
  the app in front and its menus: the app's own menu titles, read through Accessibility by Hammerspoon
  ([`app-menus.lua`](home/.hammerspoon/app-menus.lua)), each opening a themed copy of that menu with its
  shortcuts and submenus, whose rows press the app's own items (titles that don't fit go under ⋯; while
  names are hidden, a menu opens only on a click); in the middle, what's on now or next from my day (tomorrow's first thing once
  it's done), an exam this week and the count of concerns, quieter, and saying how old, when
  noah-os's data is old (hover for the rest); then the alerts that ask me to act, headphones, the VPN,
  Time Machine and anything else only while it has something to say, the account pool (Noah's
  Pool's panel on a click), the Studio's CPU and memory pressure, a user switcher (this Mac's accounts
  with their pictures, shown at once from the last list and refreshed behind it; a row goes straight to
  that account through Control Center's Fast User Switching panel, which Hammerspoon opens and presses,
  and the login window is the fallback), Controls
  (volume, the sound outputs with AirPlay speakers among them, Bluetooth) and the clock with seconds. It shows names and titles only while
  nothing is sharing or recording the screen, nobody is viewing this Mac through Screen Sharing and
  no display is mirrored (⌃⌥H hides them too); a call or dictation alone, with only the microphone
  or camera on, doesn't hide them. A full-screen app gets the whole screen: the band and the frame
  step aside and come back with the desktop.
  macOS's own menu bar and Dock never appear: the menu bar never hides and the bar is drawn
  over it, a solid band that covers it whole (the app menus are in the bar, and ⌘⇧/ and ⌃F2 still work), Hammerspoon
  keeps windows below the band, and ⌥⌘D brings the Dock back. On a MacBook the middle sits
  beside the notch. Three things bring the bar back: launchd starts SketchyBar again when it
  exits; Noah's Mac asks it for its band and clock every 15 seconds and restarts it through
  launchd when it stops answering, loads only half its config or its clock stops (with a
  notification, at most once a minute and five times an hour, and each step in
  `~/Library/Logs/noahs-mac.log`), and meanwhile its own moon is back in the menu bar, where I
  see it once the band is gone; and Hammerspoon restarts it through launchd when it runs but its band window is
  gone. Neither Noah's Mac nor Hammerspoon looks while the screen sleeps or is locked, nor
  Hammerspoon while a full-screen app has the screen. If one
  pill's Lua breaks, the rest still draw and a small red pill names the broken one. Every pill
  takes its insets, gaps and text sizes from `lilac.lua`. `test/run.sh` loads the whole bar
  headless against invented data in under a second (`nix flake check` runs it too), and
  `test/bar.sh` runs it as a second bar of its own, low on the screen, that touches no app, for
  `test/render.swift` to draw to a PNG with the contrast of every text and icon.
- **One sound for "something needs me":** "Lilac", two soft falling marimba notes, both
  when an agent has a question and as the Mac's alert.
- **A quiet [herdr](https://herdr.dev) sidebar:** one line per agent (a gold dot while it
  works, a soft ring when it's idle), and git's ahead/behind counts in gray instead of red.
- **Two chimes of my own** for agents in the background, made by
  [`synth.py`](home/.config/herdr/sounds/synth.py): one warm marimba note when an agent
  finishes ([listen](home/.config/herdr/sounds/done.mp3)), two notes rising like "hm?" when
  one needs me ([listen](home/.config/herdr/sounds/request.mp3)).
- **The Claude status line** says which model, which account and how full the conversation
  is. My name turns gold if the session moves to a teammate's account, and the context bar
  goes from foam to gold to rose as it fills:

<p align="center">
  <img src=".github/readme/statusline.svg" alt="The Claude status line at 18%, 63% and 91% context: the bar turns from foam to gold to rose">
</p>

## How it fits together

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/readme/fits-together-dark.svg">
    <img src=".github/readme/fits-together-light.svg" alt="flake.lock pins flake.nix, which builds configuration.nix (macOS, security, Homebrew) and home.nix (packages, shell, git, jobs); home.nix links the live files in home/">
  </picture>
</p>

[Nix](https://nixos.org) builds all of it from `flake.lock`, so every Mac I set up gets the
same versions of everything. There are two kinds of config in here:

- **Declared in Nix** (`flake.nix`, `configuration.nix`, `home.nix`). Change it, run
  `./rebuild.sh`.
- **Live files** (everything in `home/`). My actual settings files are linked straight into
  this repo, so saving one changes my Mac on the spot. No rebuild.

## What you get

Install this and you get all of it: everything on this page, from the macOS settings to the
apps, the shell, the look and the agent setup. It's built around two pieces of agent plumbing.
Both are optional, and both can be set up later:

- **A shared browser**: a Chrome with its own profile that every Claude session drives, so
  you sign in to your sites once and every agent can use them. You get one, empty and
  signed in to nothing, called Agent Browser. Mine (a work one and a personal one, and what
  each is signed in to) live in my private settings, so they aren't part of it. Add your own
  in `browsers` ([Your own settings](#your-own-settings)).
- **A Claude account pool**: [`claude-pool`](https://github.com/SwiftlyNoah/claude-pool)
  (private) moves a session to a teammate's account when yours runs low. Without access to
  it, `claude-setup` skips it, `cc` starts plain `claude` on your own login, and nothing
  else changes. Once you have access to a pool, add `claudePool` to your settings and run
  `home/bin/claude-setup` again.

What you don't get: anything in my private `local/` (my browsers and their sign-ins, my work
repos, my private notes for agents, my backup disks), and no passwords, keys or sign-ins of
any kind. Apps I installed by hand aren't in it either: Cisco Secure Client (the `vpn`
command just says it isn't installed), Amphetamine and ColorSlurp.

What's still mine until you change it ([Make it yours](#make-it-yours)): the git name and
email, the `user` in `flake.nix` (bootstrap offers to set it), my rules for agents in
`home/AGENTS.md`, and Noah's Mac, the menu bar app (its portal item looks for my own site's
server, and its Room section for my noah-os, which yours won't have).

## What's on my Mac

**macOS**: dark mode, fast key repeat, Dock and menu bar hidden (Dock on the left), Finder in
list view, tap to click, seconds on the clock, screenshots saved to Downloads, Touch ID for
`sudo`, and no "quit unexpectedly" dialogs: a notification names my Mac app that crashed
instead, never a simulator's process (`mac-crashes`, below).

**Terminal**: zsh with autosuggestions (`Ctrl-F` accepts), the
[starship](https://starship.rs) prompt, and herdr to run a bunch of agents side by side.
File paths that agents print (`lib/api/requestAPI.ts:142`) open in VS Code at that line with
`Cmd`-click (or `Shift`-click inside herdr).

**Shortcuts**:

| Type | Runs |
| --- | --- |
| `cc` | Claude Code, through the account pool when one is set up, plain `claude` otherwise (`cc <session id>` picks a session back up) |
| `claude-deepseek` | Claude Code on DeepSeek's API, for cheap agent work: no Claude account is used, and the API key lives in the Keychain (`--pro` for the bigger model) |
| `co` | Codex in full-auto mode |
| `ga`, `gc`, `gp`, `pull`, `m` | `git add .`, `git commit -m`, `git push`, `git pull`, `git switch main` |
| `mac-check` | my Mac's security checklist (below) |
| `mac-update` | update everything (below) |
| `mac-tidy` | clear what builds, browsers and agents left behind (below); `--dry-run` lists it |
| `mac-backup` | encrypted backups of what lives only on this Mac (below): `init`, `run`, `drill`, and `restic <target> ...` for anything else, such as `snapshots` or `restore` |
| `once` | run a command once at a set time: `once 2026-12-25T07:58 [--window 30m] [--label name] -- <command>`; `once list`, `once cancel <label>`. launchd has no year or month, so a plist pinned to a Day fires every month and one pinned to a Month every year: once's job checks the full date, runs within the window, then removes itself, and the hourly `once reap` reports any that failed or never ran |
| `hold` | a ledger of the things I hold back for a while, so none outlives its purpose: `hold add macos-updates --until 2w --why "waiting for 27.3" --undo "<command>"` (or `--until 2026-12-15`, `12h`, `3d`), `hold list` (past due first), `hold extend <name> --until 1w`, `hold done <name>`. Each hold is a JSON file in `~/.local/state/holds`. A daily check fails in job health while one is past due, so it reaches my phone; nothing ever runs an undo for me |
| `mac-slop` | a report of new kinds of slop on this Mac (below); `--fix` cleans its safe tier |
| `mac-disk` | free space and the biggest folders over the last week, with what grew most (below); `--sample` measures now, thinning local snapshots first when under 300 GB are free |
| `mac-fix` | first aid when a device acts up, with no time to debug: `mac-fix camera` (a camera frozen on a call), `bluetooth` (off and on again), `bluetooth pair <name>` (connects a mouse or keyboard by name, pairing it again if it must, so no pointer is needed), `bar` (restarts SketchyBar through launchd unless Noah's Mac or Hammerspoon just did, then checks on both), `audio` and `browser` (`agent-browser-doctor --fix`); `mac-fix list`. Plain output and no questions, so it works by voice and from the phone over herdr. The camera, sound and Bluetooth daemons need root: it prints the `sudo` command instead of running it, and `--sudo` runs it (sudo asks for the password). `--dry-run` shows every command and runs none, and each action is a line in `~/Library/Logs/mac-fix.log` |
| `clip` | copy text (the arguments, or stdin) to the clipboard here and on my other Macs (`clip` in my settings) over ssh, so it is on whichever Mac I'm at and my iPhone takes it from there through Universal Clipboard; `--here` or `--mbp` for one Mac, and `clip --check` says which Macs it reaches without touching any clipboard |
| `mac-crashes` | the crash reports on this Mac, counted by kind (my Mac apps, the simulators', everything else) and process name (below) |
| `studio-watch` | on the MacBook, whether the Mac Studio is gone, above all waiting at the FileVault screen after a restart (below): `status`, `enroll`, `enroll --prelogin`, `snooze 3d` (or `off`), `drill off` (or `on`) |
| `vpn` | open Cisco Secure Client's window to connect, restarting the app if it froze (it can after a login launch, with no window or menu bar icon); `vpn status`, `vpn disconnect`. `vpn connected` gives the same answer as an exit code (0 connected, 1 not, 3 can't tell) in about 15 ms, from one `ifconfig` instead of the Cisco command line, for the menu bar. You sign in yourself |
| `q1-light` | my Keychron Q1 Ultra's backlight, over USB: three Lilac Moon modes in my own deep purple (`q1-light set chill`, `press`, `ripple`), three slow classic RGB ones (`rainbow`, `rings`, `pinwheel`) and `off`, `next` and `prev`, `brightness 0-100`, and `status` (`--json` for programs, such as the room's lighting in noah-os). `q1-light bind` makes the keyboard's lighting keys (Fn+Q, Fn+A) send F19 and F20, which Hammerspoon turns into `next` and `prev`, so they step through only these modes. `restore` goes back to the lighting and keys it had before |

**The room from the mouse and Caps Lock** (Hammerspoon, [`room-input.lua`](home/.hammerspoon/room-input.lua)):
the MX Master's forward and back buttons step through the room's scenes (`noah room scene next`
and `prev`), and both pressed together start the rainbow wave across the lights and the keyboard
(`noah room effect rainbow`). Caps Lock tapped twice starts the wave too, and ends as it was;
tapped twice and followed by typing `party`, it sets the Party scene instead. Logi Options+ sends
the side buttons' Back and Forward as swipes nothing else can tell apart, so there they are set to
the keystrokes ⌃⌥⇧⌘[ and ⌃⌥⇧⌘] (without Options+, they are plain mouse buttons 4 and 5, which
work too). Either way the press is kept from the app in front, so a browser doesn't go back.
Options+'s own window opens at every login (its agent, which keeps running, starts it); Hammerspoon
quits that window for the session's first two minutes.

**Apps and tools**:

| From | Where it's declared | What |
| --- | --- | --- |
| Nix | `home.nix` | Node 24, Python 3.14 (with cryptography), uv, shellcheck, actionlint, ruff, vermin, ripgrep, fd, fzf, jq, lazygit, gitleaks, restic, blueutil, delta, git + LFS, Maple Mono |
| npm (latest, in `~/.npm-global`) | `NPM_GLOBALS` in `home/bin/mac-update` | eas-cli, firebase-tools, vercel |
| Homebrew | `brews` in `configuration.nix` | herdr, gh, age, php, CocoaPods, fastlane, OpenJDK 21, idb-companion, AXe, ffmpeg, tectonic, poppler, tidy, cliclick, terminal-notifier, xcodegen, cloudflared |
| Homebrew casks | `casks` in `configuration.nix` | WezTerm, 1Password + CLI, Chrome, VS Code, Codex, Xcodes, Proxyman, Google Cloud CLI, AltTab, Hammerspoon, Maccy, LuLu, BlockBlock, OverSight, Tailscale |
| Official installer | `bootstrap.sh` | Claude Code (it updates itself) |

> [!WARNING]
> Homebrew here runs with `cleanup = "zap"`: every rebuild **uninstalls anything that isn't
> in those lists**, data included. I learned this the hard way. Add tools to
> `configuration.nix`, never with a bare `brew install`. If you already use Homebrew, compare
> `brew leaves` and `brew list --cask` with the lists before your first rebuild.

One Node for everything: the newest LTS line (24), no version manager. Python is 3.14,
with [uv](https://docs.astral.sh/uv/) for project environments.

No Neovim. Kun's setup ships a nice one, but I never open code by hand, so my editor is
VS Code (`$EDITOR` is `code --wait`), and I read markdown in a markdown app.

## Setting up a new Mac

You need an Apple Silicon Mac (on Intel, set `system = "x86_64-darwin"` in `flake.nix`), and
run it as yourself, not with `sudo`:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/SwiftlyNoah/dotfiles/main/bootstrap.sh)"
```

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/readme/new-mac-dark.svg">
    <img src=".github/readme/new-mac-light.svg" alt="The bootstrap's nine steps, from the Command Line Tools to the screen lock, then a list of what still needs a person">
  </picture>
</p>

A new Mac has no git yet, so that first command fetches just `bootstrap.sh`. It installs
Apple's Command Line Tools (git comes with them), clones this repo to
`~/github/SwiftlyNoah/dotfiles`, and carries on from the clone. On a Mac that already has
the repo, `./bootstrap.sh` does the same. It's safe to run again if anything stops halfway.

- **Xcode:** a new Mac doesn't have it yet, so the first switch leaves out the one tool that
  needs it (idb-companion). Install Xcode with the Xcodes app (it needs your Apple ID), then
  run `./rebuild.sh` once more.
- **GitHub:** step 5 opens a browser to sign in. Every Mac makes its own SSH key for commit
  signing and registers it there, so no key ever has to travel between machines. Then it
  clones your private settings, if you have them (next section).
- **What's left** at the end needs a password or a person: FileVault, the Time Machine
  drives, Xcode, the App Store apps. Open a new terminal when it's done.

For work, `work-bootstrap` then clones each of your work repos and runs its own setup
script, which installs everything that repo needs and walks through each sign-in in the
browser. No credential files get copied between Macs.

## Your own settings

Everything personal lives outside this repo, in `local/`: a clone of a private repo of your
own named `dotfiles-local`, which bootstrap clones next to this one (step 5) and git here
ignores. Moving to a new Mac brings it along with no copying. Without one, everything runs
on [`local.example.json`](local.example.json), and copying that to `local/config.json` is a
fine way to start.

- **`config.json`**: the name and email your commits are made as (`git`: `name` and `email`;
  `null` leaves mine; `"sign": false` there leaves commits unsigned), your shared browsers (`browsers`: each one's launcher name, port,
  the `folders` whose sessions use it, `everySession` to give every session it too, as
  `<id>-browser`, and a `key` that opens it with `⌥`; `defaultBrowser` takes every other session), a `⌘⇧` key for each of your Chrome profiles
  (`chromeProfiles`: each a `key`, the Google account `email` it is signed in to, and the `name` `chrome-profiles` gives it), the repos `work-bootstrap` sets up (`workRepos`), a Claude settings
  file every session starts with (`claudeSettings`), your Claude account pool (`claudePool`:
  its GitHub `repo` and your member `name` in it; leave it `null` for none), the permission mode
  `cc` starts pool sessions in (`claudePermissionMode`, such as `"auto"`; `null` skips every
  prompt, `-d`), whether to run Noah's Mac, the menu bar app (`menuBarApp`; its room and portal
  are mine), whether Noah's Pool shows its own menu bar item (`poolStatusItem`; `false` leaves
  it to the bar's pool pill), whether herdr's server lives in the login session
  (`herdrLoginSession`, [Security](#security); `null` means yes for the account that manages the
  Mac's system and no for any other, which may be reached only over SSH: without it, herdr starts
  its server on demand, over SSH too), the dates `mac-update` leaves
  alone (`deployDays`), folders `mac-tidy` keeps a copy of on an external disk
  (`copies`: each a `from` folder and a `to` under `/Volumes`), a disk for what isn't
  expected to be used again (`archive`), the repos `repo-push` keeps pushed (`repoPush`: the
  GitHub `owner` whose repos it pushes, the `repos` it pushes, by path, the repo names to
  `skip` because their main takes pull requests only, and `meRemotes`, the repos in `~/me`, by
  path, that may have a GitHub remote; `null`, or an `owner` of `null`, pushes nothing), what
  `mac-backup` backs up and where (`backup`, below; `null` for no backups), and
  the folders whose data must never leave this Mac, where `claude-deepseek` refuses to start
  (`privateFolders`), and the folders inside them where it may run all the same
  (`deepseekFolders`), and the folders Finder's sidebar lists under Favorites, in order
  (`sidebarFolders`, a leading `~` for home; empty leaves the sidebar alone),
  the theme (`theme`: Lilac Moon is mine, so another account names another palette in
  `palette.json`, such as `"arcus"`, and its WezTerm, herdr and status line are recolored into it
  and no Lilac Moon wallpaper is built), one picture for every display (`wallpaper`, a path,
  leading `~` for home; it goes to `~/Pictures/Wallpapers/fixed.png`),
  and the ssh host whose noah-os the menu bar's Room section uses on a Mac without its own
  (`roomHost`, such as `studio`; `null` for none), and the tailnet machine whose portal it
  checks and opens (`portalHost`, its Tailscale host name; `null` for this Mac's own), the
  AirPlay speakers Controls always lists, for one reached only over a direct link that isn't
  always announced (`airPlayReceivers`, their names; `[]` for only those found), the Macs
  `clip` copies to (`clip`: each a `name`, which is its flag, such as `mbp`, its LocalHostName
  `host` and its `ssh` host; empty for this Mac alone), and
  the account the sensor log runs as (`studioSensors`: `{ "user": "<account>" }`; `null` for
  no log), the Mac that watches the Studio and how it pushes (`studioWatch`, below; `null` for
  none), and whether the fan job runs (`fanControl`). In an
  account people share, `workspaceAuthors` names each person (`people`: their name, keyed by
  the word their workspaces start with, to `name` and `email`) and the variable their SSH key
  sets (`personVariable`). On the Mac's system account, `sharedAccounts` lists other accounts
  it guards and lets in over SSH (below).
- **`CLAUDE.md`**: notes for your agents that shouldn't be public, such as what each
  browser is signed in to. `claude-setup` imports it into `~/.claude/CLAUDE.md`.

The scripts read it live; a change to `browsers` needs `./rebuild.sh`, since the Dock and
the launchd jobs come from it.

## Everyday

```sh
./rebuild.sh        # apply changes to the Nix files (Touch ID)
nix flake check     # make sure everything evaluates and passes lint, without applying
nix fmt -- *.nix    # format the Nix files
```

`nix flake check` runs gitleaks over the whole repo, shellcheck, nixfmt, deadnix and statix,
syntax checks on the zsh scripts, JSON, TOML and Lua, the zsh tests
(`home/bin/*.test.zsh`, `home/lib/*.test.zsh`), the guard hook's tests, and the Lua tests of
the bar (`home/.config/sketchybar/test/run.sh`) and of Hammerspoon's config
(`home/.hammerspoon/test/run.sh`, which loads all of `init.lua` against a stub of Hammerspoon).
GitHub Actions runs the same thing, plus a dry-run build of the whole Mac, on every push.

Two of the zsh tests drive code that could reach ssh, Tailscale, claude-pool or Apple events,
so they put themselves under `sandbox-exec` first (`home/lib/test-sandbox.zsh`): `mac-check`'s
and `studio-watch`'s. macOS refuses a sandbox inside the one nix puts every build under, so in
`nix flake check` they run in full as the nix build user instead, once their canary has proved
that user is not root or the person at the screen, has no login session, and is shut out of
every person's Library, claude-pool and state folders in `/Users`; if any of that fails, so does
the check. Nothing is skipped. In a
`nix develop` shell or under another sandbox they fail. By hand, they run sandboxed:

```sh
zsh home/bin/mac-check.test.zsh
zsh home/bin/studio-watch.test.zsh
```

## Staying up to date

There are attacks on old software every day, so everything here runs the latest version,
and nothing waits on me remembering to update it.

- **Every morning**, a launchd job upgrades Homebrew formulae and casks, the npm CLIs and
  uv's Pythons, then sends a notification saying what changed. One that fails (a cask that
  asks for my password) holds back only itself, and the notification names it.
- **Every day**, a GitHub Action moves `flake.lock` forward (Node, Python and every other
  Nix package) and Homebrew itself to its newest release, builds the whole Mac to prove it
  works, and pushes. The morning job tells me when that's waiting.
- **`mac-update`** does all of it at once: pull, rebuild (Touch ID), upgrade everything, and
  run `mac-check`.
- **Chrome** is upgraded with the shared browsers closed (`agent-browser-pause`):
  Homebrew replaces the app by deleting it, and the shared browsers once lost every sign-in
  running from under it. When another Chrome is open (mine, or a script's), the upgrade waits
  for a morning without one and the notification says so. Afterwards `agent-browser-doctor
  --fix` checks that 1Password works in each shared browser and repairs it if not.
- macOS, App Store apps and Claude Code update themselves.

The one exception is deploy days: `deployDays` in your own settings lists dates when the
morning job leaves everything alone, so a CLI can't change under a release. It catches up
the next day.

## Disk space

Builds, headless browsers and dozens of agent sessions fill a disk fast. An hourly launchd
job, `mac-tidy`, removes their leftovers once nothing has a file open in them:

- the copies of Chrome that Chrome leaves behind when automation kills it instead of
  quitting it (one per launch, hundreds a day);
- Claude Code scratchpads in `/private/tmp`, once their session has been idle for 3 days,
  and the processes such a session left running in its scratchpad after its parent died (a
  test harness's loops, a dev server);
- Xcode DerivedData for projects not built in a week, Xcode's shared module caches unused
  for a week, and packages `npx` hasn't run in a month;
- simulators for iOS versions no longer installed, and simulator runtimes no simulator uses
  (each platform's newest stays);
- the logs of the launchd jobs in `home.nix`, once one passes 10 MB: it is gzipped beside
  itself (`mac-tidy.log.1.gz`, three copies kept) and emptied in place, since launchd keeps it
  open (`home/lib/log-rotate.zsh`). Other logs in `~/Library/Logs` are left alone.

It also brings each of your `copies` up to date whenever its external disk is connected,
deleting nothing on either side, and moves Claude Code transcripts idle for two weeks to your
`archive` disk (under `Claude transcripts`), from where moving one back restores it. macOS
keeps a launchd job off external disks until the job has the removable volume permission;
until then each such disk gets one line in the log (`/Volumes/T9 not writable by this job`)
and the run fails in job health.

macOS gives that permission to the program launchd started, which for every job here is
`/bin/sh` (home-manager starts each as `/bin/sh -c "/bin/wait4path /nix/store && exec ..."`),
and allowing `/bin/sh` would let every shell script launchd runs onto every external disk. So
`mac-tidy` and `mac-backup`'s jobs run through **Mac Jobs** (`apps/mac-jobs`), a tiny app that runs one script from a
fixed list in `home/bin` (`mac-tidy`, `mac-backup`), passing on the rest of its arguments and
the script's exit status, and refuses anything else with one line. It first makes itself the
script's responsible process, as Terminal is for the commands it runs, so the permission is
the app's and nothing else's. The rebuild builds it into `~/Applications/Mac Jobs.app` with
the Xcode command line tools, signed ad hoc, and only when `main.c` or `build.sh` changed:
macOS ties the permission to the app's code, and the same source built with the same Xcode
gives the same code (`zsh apps/mac-jobs/test.zsh` checks that, and the rest).

Giving it the permission, once, after the rebuild that installs it:

1. Plug in T9 and Archive, and run mac-tidy through the app in a terminal:
   `~/Applications/Mac\ Jobs.app/Contents/MacOS/mac-jobs mac-tidy`. macOS asks whether
   "Mac Jobs" may access files on a removable volume: Allow.
2. If it didn't ask, or Don't Allow was clicked, turn on Removable Volumes under Mac Jobs in
   System Settings, Privacy & Security, Files and Folders.

It worked when that run prints no `not writable by this job` line, and after the next hourly
run (at :15) `jq .ok ~/.local/state/job-health/mac-tidy.json` says `true`. A change to
`main.c` or `build.sh` makes new code, so after the rebuild that brings one, do this again.
`mac-backup`'s nightly run, hourly catch-up and monthly drill take `app = true` in
`home.nix`, as `mac-tidy` has, so the same permission covers them; a job added later that
writes to an external disk does the same, once its script is on the app's list.

`mac-tidy` removes a fixed list. A weekly job, `mac-slop`, looks wider and changes nothing:
launch agents that can't run, that nothing declares or that keep crashing; logs over 50 MB or
growing fast; worktrees and branches merged into main, old stashes, uncommitted work left alone
and repos with no remote that `mac-backup` doesn't keep off this Mac; `node_modules`, Pods and
virtual environments in idle projects; caches over their cap; old Claude Code versions and job
temp folders; old DerivedData and unavailable simulators; an old Trash and Downloads; and
Homebrew packages, npm globals and apps the dotfiles don't declare. Each finding gets a size and
a one line recommendation in one HTML page, `~/Documents/Claude/Mac/<date time> Mac slop
report/mac-slop.html` (the newest four stay). `mac-slop --fix` then does only what the page
marks `--fix`: each cache cleaned by its own tool, Claude Code versions beyond the newest two,
finished jobs' temp folders, old DerivedData, unavailable simulators, expired `once` jobs, clean
merged worktrees and branches idle for two weeks, and `node_modules` in projects idle for two
months. It never acts in `~/coding/.swarm` (or any `~/coding/.swarm*`), `~/coding/.worktrees`,
`~/me`, Appier's repos or the live checkouts, nor on anything unmerged, uncommitted, open in a
process or named by a launch agent. When `lsof`, `plutil` or `jq` can't say what is open or what
launch agents name, it does nothing at all (no file or folder, no branch, no cleaning tool), and
the run fails in job health and exits 1, as it does when a fix fails.

A daily job, `mac-disk --sample`, records where the rest goes: the free space on `/`, the size
of `~/.claude/projects`, each folder in `~/coding` and `~/.local/state`, the caches, `~/me`
(its total only) and the Trash, and the count of local Time Machine snapshots, one line a day
in `~/.local/state/mac-disk`, kept 120 days. When it finds less than 300 GB free
(`MAC_DISK_THIN_GB`), it first thins the local snapshots, once, with
`sudo -n /usr/bin/tmutil thinlocalsnapshots / 300000000000 4` (the `AGENT_SPACE` sudoers rule
allows it without a password, and `-n` makes sudo refuse rather than ask), then measures free
space and the snapshots again. It waits for the thin at most `MAC_DISK_TIMEOUT` seconds plus
10: `timeout` sends TERM, then KILL, which ends `timeout` itself even when it can't reach
tmutil (root), and the thin writes to a file rather than a pipe, so nothing else holds the job
open; such a thin counts as timed out, and tmutil may finish it after the job. The day's line keeps both sides in `thin`; its summary says what thinning freed, or why
it failed (sudo refused, tmutil failed or timed out), which job health names without failing
the run for it. It fails in job health when free space (after any thinning, and it says so)
fell more than 50 GB in a day or is under 100 GB, naming the folders that grew most. `mac-disk`
shows the week and never thins; when free space fell by more than the folders grew, the rest
went somewhere it doesn't measure (another account, `/nix/store`, an app's container):

```text
$ mac-disk
GB                     12-04   12-05   12-06  change
free on /                618     590     522     -96
all folders measured     312     331     394     +82
local snapshots           20      21      23
~/coding/.worktrees      150     171     230     +80
~/me                      70      70      70       0
~/Library/Developer       42      42      42       0
~/Library/Caches          31      28      29      -2
~/.claude/projects        19      20      23      +4

grew most since 2026-12-04: ~/coding/.worktrees +80 GB, ~/.claude/projects +4 GB
```

## Repos on GitHub

On an account whose settings name a `repoPush.owner`, `repo-push` keeps GitHub as up to date
as this Mac every night, for the repos `repoPush.repos` lists and no others: in each one whose
origin is one of that owner's GitHub repos and nothing else (with git's own URL rewrites
applied), it fetches GitHub's main and, where the local main is ahead, pushes main and the
annotated tags on it. It never forces, never pushes another branch or uncommitted work, and
never creates a remote. A main that has diverged from GitHub's is a failure, left for you to
sort out. Repos named in `repoPush.skip` (main by pull request only, or a push to main that
deploys) are left alone, and so are dotfiles and claude-pool whatever the settings say. A repo
of the owner's in `~/coding` or `~/github` (two levels down) that the list leaves out gets a
note in the log and in job health, and is not pushed.

Nothing in `~/me` is pushed. A listed repo is refused, as a failure, when anything it has is in
`~/me`: its folder, its work tree, its git dirs, a worktree, an object store it borrows from,
a remote, or a git dir one of `~/me`'s repos uses. That is judged by device and inode, so no
spelling of the path gets past. A repo anywhere in `~/me` with a GitHub remote is a failure,
unless `repoPush.meRemotes` names it (a course repo cloned from GitHub, say): then it shows in
the log and the summary as allowed, and is still never pushed, nor is a repo elsewhere that
uses its git data. Each entry is a path (a leading `~` for home) matched by device and inode
to exactly one repo in `~/me`, so a link or another spelling names the same repo and a folder
holding repos allows none of them; an entry that is not a repo in `~/me` is a failure that
allows nothing, and a `meRemotes` that is not a list of paths stops the run.
`repo-push --dry-run` shows what it would push.

## Backups

Some folders exist only on this Mac (my notes, the repos with no remote) and must never go
anywhere in the clear, so `mac-backup` keeps encrypted restic backups of them, set in `backup`
in your own settings:

```json
"backup": {
  "host": "Noahs-Mac-Studio",
  "targets": [
    { "name": "t9", "repository": "/Volumes/T9/mac-backup/restic" },
    {
      "name": "macbook",
      "ssh": "noahs-macbook",
      "staleAfterDays": 3,
      "serve": { "host": "Noahs-MacBook-Pro-3", "key": "ssh-ed25519 AAAA... mac-backup-macbook@Noahs-Mac-Studio" }
    }
  ],
  "sources": [
    { "path": "~/me" },
    { "path": "~/Documents/Claude" },
    {
      "path": "~/.config",
      "exclude": ["claude-pool", "op", "gh/hosts.yml", "configstore", "age-identity", "*token*",
        "*secret*", "*key*", "*credential*", ".env", ".env.*", "*.pem", "*.p8", "gcloud/logs",
        "gcloud/virtenv"]
    }
  ],
  "bundles": ["~/coding"]
}
```

- **`host`** is the Mac these folders are on, by its LocalHostName (`scutil --get LocalHostName`,
  or System Settings, General, Sharing, Local hostname). My Macs share one `dotfiles-local`, so
  `./rebuild.sh` adds the jobs on that Mac only (it writes this Mac's name into the build), and
  `mac-backup` refuses to run on any other. A rebuild on a Mac that neither backs up nor serves
  a target says so, which is how a renamed Mac shows up. Without `host`, every Mac with these
  settings backs up.
- **Targets** are a list: a folder on an external disk, anything restic reaches (`sftp:`,
  `rest:`), or another of my Macs (`ssh`, below). `mac-backup init` makes each one's repository
  and a random password for it, which goes straight into the login Keychain (service
  `mac-backup-restic`, account the target's name) without passing through a command line, a
  file or a log. Copy it into 1Password once: without it, a lost Mac means a backup no one can
  open. This pipes it from the Keychain into a new 1Password item, never through the clipboard
  (where Maccy would keep it and Universal Clipboard would send it on):

  ```sh
  security find-generic-password -a t9 -s mac-backup-restic -w |
    jq -R '{title: "mac-backup t9 (restic)", category: "PASSWORD",
      fields: [{id: "password", type: "CONCEALED", purpose: "PASSWORD", label: "password", value: .}]}' |
    op item create -
  ```

- **Sources** are folders, each with `exclude` patterns for names inside it, matched in any
  case: here, the secrets in `~/.config` (logins, tokens, keys, gcloud's credentials and
  `configstore`, where firebase-tools keeps its login) and gcloud's rebuildable logs and Python.
  `bundles` are folders whose git repos with no remote go in as git bundles, once they have a
  commit, outside `.worktrees`. Rebuildable folders (node_modules, .venv, caches, build output:
  `home/lib/rebuildable.zsh`) stay out everywhere, and `~/medical` always. Sources and bundle
  folders must be in the home or on a disk in `/Volumes`; one that is `~/medical`, is inside it
  or holds it (`~`, `/`), under any name (`/System/Volumes/Data`, `/.nofollow`, a link), fails
  the run instead. Hard links and git alternates that point into `~/medical` from elsewhere are
  out of scope: nothing here looks for them. So is a disk image made from the home folder
  itself, and any other copy of `~/medical` kept at a different path on a `/Volumes` disk. A disk
  in `/Volumes` holds sources only when it is not one of macOS's own (hidden, `com.apple.*`,
  Recovery) and not a Time Machine destination.
- **Every night** (on `host`, `./rebuild.sh` adds the jobs) `mac-backup run` backs up to each
  target, then keeps 7 daily, 5 weekly and 12 monthly snapshots (a night that missed a source
  or a file keeps them all, so partial snapshots never push out whole ones). **Every hour**
  `mac-backup catch-up` does the same for each target with `staleAfterDays` whose last backup
  is 20 hours old or more (or that has none), and nothing at all for the others. Two runs never
  write to one target at once: a target another run is writing to is left to it, noted, and a
  second catch-up while one is under way does nothing. A `backup` that isn't shaped like the
  one above, or has a key it doesn't name, fails before anything runs.
  **Every month** `mac-backup drill` checks each repository, reading a different twelfth of its
  data each month, restores a random sample of files (up to 256 MB each) that haven't changed
  since the last snapshot and compares them byte for byte with the originals.
- A target that isn't mounted, isn't writable or that macOS keeps from the job (launchd jobs
  need the removable volume permission for an external disk) fails the night's job health
  with one line saying which. One with `staleAfterDays` may miss nights: while it simply isn't
  there (a disk not mounted, a Mac asleep or away, even halfway through), the night notes it
  and passes, and so does the hourly catch-up, until its last successful backup is older than
  that many days, or while it has none. Then the catch-up's job health
  (`mac-backup-catch-up`) fails, saying how old, until a catch-up gets through; the night's
  only notes it, so one job reports it. Anything else fails at once: a key refused, a
  repository missing, or a Mac that answers and turns this one away (Remote Login off, or an sshd that closes the connection because
  Remote Login's access list or macOS's login checks don't let `_macbackup` in).
  `mac-backup restic t9 snapshots` (or `restore`, `mount`) runs any restic command on a
  target, except `backup`: that goes through `mac-backup run`.

### Off site, on my other Mac

An `ssh` target is another of my Macs on the tailnet (`ssh`, its Tailscale name), which keeps
an append-only copy: `serve.host` names it by its LocalHostName, so its own `./rebuild.sh`
sets it up from the same settings. To add one:

1. Add the target without `serve` and run `mac-backup init`. It makes this Mac a key for that
   target alone (`~/.local/state/mac-backup/keys/<name>`, whose private half it never shows)
   and prints the `serve` to add. The key has no passphrase, since the nightly job has no one
   to type it, so Time Machine keeps a copy like any other file there: whoever holds it can
   only add to the append-only copy.
2. Add it, push `dotfiles-local`, and on the other Mac pull both repos and run `./rebuild.sh`.
   Remote Login must be on there (System Settings, General, Sharing).
3. Run `mac-backup init` here again: it makes the repository through the new channel and its
   password in the Keychain. Copy the password to 1Password, as above.

The other Mac lets that key in to `_macbackup`, a hidden account with no password, from a
root-owned file (`/etc/ssh/mac-backup-keys`) whose one line forces
`rclone serve restic --stdio --append-only` on the target's folder in `/var/mac-backup`, with
no shell, terminal or forwarding; restic here runs it over ssh as its rclone backend.
Snapshots go in and are read back (the drill works there too), but deleting or overwriting
anything is refused, so nights there thin nothing. This Mac, even taken over, can't delete
or change what that copy holds. It can still add to it: since it holds the password, it can
add forged snapshots (dated in the future, or later on each past day than the real one) so
that a thinning policy such as "keep 7 daily, 5 weekly, 12 monthly" keeps the forgeries and
deletes every real snapshot. That is restic's own caveat for append-only repositories, and
why the thinning below keeps every snapshot of a period rather than one per day. Only
`_macbackup` and root can write `/var/mac-backup`, so neither can my own account's SSH keys,
which this Mac holds too. It could still fill that Mac's disk.

The other Mac only needs to be awake, on any network, for a while each day: the hourly
catch-up reaches it then. A laptop asleep, lid closed in clamshell mode included, can't be
reached, so a MacBook that sleeps at night is backed up during the day while I use it, from
wherever it is. Away from the Studio, Tailscale goes through its relay at about 1.7 MB/s, so
the first backup, about 70 GB, takes some 12 hours of awake time, spread over days: each
catch-up goes on until the Mac sleeps or the connection drops, which counts as the Mac away,
and the next one continues: restic reuses what the earlier ones sent, all but their last
few minutes, whose index it had not saved yet. No run has a time limit. Until that first
backup finishes, the catch-up's job health fails, since there is none yet. After it,
`staleAfterDays` counts from the last backup that finished.

Nothing deletes there by itself, so the copy grows by each backup's new data (the
`N new (M stored)` in the job health of the run that made it; `sudo du -sh /var/mac-backup` there shows the
total). Thinning needs the repository's password, which only this Mac's Keychain and
1Password hold, so it is done by hand on the other Mac, now and then, when no backup is
running:

```sh
macbook-restic() {
  op item get "mac-backup macbook (restic)" --fields password --reveal |
    sudo -u _macbackup "$(command -v restic)" -r /var/mac-backup/macbook \
      --password-file /dev/stdin --no-cache "$@"
}
macbook-restic snapshots
macbook-restic forget --keep-within 1y --dry-run
macbook-restic forget --keep-within 1y --prune
```

`snapshots` comes first: there should be one or two snapshots a day, from this Mac's host, at
the nightly job's time or a catch-up's (40 minutes past an hour, at least 20 hours after the
snapshot before it). One dated after today, from another host, or at another time means this
Mac was taken over: then thin nothing by policy, and forget only the
snapshot IDs known to be real and old (`macbook-restic forget <id> ... --prune`).
`--keep-within 1y` keeps every snapshot from the year before the newest one, forged or not
(one dated in the future is kept and doesn't count as the newest), so no snapshot added later
can push a real one of that year out; `--dry-run` shows what would go before anything does.

The same, with `snapshots` or `restore latest --target <a folder _macbackup can write>` in
place of `forget ...`, reads it there if this Mac is lost.

A Mac that stops serving (no target names it in `serve.host`) drops the key file and the
`Match` block at its next `./rebuild.sh`, so nothing logs in, but keeps the account and its
copy. To remove them, once that copy is no longer wanted:

```sh
sudo dseditgroup -o edit -d _macbackup -t user com.apple.access_ssh
sudo dscl . -delete /Users/_macbackup
sudo dscl . -delete /Groups/_macbackup
sudo rm -rf /var/mac-backup
```

## Watching the Studio

When the Mac Studio restarts by itself (a panic, a power cut, a macOS update), it stops at the
FileVault screen, and nothing of mine runs on it until I type my password at its keyboard, so
it can't tell me. On the Mac `studioWatch.host` names (the MacBook), `studio-watch check` runs
every 5 minutes and tells my phone instead:

```json
"studioWatch": {
  "host": "Noahs-MacBook-Pro-3",
  "notify": "/Users/noahbrauner/.local/bin/claude-pool",
  "tailscale": "/usr/local/bin/tailscale"
}
```

- **What it sees.** Tailscale's own view (`tailscale status --json`) says whether the Studio's
  node is online and when it was last seen, from anywhere. At home only (this network's router
  has the hardware address it enrolled), `ssh-keyscan` of the Studio's home address shows its
  SSH server: macOS 26 and later answer SSH before the unlock when Remote Login is on, and
  that server may show other host keys or another banner. It never logs in and never sends a
  user name or password.
- **What it says.** Gone 10 minutes with the before-unlock server seen twice at home: "Studio
  waits at FileVault". Gone 30 minutes otherwise: off Tailscale, off the network, or, away from
  home, gone without a known cause. Each needs two checks in a row, at most 15 minutes apart,
  that saw the Studio offline; when they saw different things (a home address that answers
  only every other time, a router that comes and goes), the push says only what both support,
  down to "went offline", so no pattern of answers holds it back. It judges only while the
  MacBook's own Tailscale is online and it has been awake 3 minutes, so a MacBook that just
  woke or lost its network says nothing about the Studio. One push per kind per outage, at most 3, through `claude-pool remote notify`
  (claude-pool's local notices, held 23:00 to 08:00 Eastern), with a time and a cause, never a
  host name or address. `studio-watch snooze 3d` before turning the Studio off on purpose (14
  days at most; job health and mac-check say it is snoozed until it ends).
- **Setting it up**, at home: `studio-watch enroll` with the Studio up records its Tailscale
  node, home address, host keys and banner, and the router. Then restart the Studio from the
  Apple menu (not `noah restart`, which skips the FileVault screen) and run
  `studio-watch enroll --prelogin` while it waits there, which records whether the server before
  the unlock can be told apart (`distinct`: keys, banner or none): only a host key or banner
  one server shows and the other doesn't counts. With none, or an answer both could give, the
  warning at home says the Studio may be waiting at the FileVault screen. claude-pool's local
  notices must be on: `claude-pool remote local-notices on --sources studio-watch`.
- **A new Tailscale node.** If the Studio comes back as a new node (signed in again, or
  reinstalled while its old node stays listed offline), it takes that node at home only when
  it has the Studio's name, is signed in as my own Tailscale user (`enroll` picks only such a
  node too) and shows the enrolled host keys; otherwise it says the node is missing, or keeps
  watching the old one, until I run `studio-watch enroll` again. With the old node still listed
  under the same name, `enroll` takes the one that is online; when it can't tell, it names each
  by its Tailscale DNS name, for `--peer`.
- **When it can't watch.** Each way it goes blind fails its job health and mac-check's Studio
  watch line: not enrolled, the Studio's node gone, its host key changed, its home address
  silent while it is up, the tailscale command failing, the MacBook's own Tailscale signed out,
  stopped or offline for an hour awake, or judging too seldom to pair two checks
  (`cannot-judge`; a sleep never counts, and it pushes only from a check an hour into such a
  spell), a failed drill, and the push path broken or
  no phone with push. All but the last two also send "Studio watch needs a look" once a week
  when they last a day; those two can't push, so they show only in job health, mac-check and
  `studio-watch status`. On
  the first Sunday of each month, from 19:00 (or, missed then, later that month between 08:00
  and 21:00), it sends one notice and checks that APNs took it within 2 hours, the one proof
  that a warning would reach me (`studio-watch drill off` stops it). `studio-watch status`
  shows all of it.
- **What it can't do.** Nothing is sent while the MacBook sleeps; a warning still due comes
  about 13 minutes after it wakes, with the true start time. It assumes the Studio never sleeps
  (`pmset sleep 0`).

## Security

My Mac does company work, so it gets the device rules a security review expects from any
laptop that touches company data, and a way to prove them:

```text
$ mac-check
PASS  FileVault: FileVault is On.
PASS  Firewall: Firewall is enabled. (State = 1)
PASS  Screen lock: display sleeps after 5 min idle, password asked at once
PASS  Automatic updates: check, download, security responses and macOS installs on
PASS  Time Machine: last backup 2026-10-26 (0 days ago)
PASS  Disk space: 75% used
PASS  Touch ID for sudo: on
PASS  Commit signing: commit.gpgsign=true, key present
PASS  Chrome extensions: profile installed
PASS  herdr server: pid 4242, in the login session, run by the herdr-server login agent
PASS  Notifications: terminal-notifier may alert (banners)

mac-check 2026-10-26 21:00 on Noah's MacBook Pro: 11/11 pass
```

The last line is made to be pasted as evidence. It runs every night, and stays quiet unless
something fails. Notifications fail too when macOS has muted terminal-notifier, since every
job here alerts through it. On the Mac that watches the Studio, a twelfth line, Studio watch,
fails when studio-watch's job isn't loaded or its last run exited with an error (checked even
right after a wake, when mac-check runs if the Mac slept through 21:00), or its job health is
missing, failing, or more than an hour old once the Mac has been awake 15 minutes.

Every scheduled job (`mac-check`, `mac-tidy`, `mac-disk`, `mac-crashes`, `mac-update`, `mac-slop`,
`repo-push`, `mac-backup`, `agent-browser-doctor`, `once`, `hold`, `studio-watch`) also leaves its last result in
`~/.local/state/job-health/<job>.json` (`home/lib/job-health.zsh`): whether it passed, a
one-line summary, since when it has been failing, and how often it runs, so anything watching
the Mac can tell a failing job, or one that stopped, without reading logs.

macOS's "quit unexpectedly" dialogs are off (`com.apple.CrashReporter` in `home.nix`): macOS
shows one for any app that crashes and can't leave any out, and the iOS simulators' own apps
(PosterBoard and others) crash dozens of times a day while agents run tests. In their place a
launchd job, `mac-crashes --notify`, runs whenever a crash report lands in
`~/Library/Logs/DiagnosticReports`, and nightly: it posts one notification for each of my Mac
apps with a new report (a click opens it in Console), and none for a simulator's process, a
command line tool or a daemon. Its job health holds the last day's counts. `mac-crashes`
counts the reports there by kind and process name:

```text
$ mac-crashes
212 crash reports in ~/Library/Logs/DiagnosticReports: 1 app, 9 other, 202 simulator
app            1  WezTerm
other          5  swift-frontend
other          4  node
simulator    150  intelligencetasksd
simulator     52  PosterBoard
```

Three of Objective-See's tools watch what the checks can't: LuLu asks before an app
connects somewhere new, BlockBlock speaks up when something installs itself to run in the
background, and OverSight tells me when the mic or camera turns on.

Everything it checks is declared in `configuration.nix` and `home.nix`, except FileVault and
the screen lock, which macOS only turns on with a person's password (bootstrap asks). On top
of that:

- **Every commit is signed** with this Mac's SSH key, so GitHub marks them Verified.
- **Every repo's pre-commit runs [gitleaks](https://github.com/gitleaks/gitleaks)**, so a key
  or token never makes it into a commit. That comes from one hooks dispatcher
  (`home/.config/git/hooks/dispatch`) that then runs the repo's own hooks, so per-repo
  hooks and Git LFS keep working.
- **Agents get shared browsers** with their own Chrome profiles, never my personal one
  (more below).
- **herdr's server runs in my login session.** Every pane inherits its server's session, and
  a server herdr starts over SSH (the MacBook's herdr attaching first after a restart) leaves
  them all without the login keychain, gh or Touch ID for sudo. So the `herdr-server` login
  agent starts it at login: a crash starts it again, and `herdr server stop` stops it for good.
  SSH never starts one: before the MacBook's herdr attaches, or plain `herdr` runs,
  `herdr-server ensure` starts the agent's server, and with nobody logged in at the screen it
  refuses and says so. If a server runs outside the login session anyway, mac-check fails and
  each of its panes' prompts says `herdr outside the login session`. A rebuild never restarts
  it: a change to the agent applies at the next login. A logout stops it, saving the layout,
  and the next login brings it back. Another account on the Mac gets all this only with
  `"herdrLoginSession": true` in its settings, since nobody may ever log in at its screen.

## Claude Code

- **`home/AGENTS.md`** is how I want every agent to behave (no em dashes, American spelling,
  reproduce bugs end to end before fixing them, and more). Codex and opencode read it
  directly. Claude reads it through `~/.claude/CLAUDE.md`, a file that lives only on my Mac,
  imports this one, and holds the parts that shouldn't be public.
- **The account pool**: [`claude-pool`](https://github.com/SwiftlyNoah/claude-pool)
  (private) runs sessions on my own seat, with backup accounts for when I run out, and shows
  every account's usage in a menu bar app. `home/bin/claude-setup` installs it when your
  settings name one (`claudePool`) and your GitHub account can read it, and saves the flags
  `cc` starts with. Without one it skips that step, and the rest works the same.
- **`home/bin/claude-setup`** also writes `~/.claude/CLAUDE.md` (importing
  `home/AGENTS.md`), registers the shared browser, turns Claude in Chrome off (sessions use
  the shared browser instead), and registers Figma's MCP server
  (`https://mcp.figma.com/mcp`), so any session can read and edit Figma files. Figma asks you to sign in the first time a
  session uses it (`/mcp`); until then it does nothing.
- **The shared browsers**: `home/bin/agent-browser-mcp` connects Google's
  [Chrome DevTools MCP](https://github.com/ChromeDevTools/chrome-devtools-mcp) to a Chrome
  with its own profile, so every agent session, on any account, drives the same signed-in
  browser and I sign in to things once, by hand. There can be one per part of your life,
  and the session's folder picks one: say, a work browser for sessions in your work repos,
  and a personal one for everything else (`browsers` in your own settings). That keeps one
  context's sign-ins away from agents doing another's work, and each Google account in its
  own browser. 1Password fills passwords, only after I approve with Touch ID. A launchd job keeps each Chrome running (and relaunches it after Chrome updates
  itself); the profiles are readable only by me and kept out of Time Machine. Both are
  defined in `home/lib/agent-browser.zsh`, and each can have its own Chrome color, from a
  `#RRGGBB` line in `~/.config/agent-browser/<name>/theme-color` (and `theme-variant`: `vibrant`
  and `light` make it show, since Chrome mutes it to near gray in dark mode). They run windowed but
  hidden, and open agents' pages behind my apps, so they never take focus. Each has a
  launcher in the Dock that shows it at once, on the tab an agent used last, and
  Hammerspoon hides it again when I'm done. A session's pages close a few minutes after it
  ends (`home/lib/agent-browser-mcp/own-pages.mjs`), unless it's back by then (a pool
  switch restarts it); pages it didn't open stay. When Chrome restarts, each session keeps
  its tabs. `agent-browser-doctor` checks that 1Password works in each one (`--fix`
  restarts one whose 1Password Chrome disabled as corrupt, which reinstalls it).
- **Hooks**: `guard.mjs` has a session check with me before what can't be undone,
  whatever the permission mode: sending or forwarding mail, trashing mail, events or Drive
  files, sharing a Drive file, a force push to main, deleting a repo, `rm -r` on my home
  folder or a folder directly in it, erasing a disk. When I asked for it, that's one click.
  It refuses a launchd plist pinned to a day, which would fire again every month, or to a
  month, every year: a recurring job belongs in `home.nix`, a one-shot job goes through `once`.
  `auto-accept.sh` approves tool calls while a session is in accept-edits mode.
  `herdr-cc-resume.sh` makes herdr bring Claude panes back through `cc`. herdr installs its
  own hook beside them (`herdr integration install claude`) and owns that entry in
  `settings.json`.

> [!CAUTION]
> Agents that drive a signed-in browser can do whatever those accounts can. The debugging
> port has no password, so anything running on the Mac could drive it, and a web page that
> talks an agent into something gets to use those sign-ins. What actually limits the damage
> is how much those accounts can do: give them the least access the work needs, and
> two-step sign-in everywhere.

## Two people, one Mac

A friend can have their own account on a Mac this repo already runs, with all of this in it:
the shell, `cc` and the pool, WezTerm and herdr, a shared browser of their own, and the macOS
settings. They run the same bootstrap command in their own account. Since gh is already on the
Mac, it signs them in to GitHub first and clones their `dotfiles-local` (or makes one from the
example, with their GitHub name on their commits), so even the first switch runs on their own
settings. It opens System Settings at Full Disk Access for their terminal, ends with what only
they can do (their sign-ins, Accessibility, a Tailscale share), and offers to log out, which
the Dock and menu bar need.

- **One account manages the system**: the one whose darwin switch built it (the primary user,
  `home/bin/mac-system-owner`). Homebrew, the apps, the firewall and the Dock's pinned apps
  are that account's. In any other account, `rebuild.sh` applies only `home.nix` (the
  standalone `homeConfigurations.<user>` in `flake.nix`), as that person, with no sudo, so it
  can never replace the system with another copy of the config. `mac-update` there upgrades
  only that person's npm CLIs and Pythons, `mac-tidy` leaves the shared simulator runtimes
  alone, and Tailscale isn't opened there, since its menu could sign the whole Mac out.
- **New tools for everyone** go in `configuration.nix` from the system's account, as always.
- **Each account's shared browser needs its own port** (`browsers` in its settings). The system
  account's browsers can be driven by anything that reaches their port, so pf lets only that
  account connect to them, or listen on them (`account-guard` in `configuration.nix`).
- **Tailscale signs in the whole Mac**, to the system account's tailnet. A friend reaches the
  Mac from their own phone or laptop through a machine share (the Mac's Share button in
  Tailscale's admin console): it keeps its tailnet name and address, which is what
  `claude-pool remote pair` hands their phone, and they see nothing else on that tailnet.
  `account-guard` stops other accounts from starting connections into the tailnet, so their
  agents can't reach the owner's other devices; connections coming in still work.
- **Keep your home folder owner only** (`chmod 700 ~`): macOS makes it readable by every
  account in `staff`. An admin account can still read everything with sudo, so give a friend a
  Standard account unless they need to manage the Mac.
- **An account people share** (two people's company work, say) is one more account set up the
  same way, plus a line in `sharedAccounts` in the system account's settings: its `user`, its
  browsers' `browserPorts`, which pf then keeps from every other account, the system's too, the
  tailnet addresses it alone may reach (`tailnetAllow`, empty for none), and `ssh` with the
  variables its keys may set (`environment`). sshd then takes every account's keys from
  `/etc/ssh/shared_keys.d/<user>`, root-owned files no account can change, except the
  accounts named in `sshOwnKeys` (and the system's), which keep their own
  `~/.ssh/authorized_keys`: failing closed, since macOS takes any spelling of an account's
  name. A key there can say who is connecting (`environment="ARCUS_PERSON=ryan"`), for commits
  only: the account can set that itself. In that account's own settings, `workspaceAuthors`
  makes each commit that of the person whose herdr workspace it comes from: `herdr-workspace ryan
  desk` makes "ryan · desk", and its shells commit as Ryan. A workspace named for no one
  commits as the account's own `git` identity, and `herdr-workspace` refuses to make one.
  Everything signed in there is everyone's who has a shell there:
  - **Claude**: signed in to one person's account, its sessions would get that person's
    claude.ai connectors (mail, calendar, files). `"claudeAiConnectors": false` in the shared
    account's settings keeps them out (`ENABLE_CLAUDEAI_MCP_SERVERS=false` in every shell; set
    it `true` and `./rebuild.sh` to have them). A switch, not a lock: anyone there can turn it on.
  - **1Password**: sign it in as a guest who holds only the vault the agents need, never as a
    person's own account, which would hand every session there that person's vaults.
    For the CLI, a service account scoped to the vaults the agents need: its token in the account's login
    keychain, named by `"opServiceAccount"` in its settings, and every shell exports it as
    `OP_SERVICE_ACCOUNT_TOKEN`, so `op` never waits for someone to click Authorize.
  - **GitHub**: a deploy key per repo, which can push. "Pull requests only" holds only where the
    repo's branch protection enforces it; on a free organization's private repo it can't, so
    there it is a convention.
- **Chrome is one app for the whole Mac**: the morning upgrade waits while another account's
  Chrome runs (it says whose), since replacing it would cost that Chrome its sign-ins. A
  friend logging out when they leave lets it go ahead.
- **What the Mac is doing, for both of you**: with `studioSensors` in the system account's
  settings, a job ([`apps/studio-sensors`](apps/studio-sensors)) logs
  [macmon](https://github.com/vladkens/macmon)'s readings every 10 seconds as the account it
  names, from boot: power, CPU and GPU load, memory pressure, temperatures, how much each
  account is using, and the network (each port's throughput, which one carries the internet,
  latency and loss to the gateway and the internet, and when any of that changes). `studio-stats` shows them (`--json`, `--day`, `--watch`), on the Mac itself
  or from any other Mac over ssh, so either of you can see what there's room to run.
- **The fans, by hand for a while**: with `fanControl` in the system account's settings, a root
  job ([`apps/fan-control`](apps/fan-control)) sets the Mac's fans through the SMC from a one-line
  request that only that account can write. `fan-speed 60 1h` runs them at 60% of their top
  speed for an hour, `fan-speed auto` hands them back, and the bar's Studio pill does the same
  with a slider. They never go below their minimum, and go back to macOS's own curve when the
  time runs out, the CPU passes 90°C or the temperature reading goes stale.

## Make it yours

Fork it, then:

- **`local/`**: your own settings (above). Start from `local.example.json`, and make it a
  private `dotfiles-local` repo so your next Mac gets it too.
- **`flake.nix`**: `user` and `system` (`bootstrap.sh` offers to set `user` for you). Adding a
  second Mac is one `mkMac` line there.
- **`home.nix`**: the git name and email are mine.
- **`home/AGENTS.md`**: my rules for agents. Rewrite them.
- **`configuration.nix`**: the Homebrew lists and the Dock. Read the zap warning above
  first.
- **The account pool**: leave `claudePool` out of your settings unless you have one.
  `claude-setup` then skips it, and `cc` is plain `claude`.

## When something goes wrong

- **`brew bundle failed!` with a `bootsnap` error**: Homebrew sometimes deletes its own cache
  in the middle of an install. The package is usually fine (`brew list --versions <name>`).
  Run `./rebuild.sh` again.
- **`repository path ... is not owned by current user`**: shouldn't happen anymore.
  `rebuild.sh` uses a `path:` flake reference because the switch runs as root and git
  refuses to read a repo root doesn't own.
- **`nix` or `claude` not found right after bootstrap**: open a new terminal.
- **herdr says the Claude integration is outdated** (`herdr integration status`): run
  `herdr integration install claude`.
- **Inside herdr, gh's token reads as invalid, the keychain says "User interaction is not
  allowed", or sudo skips Touch ID**: its server runs outside the login session (mac-check's
  herdr server line says so). Run `herdr server stop` (it ends every pane; herdr brings the
  layout back), then `herdr` in a new WezTerm window, which starts the login agent's server.
- **Mac App Store apps**: not managed here. Homebrew's `mas` support kept breaking rebuilds,
  so I install those by hand.

## Map

```
flake.nix                 inputs, my user and platform, mkMac, lint and test checks, formatter
configuration.nix         nix-darwin: the Mac's own settings, security, firewall, Homebrew, the Dock's apps
home.nix                  home-manager: your macOS settings, packages, shell, git, live links, launchd jobs
bootstrap.sh              new Mac to done
rebuild.sh                apply the config (the first time too)
local.example.json        the format of your own settings (local/, ignored here)
palette.json              Lilac Moon's colors, the one source (palette.py checks the configs)
wallpaper/                the dynamic wallpaper and the desk mat's print file
apps/noahs-mac/           Noah's Mac, the menu bar app (build.sh builds and installs it, test.sh tests it)
apps/mac-jobs/            Mac Jobs, the app mac-tidy and mac-backup run through to write to external disks (build.sh, test.zsh)
home/
  AGENTS.md               rules for every coding agent
  .claude/                Claude Code settings, hooks and status line
  .config/git/hooks/      the hooks dispatcher (gitleaks, then the repo's own hooks)
  .config/wezterm/        WezTerm
  .config/herdr/          herdr's config and chimes (its runtime files aren't tracked)
  .hammerspoon/           app hotkeys (⌘⇧ A Chrome, D Messages, X Xcode, C Claude, W WezTerm, + your profiles; ⌥ + your browsers' keys),
                          room-input.lua: the room from the mouse's side buttons and Caps Lock; test/run.sh tests init.lua
  bin/                    mac-check, mac-update, mac-tidy, mac-slop, mac-disk, mac-crashes, github-setup, claude-setup,
                          mac-system-owner, agent-browser-mcp, agent-browser-chrome, agent-browser-pause,
                          agent-browser-doctor, work-bootstrap, vpn, herdr-workspace, herdr-server,
                          once, hold, repo-push, studio-watch
  lib/agent-browser.zsh   the shared browsers: ports, profiles, how Chrome starts
  lib/herdr-session.zsh   whether the herdr server runs in the login session
  lib/local-config.zsh    reads your own settings
  lib/job-health.zsh      each scheduled job's last result, in ~/.local/state/job-health
  lib/test-sandbox.zsh    runs a test under sandbox-exec (in a nix build, as a build user it proves reaches no one), so a forgotten stub can't reach ssh, Tailscale or Apple events
  lib/workspace-author.zsh commits as the person a shared account's workspace names
  lib/agent-browser-mcp/  the browser server's npm pin
docs/                     forwards the old GitHub Pages link to noahbrauner.com/lilac-moon
.github/                  CI, the daily flake.lock update, Dependabot, README images
```
