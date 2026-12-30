{
  config,
  lib,
  pkgs,
  user,
  localConfig,
  # This Mac's LocalHostName, or null (flake.nix).
  hostName,
  # Whether this account manages the Mac's system too (flake.nix): false for an account on a
  # Mac whose system another account manages.
  systemOwner,
  ...
}:

let
  # Live links into this repo (through the ~/.dotfiles link rebuild.sh maintains), so
  # editing a file here changes the running config at once, with no rebuild.
  live = path: config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/${path}";

  # Every hook name git knows, each pointing at the one dispatcher.
  gitHooks = [
    "applypatch-msg"
    "commit-msg"
    "post-applypatch"
    "post-checkout"
    "post-commit"
    "post-merge"
    "post-rewrite"
    "pre-applypatch"
    "pre-auto-gc"
    "pre-commit"
    "pre-merge-commit"
    "pre-push"
    "pre-rebase"
    "prepare-commit-msg"
    "push-to-checkout"
  ];
  # Commits are made as the `git` name and email in your own settings, or mine.
  git = if (localConfig.git or null) == null then { } else localConfig.git;
  gitName = git.name or "SwiftlyNoah";
  email = git.email or "devnoahapps@gmail.com";
  # Commits are signed with this Mac's SSH key unless your settings say `"sign": false` (an
  # account people share, whose commits go through pull requests instead).
  signCommits = git.sign or true;
  # In an account people share, each person's name and email, keyed by the name their herdr
  # workspaces start with, and the variable their SSH key sets (home/lib/workspace-author.zsh).
  workspaceAuthors = localConfig.workspaceAuthors or null;
  workspacePeople =
    if workspaceAuthors == null then
      { }
    else
      lib.mapAttrs (
        person: author:
        assert lib.assertMsg (
          builtins.match "[a-z][a-z0-9_-]*" person != null
        ) "workspaceAuthors: people are named in lowercase letters, digits, - and _";
        "${author.name} <${author.email}>"
      ) workspaceAuthors.people;
  workspacePersonVariable =
    let
      variable = if workspaceAuthors == null then null else workspaceAuthors.personVariable or null;
    in
    if variable == null then
      "WORKSPACE_PERSON"
    else
      assert lib.assertMsg (
        builtins.match "[A-Z][A-Z0-9_]*" variable != null
      ) "workspaceAuthors.personVariable must be a variable name";
      variable;
  menuBarApp = (localConfig.menuBarApp or true) != false;
  # herdr's server runs in the login session (home/bin/herdr-server), and SSH never starts one.
  # Only the account that manages the Mac's system (its primary user, the flake's `user` in the
  # darwin switch) does so by default: another account here (the shared arcus one, a friend's,
  # which apply homeConfigurations) may be reached only over SSH, with nobody logging in at its
  # screen, and there herdr starts its server on demand, from SSH too, as it does on its own.
  # `"herdrLoginSession"` true or false in the local config decides it for any account.
  herdrLoginSession =
    let
      setting = localConfig.herdrLoginSession or null;
    in
    if setting == null then systemOwner else setting != false;
  # Noah's Pool's own menu bar item; false hides it (the app keeps running, and the Lilac Moon
  # bar's pool pill opens it). Per account, since other pool members keep theirs.
  poolStatusItem = (localConfig.poolStatusItem or true) != false;
  # Mac Jobs (apps/mac-jobs): a launchd job with `app = true` runs through it, so the job's
  # removable volume permission is the app's rather than /bin/sh's.
  macJobs = "${config.home.homeDirectory}/Applications/Mac Jobs.app/Contents/MacOS/mac-jobs";
  # Lilac Moon is my own. Another account wears another palette from palette.json with
  # `"theme"` in its local config (the shared arcus account: "arcus"): its WezTerm, herdr and
  # status line are copies recolored by palette.py, rebuilt when the originals change, and no
  # Lilac Moon wallpaper is built there. `"wallpaper"` gives the account one picture of its
  # own for every display (wallpaper/new-displays.sh), linked live from where it lives.
  theme = localConfig.theme or "lilac-moon";
  lilacMoon = theme == "lilac-moon";
  palettes = builtins.fromJSON (builtins.readFile ./palette.json);
  themed =
    assert lib.assertMsg (
      lilacMoon || (builtins.hasAttr theme palettes && theme != "moon" && theme != "dawn")
    ) "theme: \"lilac-moon\" or another palette in palette.json, not \"${theme}\"";
    path:
    if lilacMoon then
      live path
    else
      pkgs.runCommand (baseNameOf path) { } ''
        ${recolor "${./. + "/${path}"}"} > $out
      '';
  # A folder the same way, file by file, for a config linked as a whole folder: an account that
  # switches theme keeps its link where it was (a file link in its place would be written
  # through the old folder link, into the repo).
  themedFolder =
    path:
    if lilacMoon then
      live path
    else
      pkgs.runCommand (baseNameOf path) { } ''
        mkdir $out
        for f in ${./. + "/${path}"}/*; do ${recolor "$f"} > "$out/$(basename "$f")"; done
      '';
  recolor =
    file: "${pkgs.python3}/bin/python3 -I ${./palette.py} --recolor ${theme} ${file} ${./palette.json}";
  wallpaper = localConfig.wallpaper or null;
  # Whether this Mac runs mac-backup: `backup` is set, and its `host` is this Mac, or it names
  # none and this Mac serves none of its targets. Every Mac shares one dotfiles-local
  # (configuration.nix serves its ssh targets).
  backup = localConfig.backup or null;
  isThisMac =
    name: hostName != null && builtins.isString name && lib.toLower name == lib.toLower hostName;
  # Whether this Mac watches the Studio (home/bin/studio-watch): `studioWatch.host` names it.
  studioWatchHere = isThisMac ((localConfig.studioWatch or null).host or null);
  backupHere =
    backup != null
    && (
      if (backup.host or null) == null then
        !builtins.any (target: isThisMac (target.serve.host or null)) (backup.targets or [ ])
      else
        isThisMac backup.host
    );
  trackpad = {
    Clicking = true; # tap to click
    FirstClickThreshold = 0; # a light click
    SecondClickThreshold = 0;
  };
in

{
  home = {
    username = user;
    homeDirectory = "/Users/${user}";
    stateVersion = "24.11";

    packages = with pkgs; [
      ripgrep # fast search
      fd # fast find
      fzf # fuzzy finder
      jq # JSON on the command line
      lazygit
      gitleaks # secret scanning, in every repo's pre-commit
      restic # encrypted backups (home/bin/mac-backup)
      blueutil # Bluetooth power and pairing (home/bin/mac-fix); the bar has the same one
      nodejs_24 # Node: the newest LTS line, for every project
      # python3: the newest release. cryptography is for claude-pool's site tests (scripts/check.sh
      # fails when they skip without it).
      (python314.withPackages (ps: [ ps.cryptography ]))
      uv # Python versions and project environments
      shellcheck # claude-pool's scripts/check.sh lints with it
      actionlint # claude-pool's scripts/check.sh lints with it
      ruff # claude-pool's scripts/check.sh lints with it
      vermin # claude-pool's scripts/check.sh lints with it
      maple-mono.NF # the font everything renders in: soft and round, with icons
      sketchybar-app-font # the bar's app glyphs, one per app, in the bar's own color
    ];

    # Commit messages, lazygit and anything else that asks for an editor open VS Code.
    sessionVariables = {
      EDITOR = "code --wait";
      # `npm install -g` can't write into the read-only Nix store, so global CLIs live here.
      # mac-update keeps them at their latest release.
      NPM_CONFIG_PREFIX = "${config.home.homeDirectory}/.npm-global";
    }
    # `"claudeAiConnectors": false` keeps the claude.ai connectors of the account Claude Code is
    # signed in to (mail, calendar, files) out of every session here: for an account people share
    # that is signed in to one person's Claude. A switch for sessions, not a lock: anyone with a
    # shell here can turn it back on (ENABLE_CLAUDEAI_MCP_SERVERS=true), and the sign-in still
    # carries those connectors.
    // lib.optionalAttrs ((localConfig.claudeAiConnectors or true) == false) {
      ENABLE_CLAUDEAI_MCP_SERVERS = "false";
    };
    # Where the Claude Code native installer puts `claude` (and claude-pool its own
    # command). Dropping this makes `claude` vanish from every new shell. It lives here
    # because ~/.zshrc is a read-only Nix store link that nothing can append to.
    sessionPath = [
      "${config.home.homeDirectory}/.local/bin"
      "${config.home.homeDirectory}/.dotfiles/home/bin" # mac-check, mac-update, claude-setup
      "${config.home.homeDirectory}/.npm-global/bin"
    ];

    file =
      lib.mapAttrs (_: path: { source = themed path; }) {
        # The config, not the folder: herdr keeps its sockets, logs and sessions beside it,
        # which belong to this Mac, not to the repo.
        ".config/herdr/config.toml" = "home/.config/herdr/config.toml";
        # Claude Code's status line (home/.claude/settings.json runs it from here).
        ".claude/statusline.sh" = "home/.claude/statusline.sh";
      }
      // lib.mapAttrs (_: path: { source = live path; }) {
        ".config/herdr/sounds" = "home/.config/herdr/sounds";
        # The Mac's alert sound, the same "Lilac" as herdr's agent-needs-me chime (synth.py).
        "Library/Sounds/Lilac.aiff" = "home/Library/Sounds/Lilac.aiff";
        # VS Code writes here when a setting changes in its UI: those land in the repo too.
        "Library/Application Support/Code/User/settings.json" = "home/vscode/settings.json";
        # The file, not the folder: Hammerspoon keeps its Spoons beside it.
        ".hammerspoon/init.lua" = "home/.hammerspoon/init.lua";
        ".claude/settings.json" = "home/.claude/settings.json";
        # One file at a time: herdr-agent-state.sh beside these is herdr's (herdrClaudeHook).
        ".claude/hooks/auto-accept.sh" = "home/.claude/hooks/auto-accept.sh";
        ".claude/hooks/herdr-cc-resume.sh" = "home/.claude/hooks/herdr-cc-resume.sh";
        # Codex and opencode read this directly. Claude reads it through ~/.claude/CLAUDE.md,
        # a file of this Mac's own (see home/bin/claude-setup), which imports it.
        ".codex/AGENTS.md" = "home/AGENTS.md";
        ".config/opencode/AGENTS.md" = "home/AGENTS.md";
      }
      // lib.genAttrs (map (hook: ".config/git/hooks/${hook}") gitHooks) (_: {
        source = live "home/.config/git/hooks/dispatch";
      })
      // {
        # What wallpaper/new-displays.sh reads: the theme, and the account's own picture.
        ".config/dotfiles/theme".text = theme;
        # The folder, as it always was: see themedFolder.
        ".config/wezterm".source = themedFolder "home/.config/wezterm";
      }
      // lib.optionalAttrs lilacMoon {
        # The Lilac Moon bar's Lua (programs.sketchybar below runs it).
        ".config/sketchybar".source = live "home/.config/sketchybar";
      }
      // lib.optionalAttrs (wallpaper != null) {
        "Pictures/Wallpapers/fixed.png".source = config.lib.file.mkOutOfStoreSymlink (
          if lib.hasPrefix "~/" wallpaper then
            config.home.homeDirectory + lib.removePrefix "~" wallpaper
          else
            wallpaper
        );
      };
  };

  # `bar off` and `bar on` (bar.nix).
  imports = [ ./bar.nix ];

  # The Lilac Moon bar: SketchyBar, configured in Lua (home/.config/sketchybar, linked live
  # above), started at login and kept running. It's drawn over the menu bar, which macOS never
  # hides (_HIHideMenuBar), so the menu bar is never seen. The app font's icon map sits beside
  # its config, where items/front_app.lua finds it. Lilac Moon accounts only: another theme
  # keeps macOS's own menu bar and Dock.
  programs.sketchybar = {
    enable = lilacMoon;
    # Patched so the bar goes from one whole picture to the next: no squeezed text as a pill
    # changes width, no white frames, and a popup that appears whole (the patch says how). And with
    # two displays, a popup opens under the pill the pointer is on, not on the display with the
    # focused window (sketchybar-popup-follows-pointer.patch).
    package = pkgs.sketchybar.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        ./patches/sketchybar-staged-frames.patch
        ./patches/sketchybar-popup-follows-pointer.patch
      ];
    });
    configType = "lua";
    sbarLuaPackage = pkgs.sbarlua;
    extraPackages = [
      pkgs.jq
      pkgs.blueutil # the headphones pill and Controls' Bluetooth
      pkgs.switchaudio-osx # Controls' sound outputs
    ];
  };
  xdg.configFile."sketchybar-app-font/icon_map.lua" = lib.mkIf lilacMoon {
    source = "${pkgs.sketchybar-app-font}/lib/sketchybar-app-font/icon_map.lua";
  };

  # The shared browsers' launcher apps, rebuilt when their icons change. On every switch,
  # since the icons live outside this repo (~/.config/agent-browser).
  home.activation.agentBrowserLaunchers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${config.home.homeDirectory}/.dotfiles/home/bin/agent-browser-launchers
  '';

  # Noah's Mac, the menu bar app (apps/noahs-mac), built from source when it changed and
  # installed to ~/Applications before its launch agent loads. Off with `"menuBarApp": false`
  # in your own settings (its room and portal are mine).
  home.activation.noahsMac = lib.mkIf menuBarApp (
    lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
      run ${config.home.homeDirectory}/.dotfiles/apps/noahs-mac/build.sh
    ''
  );

  # Mac Jobs (apps/mac-jobs), built only when its source changed: macOS ties the removable volume
  # permission to the app's code, so an unchanged app keeps it. Installed before the launch
  # agents that run through it load.
  home.activation.macJobs = lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
    run ${config.home.homeDirectory}/.dotfiles/apps/mac-jobs/build.sh
  '';

  # Personal Chrome (apps/personal-chrome) is the default browser: it hands each link to my own
  # Chrome, never to a shared browser's (they are Chrome too, so macOS would pick any running
  # one while mine is closed). Built when it changed; macOS asks once to confirm the switch.
  home.activation.personalChrome = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${config.home.homeDirectory}/.dotfiles/apps/personal-chrome/build.sh
    run /usr/bin/osascript -l JavaScript -e '
      ObjC.import("CoreServices");
      const app = "com.noahbrauner.personal-chrome";
      const current = (ref) => ref ? ObjC.unwrap(ObjC.castRefToObject(ref)).toLowerCase() : "";
      for (const scheme of ["http", "https", "mailto"])
        if (current($.LSCopyDefaultHandlerForURLScheme($(scheme))) !== app)
          $.LSSetDefaultHandlerForURLScheme($(scheme), $(app));
      for (const type of ["public.html", "public.xhtml"])
        if (current($.LSCopyDefaultRoleHandlerForContentType($(type), $.kLSRolesAll)) !== app)
          $.LSSetDefaultRoleHandlerForContentType($(type), $.kLSRolesAll, $(app));' >/dev/null ||
      warnEcho "Personal Chrome not set as the default browser."
  '';

  # herdr's Claude hook (herdr-agent-state.sh), which shows each agent's state in its sidebar.
  # `herdr integration install claude` would also add its own settings.json entry, with this
  # Mac's home folder written out, to the tracked home/.claude/settings.json. So install it
  # into a throwaway home and copy just the script; the tracked entry finds it by $HOME and
  # does nothing until it exists.
  home.activation.herdrClaudeHook = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    herdr=/opt/homebrew/bin/herdr
    if [ -x "$herdr" ]; then
      tmp=$(mktemp -d)
      mkdir "$tmp/.claude" # herdr installs only where Claude Code is
      if HOME="$tmp" "$herdr" integration install claude >/dev/null 2>&1; then
        dest="$HOME/.claude/hooks/herdr-agent-state.sh"
        if ! cmp -s "$tmp/.claude/hooks/herdr-agent-state.sh" "$dest"; then
          run mkdir -p "$HOME/.claude/hooks"
          run install -m 755 "$tmp/.claude/hooks/herdr-agent-state.sh" "$dest"
        fi
      fi
      rm -rf "$tmp"
    fi
  '';

  # home-manager reloads a launch agent whose plist changed (launchctl bootout, then bootstrap),
  # and the bootout would stop the herdr-server job's server and every pane, the rebuild's own
  # terminal too. So while that job runs, its new plist goes in place first, home-manager finds
  # it unchanged and leaves the job alone, and launchd loads the new plist at the next login.
  home.activation.herdrServerKept = lib.mkIf herdrLoginSession (
    lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
      label=org.nix-community.home.herdr-server
      new="$newGenPath/LaunchAgents/$label.plist"
      installed="$HOME/Library/LaunchAgents/$label.plist"
      if [ -f "$new" ] && [ -f "$installed" ] && ! cmp -s "$new" "$installed" &&
        /bin/launchctl print "gui/$UID/$label" 2>/dev/null | grep -Eq '^[[:space:]]pid = [0-9]+$'; then
        run install -Dm444 -T "$new" "$installed"
        noteEcho "herdr-server changed. It applies at the next login, since reloading it now would stop the herdr server."
      fi
    ''
  );

  # VS Code's theme (home/vscode/settings.json picks it). Its own updater keeps it current.
  home.activation.vscodeTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    code=/opt/homebrew/bin/code
    if [ -x "$code" ] && ! "$code" --list-extensions | grep -qx mvllow.rose-pine; then
      run "$code" --install-extension mvllow.rose-pine || true
    fi
  '';

  # Apps kept out of the menu bar altogether (System Settings, Menu Bar, "Allow in the Menu
  # Bar"): 1Password and ColorSlurp, reached by keyboard instead, and Amphetamine and Maccy, which
  # the bar shows in Lilac Moon (items/awake.lua, items/clipboard.lua). To bring one back, turn its
  # switch on there and take it out of this list. Same Full Disk Access caveat as the order below,
  # so a refusal is a warning.
  home.activation.menuBarHidden = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.python314}/bin/python3 ${./home/bin/menubar-hidden} com.1password.1password com.IdeaPunch.ColorSlurp \
      com.if.Amphetamine org.p0deje.Maccy ||
      warnEcho "Menu bar icons not hidden: this terminal has no Full Disk Access. Run ./rebuild.sh again once it has."
  '';

  # Maccy's history on ⌃⌘V (key code 9, ⌃⌘ = 4096 + 256). Its default, ⌘⇧C, is Hammerspoon's
  # Claude key, and macOS keeps ⌘⇧Space for the Screenshot app's visual intelligence. It still
  # skips copies that apps mark as passwords. Maccy keeps its settings in its sandbox container,
  # which macOS lets only a terminal with Full Disk Access write; a switch from the admin helper
  # can't, so a refusal is a warning (the settings stay as last written).
  home.activation.maccy = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    { run /usr/bin/defaults write org.p0deje.Maccy KeyboardShortcuts_popup -string '{"carbonKeyCode":9,"carbonModifiers":4352}' &&
      run /usr/bin/defaults write org.p0deje.Maccy showInStatusBar -bool true; } ||
      warnEcho "Maccy's settings not written: no access to its container from here. Run ./rebuild.sh in a terminal with Full Disk Access to apply them."
  '';

  # The menu bar, left to right: a Time Machine backup's progress while one runs (Hammerspoon),
  # Cisco Secure Client (the VPN), Maccy, Amphetamine, Noah's Mac, Tailscale, Noah's Pool,
  # Now Playing, Wi-Fi, Battery, Control Center, Clock, and no Spotlight (Search) icon. macOS 27 keeps the order here,
  # as each item's distance from the right edge, and rewrites it when an icon is ⌘-dragged.
  # (configuration.nix can't write it: nix-darwin splits the path at its space.)
  home.activation.menuBarOrder = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    menubar="${config.home.homeDirectory}/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar"
    # The menu bar's group container is another app's data: macOS lets a switch write it only
    # from a terminal with Full Disk Access, which a new Mac's Terminal doesn't have yet. The order
    # is cosmetic, so a refusal is a warning and the next switch from such a terminal applies it.
    run /usr/bin/defaults write "$menubar" TrailingItemPreferredPositions -dict-add \
      module:Clock -float 0 \
      module:BentoBox-0 -float 176.5 \
      module:Battery -float 200 \
      module:WiFi -float 225 \
      module:NowPlaying -float 250 \
      status:NoahsPool::Item-0 -float 300 \
      status:com.IdeaPunch.ColorSlurp::Item-0 -float 301.5 \
      status:io.tailscale.ipn.macsys::Item-0 -float 318 \
      status:NoahsMac::Item-0 -float 320 \
      status:com.if.Amphetamine::Amphetamine -float 340 \
      status:org.p0deje.Maccy::Item-0 -float 380 \
      status:com.cisco.secureclient.gui::Item-0 -float 700 \
      status:org.hammerspoon.Hammerspoon::backup -float 800 ||
      warnEcho "Menu bar order not set: this terminal has no Full Disk Access (System Settings, Privacy and Security). Run ./rebuild.sh again once it has."
    # 1Password names its item with a per-install ID, so place whichever one this Mac has.
    op_item=$(/usr/bin/defaults read "$menubar" TrailingItemPreferredPositions 2>/dev/null |
      /usr/bin/sed -n 's/^ *"\(status:com\.1password\.1password::[^"]*\)".*/\1/p' | /usr/bin/head -n 1)
    if [ -n "$op_item" ]; then
      run /usr/bin/defaults write "$menubar" TrailingItemPreferredPositions -dict-add "$op_item" -float 333.5 || true
    fi
    # No Spotlight icon in the menu bar (⌘Space still opens it).
    run /usr/bin/defaults -currentHost write com.apple.Spotlight MenuItemHidden -int 1
  '';

  # Keyboard shortcuts that differ from macOS's own (System Settings, Keyboard, Keyboard
  # Shortcuts), as on the MacBook: ⌃1 and ⌃2 switch to Desktop 1 and 2, and these are off:
  # the ⌃F1 to ⌃F8 keyboard navigation keys, ⌘` (next window), ⌥⌘' (window drawer), ⌘F5
  # (VoiceOver), ⌥⌘F5 (accessibility controls), ⌃Space and ⌃⌥Space (input sources) and
  # Do Not Disturb's. Each is (character, key code, modifier flags), merged into the rest.
  home.activation.keyboardShortcuts =
    let
      shortcut = enabled: character: keyCode: modifiers: {
        inherit enabled;
        parameters = [
          character
          keyCode
          modifiers
        ];
      };
      off = shortcut false;
      on = shortcut true;
      shortcuts = {
        "7" = off 65535 120 8650752; # ⌃F2 focus the menu bar
        "8" = off 65535 99 8650752; # ⌃F3 focus the Dock
        "9" = off 65535 118 8650752; # ⌃F4 focus the active or next window
        "10" = off 65535 96 8650752; # ⌃F5 focus the window toolbar
        "11" = off 65535 97 8650752; # ⌃F6 focus a floating window
        "12" = off 65535 122 8650752; # ⌃F1 turn keyboard access on or off
        "13" = off 65535 98 8650752; # ⌃F7 change the way Tab moves focus
        "27" = off 96 50 1048576; # ⌘` focus the next window
        "51" = off 39 50 1572864; # ⌥⌘' focus the window drawer
        "57" = off 65535 100 8650752; # ⌃F8 focus the status menus
        "59" = off 65535 96 9437184; # ⌘F5 VoiceOver
        "60" = off 32 49 262144; # ⌃Space previous input source
        "61" = off 32 49 786432; # ⌃⌥Space next input source
        "118" = on 65535 18 262144; # ⌃1 Desktop 1
        "119" = on 65535 19 262144; # ⌃2 Desktop 2
        "162" = off 65535 96 9961472; # ⌥⌘F5 accessibility controls
        "164" = off 65535 65535 0; # Do Not Disturb
      };
      entry =
        id: s:
        "${id} '<dict><key>enabled</key><${lib.boolToString s.enabled}/><key>value</key><dict>"
        + "<key>parameters</key><array>${
          lib.concatMapStrings (p: "<integer>${toString p}</integer>") s.parameters
        }</array><key>type</key><string>standard</string></dict></dict>'";
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add \
        ${lib.concatStringsSep " \\\n    " (lib.mapAttrsToList entry shortcuts)} ||
        warnEcho "Keyboard shortcuts not saved (defaults write failed)."
      # Apply them now, not at the next login.
      run /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u ||
        warnEcho "Keyboard shortcuts saved but not applied (activateSettings failed); they apply at the next login."
    '';

  # The app each file type opens in, where macOS would pick Xcode, as on the MacBook: Markdown
  # in MarkEdit and Python in VS Code. Set only when it differs and the app is installed.
  home.activation.defaultApps =
    let
      apps = {
        "net.daringfireball.markdown" = "app.cyan.markedit";
        "public.python-script" = "com.microsoft.VSCode";
      };
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run /usr/bin/osascript -l JavaScript -e '
        ObjC.import("AppKit");
        ObjC.import("CoreServices");
        const apps = ${builtins.toJSON apps};
        for (const type in apps) {
          const app = apps[type];
          const ref = $.LSCopyDefaultRoleHandlerForContentType($(type), $.kLSRolesAll);
          const now = ref ? ObjC.unwrap(ObjC.castRefToObject(ref)) : "";
          const installed = !$.NSWorkspace.sharedWorkspace.URLForApplicationWithBundleIdentifier(app).isNil();
          if (installed && now.toLowerCase() !== app.toLowerCase())
            $.LSSetDefaultRoleHandlerForContentType($(type), $.kLSRolesAll, $(app));
        }' >/dev/null || warnEcho "Default apps not set."
    '';

  # Finder's sidebar Favorites, in order, from `sidebarFolders` in your own settings (none: left
  # as it is). home/lib/finder-sidebar.swift skips folders that don't exist yet.
  home.activation.finderSidebar = lib.mkIf ((localConfig.sidebarFolders or [ ]) != [ ]) (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run /usr/bin/xcrun swift ${config.home.homeDirectory}/.dotfiles/home/lib/finder-sidebar.swift \
        ${lib.escapeShellArgs localConfig.sidebarFolders} 2>/dev/null ||
        warnEcho "Finder sidebar not set (home/lib/finder-sidebar.swift failed)."
    ''
  );

  # LuLu, OverSight and ColorSlurp each show a window when started any way but as a login item
  # (they check how macOS launched them), so they are real Login Items, hidden, as on the
  # MacBook, rather than launchd jobs. Writing them takes System Events: the first rebuild
  # from a terminal asks once for Automation permission.
  home.activation.loginItems = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for app in LuLu OverSight ColorSlurp; do
      [ -d "/Applications/$app.app" ] || continue
      run /usr/bin/osascript \
        -e "tell application \"System Events\"" \
        -e "if not (exists login item \"$app\") then make login item at end with properties {path:\"/Applications/$app.app\", hidden:true}" \
        -e "end tell" >/dev/null ||
        warnEcho "Login item $app not added (System Events needs Automation permission for this terminal)."
    done
  '';

  launchd.agents =
    lib.mapAttrs
      (name: job: {
        enable = true;
        config = {
          ProgramArguments =
            (
              if job.app or false then
                [
                  macJobs
                  (job.program or name)
                ]
              else
                [ "${config.home.homeDirectory}/.dotfiles/home/bin/${job.program or name}" ]
            )
            ++ job.args;
        }
        // (
          if job.keepAlive or false then
            {
              RunAtLoad = true;
              KeepAlive = true;
              ProcessType = "Interactive";
            }
          else
            { StartCalendarInterval = lib.toList job.at; }
        )
        // lib.optionalAttrs (job ? watch) { WatchPaths = [ job.watch ]; }
        // {
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/${name}.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/${name}.log";
        };
      })
      (
        {
          # Nightly: the device checks a security review asks for, plus backups and disk
          # space. Silent when everything passes; a notification names whatever fails.
          mac-check = {
            args = [ "--notify" ];
            at = {
              Hour = 21;
              Minute = 0;
            };
          };
          # Whenever a crash report lands, and nightly: a notification for each of my Mac apps
          # that quit unexpectedly, in place of macOS's dialog (com.apple.CrashReporter below),
          # and never for a simulator's processes.
          mac-crashes = {
            args = [ "--notify" ];
            at = {
              Hour = 21;
              Minute = 5;
            };
            watch = "${config.home.homeDirectory}/Library/Logs/DiagnosticReports";
          };
          # Hourly: leftovers of builds, browsers and agent sessions that nothing uses any
          # more, and the `copies` in local/config.json to their external disk. Through Mac
          # Jobs, which holds the permission to write to those disks.
          mac-tidy = {
            app = true;
            args = [ ];
            at.Minute = 15;
          };
          # Hourly: removes one-shot jobs (home/bin/once) a day past their window, and reports
          # in job health any that failed or never ran. Its log is the one once's jobs write.
          once = {
            args = [ "reap" ];
            at.Minute = 50;
          };
          # Daily: the temporary holds in home/bin/hold's ledger, failing in job health while
          # one is past its end, so it reaches my phone. It never lifts one or runs its undo.
          # --job exits 0 while a hold is past due, so launchd's last exit doesn't report it too.
          hold = {
            args = [
              "check"
              "--job"
            ];
            at = {
              Hour = 9;
              Minute = 0;
            };
          };
          # Daily: free space and the size of the folders that grow, kept 120 days; failing
          # in job health when free space fell more than 50 GB in a day or is under 100 GB.
          mac-disk = {
            args = [ "--sample" ];
            at = {
              Hour = 7;
              Minute = 0;
            };
          };
          # Daily: every package manager to its latest version, and a notification saying
          # what changed and whether a rebuild is waiting.
          mac-update = {
            args = [ "--scheduled" ];
            at = {
              Hour = 10;
              Minute = 0;
            };
          };
          # Weekly, Sunday mornings: new kinds of slop, reported in ~/Documents/Claude/Mac.
          # It changes nothing; `mac-slop --fix` cleans the safe tier when run by hand.
          mac-slop = {
            args = [ ];
            at = {
              Weekday = 0;
              Hour = 9;
              Minute = 30;
            };
          };
        }
        # Nightly, for an account whose local/config.json names a `repoPush.owner`: main, and
        # the annotated tags on it, of every repo here whose main is ahead of its GitHub repo.
        // lib.optionalAttrs ((localConfig.repoPush.owner or null) != null) {
          repo-push = {
            args = [ ];
            at = {
              Hour = 3;
              Minute = 0;
            };
          };
        }
        # Every 5 minutes, on the Mac `studioWatch.host` names (the MacBook): whether the Mac Studio
        # is gone, above all waiting at the FileVault screen after a restart, pushed to my phone
        # through claude-pool's local notices. A calendar job, so the runs a sleep missed come as
        # one at wake (StartInterval would drop them).
        // lib.optionalAttrs studioWatchHere {
          studio-watch = {
            args = [ "check" ];
            at = map (step: { Minute = step * 5; }) (lib.range 0 11);
          };
        }
        # With `backup` in your own settings, on the Mac it names as `host` (backupHere):
        # nightly, an encrypted backup of its sources to each of its targets; hourly, a catch-up
        # for the targets with staleAfterDays that missed it (another Mac asleep at night); and
        # monthly, a drill that restores a sample and compares it. All through Mac Jobs, which
        # holds the permission to write to (and read back from) external disks: the catch-up
        # reads the same sources and may write to a disk with staleAfterDays.
        // lib.optionalAttrs backupHere {
          mac-backup = {
            app = true;
            args = [ "run" ];
            at = {
              Hour = 3;
              Minute = 30;
            };
          };
          mac-backup-catch-up = {
            app = true;
            program = "mac-backup";
            args = [ "catch-up" ];
            at.Minute = 40;
          };
          mac-backup-drill = {
            app = true;
            program = "mac-backup";
            args = [ "drill" ];
            at = {
              Day = 1;
              Hour = 5;
              Minute = 0;
            };
          };
        }
        # Always: each shared browser's Chrome, restarted whenever it exits. main's job keeps
        # the unsuffixed name it had before there were others (home/lib/agent-browser.zsh).
        // lib.listToAttrs (
          map (browser: {
            name = "agent-browser-chrome${lib.optionalString (browser.id != "main") "-${browser.id}"}";
            value = {
              program = "agent-browser-chrome";
              args = [ browser.id ];
              keepAlive = true;
            };
          }) localConfig.browsers
        )
      )
    // lib.optionalAttrs menuBarApp {
      # Noah's Mac, the menu bar app, from login on. Quit from its menu stays quit until the
      # next login; a crash starts it again.
      noahs-mac = {
        enable = true;
        config = {
          ProgramArguments = [
            "${config.home.homeDirectory}/Applications/Noah's Mac.app/Contents/MacOS/NoahsMac"
          ];
          RunAtLoad = true;
          KeepAlive.SuccessfulExit = false;
          ProcessType = "Interactive";
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/noahs-mac.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/noahs-mac.log";
        };
      };
    }
    # herdr's server, from login on, in the login session (Aqua), so its panes can use the login
    # keychain, gh and Touch ID: a server herdr starts itself takes the session of whatever
    # started it, and from SSH that leaves every pane without them. home/bin/herdr-server runs
    # `herdr server` and waits for it, so a crash starts it again and `herdr server stop` stays
    # stopped; with a server already running it starts none. A change to this job applies at the
    # next login (home.activation.herdrServerKept); turning it off stops its server.
    // lib.optionalAttrs herdrLoginSession {
      herdr-server = {
        enable = true;
        config = {
          ProgramArguments = [ "${config.home.homeDirectory}/.dotfiles/home/bin/herdr-server" ];
          RunAtLoad = true;
          KeepAlive.SuccessfulExit = false;
          LimitLoadToSessionType = "Aqua";
          ProcessType = "Interactive";
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/herdr-server.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/herdr-server.log";
        };
      };
    }
    # The menu bar and helper apps, opened hidden in the background at every login, so a new Mac
    # starts them without anyone adding Login Items by hand, and no settings or About window
    # appears. `open` leaves one already
    # running alone. Each still asks once for its own permissions (Accessibility, Screen
    # Recording, a network or system extension).
    // lib.listToAttrs (
      map
        (app: {
          name = "login-${lib.toLower (lib.replaceStrings [ " " ] [ "-" ] app)}";
          value = {
            enable = true;
            config = {
              # Some of these start themselves at login too (AltTab's own launch agent,
              # Hammerspoon's hs.autoLaunch), and opening a running app again makes it show a
              # window (AltTab's settings, Hammerspoon's console). So after a moment this opens
              # only an app that isn't running yet: on a new Mac it still starts them all. Running
              # for this account (-U): on a Mac with two people logged in, the other person's copy
              # kept Maccy and Amphetamine from ever starting in the second account.
              ProgramArguments = [
                "/bin/sh"
                "-c"
                "sleep 15; /usr/bin/pgrep -xq -U \"$(/usr/bin/id -u)\" ${lib.escapeShellArg app} || exec /usr/bin/open -g -j -a ${lib.escapeShellArg app}"
              ];
              RunAtLoad = true;
            };
          };
        })
        (
          [
            "Hammerspoon" # window and key automation, the Time Machine progress item
            "Maccy" # clipboard history
            "AltTab" # Windows-style window switching
            "Amphetamine" # keep-awake menu (from the App Store)
          ]
          # The tailnet is the whole Mac's: King and the phone reach it only through it, so only
          # the account that manages the system opens Tailscale, whose menu can sign the Mac out.
          ++ lib.optional systemOwner "Tailscale"
        )
    );

  # macOS settings that belong to a person rather than the Mac, so every account set up from
  # this repo gets them, including one on a Mac whose system another account manages. The
  # system-wide ones (updates, Touch ID, the firewall) and the Dock's pinned apps stay in
  # configuration.nix.
  targets.darwin = {
    defaults = {
      NSGlobalDomain = {
        AppleInterfaceStyle = "Dark";
        KeyRepeat = 2; # fast key repeat
        InitialKeyRepeat = 15; # short delay before repeat
        # On Lilac Moon the menu bar never hides, so it never slides down over the Lilac Moon
        # bar, which is drawn above it and covers it whole, taking every click
        # (home/.config/sketchybar). Another theme has no bar and auto-hides it.
        _HIHideMenuBar = !lilacMoon;
        AppleShowAllExtensions = true;
        # The alert sound: "Lilac", herdr's agent-needs-me chime (home/.config/herdr/sounds).
        "com.apple.sound.beep.sound" = "${config.home.homeDirectory}/Library/Sounds/Lilac.aiff";
        "com.apple.sound.beep.volume" = 0.532; # alerts at about half the output volume
        NSQuitAlwaysKeepsWindows = false; # "Close windows when quitting an application"
        AppleKeyboardUIMode = 2; # Tab moves between every control, not only text fields
        AppleActionOnDoubleClick = "Minimize"; # double-clicking a title bar
        AppleEnableSwipeNavigateWithScrolls = false; # no back and forward by two-finger swipe
        "com.apple.trackpad.forceClick" = false;
        "com.apple.trackpad.scaling" = 0.6875; # tracking speed
      };
      "com.apple.dock" = {
        autohide = true;
        orientation = "left";
        tilesize = 44;
        # No "recent apps" section: each agent browser that ran would leave a plain Chrome
        # icon there. Running apps that aren't pinned still show while they run.
        show-recents = false;
        largesize = 128; # magnified icon size
        magnification = false;
        # No hot corners (1 is "no action"; macOS's default puts Quick Note bottom right).
        wvous-tl-corner = 1;
        wvous-tr-corner = 1;
        wvous-bl-corner = 1;
        wvous-br-corner = 1;
        showAppExposeGestureEnabled = true;
      }
      # On Lilac Moon it never slides out: the bar, AltTab, ⌘Tab, the app hotkeys and Spotlight
      # do its jobs, and ⌥⌘D turns auto-hide off to bring it back. Another theme keeps macOS's
      # own delay.
      // lib.optionalAttrs lilacMoon { autohide-delay = 1000.0; };
      # List view everywhere (search results too), the path bar and the preview pane, no
      # desktop icons, View, Use Groups (⌃⌘0) by Date Added, and the Trash emptied of what
      # has been in it for 30 days.
      "com.apple.finder" = {
        FXPreferredViewStyle = "Nlsv";
        FXPreferredSearchViewStyle = "Nlsv";
        FXPreferredGroupBy = "Date Added";
        CreateDesktop = false;
        ShowPathbar = true;
        ShowPreviewPane = true;
        FXRemoveOldTrashItems = true;
      };
      # Tap to click and a light click, for the built-in and the Bluetooth trackpad alike.
      "com.apple.AppleMultitouchTrackpad" = trackpad;
      "com.apple.driver.AppleBluetoothMultitouch.trackpad" = trackpad;
      "com.apple.menuextra.clock".ShowSeconds = true;
      "com.apple.screencapture".location = "${config.home.homeDirectory}/Downloads";
      # Device security: the password is asked for the moment the screen locks (mac-check).
      "com.apple.screensaver" = {
        askForPassword = true;
        askForPasswordDelay = 0;
      };
      # Stage Manager off, no margins around tiled windows, and the desktop's items hidden.
      "com.apple.WindowManager" = {
        GloballyEnabled = false;
        EnableTiledWindowMargins = false;
        HideDesktop = true;
        AppWindowGroupingBehavior = true;
        StandardHideWidgets = false;
        StageManagerHideWidgets = false;
      };
      # No "quit unexpectedly" dialogs. macOS shows one for any app's crash and can't leave out
      # the simulators' (only Swift Playgrounds' are), whose own apps crash dozens of times a
      # day; "none" turns them all off, and the mac-crashes job above notifies for my Mac apps
      # instead. Crash reports are still saved in ~/Library/Logs/DiagnosticReports.
      "com.apple.CrashReporter".DialogType = "none";
      # A logout, restart or shutdown closes every window, and logging in opens none: no
      # "Reopen windows when logging back in", and apps don't restore their windows either.
      "com.apple.loginwindow" = {
        TALLogoutSavesState = false;
        LoginwindowLaunchesRelaunchApps = false;
      };
      # Maccy's settings are home.activation.maccy above: they live in its sandbox container.

      # The menu bar's order is home.activation.menuBarOrder above. Siri, Bluetooth, Focus,
      # Time Machine, AltTab and Hammerspoon stay out of it: all are reached by keyboard,
      # Control Center or System Settings. (LuLu's icon is its own No Icon Mode setting: its
      # system extension keeps the preferences and overwrites edits made from outside.)
      "com.apple.controlcenter" = {
        "NSStatusItem VisibleCC Bluetooth" = false;
        "NSStatusItem VisibleCC FocusModes" = false;
      };
      "com.apple.Siri".StatusMenuVisible = false;
      # Time Machine's item is both of these; SystemUIServer saves its own copy when it
      # quits, so a change made by hand needs `killall -KILL SystemUIServer` to stick.
      "com.apple.systemuiserver" = {
        menuExtras = [ ];
        "NSStatusItem VisibleCC com.apple.menuextra.TimeMachine" = false;
      };
      # AltTab keeps its settings as strings.
      "com.lwouis.alt-tab-macos" = {
        menubarIconShown = "false";
        # The window under the pointer is the one ⌘Tab switches to on release.
        mouseHoverEnabled = "true";
      };
      # Noah's Pool's menu bar item, shown unless this account's settings say otherwise
      # (poolStatusItem above); read live (claude-pool docs/menubar.md).
      "com.claude-pool.menubar".ShowStatusItem = poolStatusItem;
      # Hammerspoon runs with no Dock or menu bar icon (its Time Machine item is its own).
      "org.hammerspoon.Hammerspoon" = {
        MJShowDockIconKey = false;
        MJShowMenuIconKey = false;
      };
      # OverSight alerts on camera and microphone use without a menu bar icon, and ignores
      # devices that turn off.
      "com.objective-see.oversight" = {
        noIconMode = true;
        disableInactive = true;
      };
    };
    # Bluetooth and Focus stay in Control Center, out of the menu bar (24 hides the icon).
    currentHostDefaults."com.apple.controlcenter" = {
      Bluetooth = 24;
      FocusModes = 24;
    };
  };

  # The Dock reads its settings only when it starts, so it restarts when a switch changed them.
  # Fast User Switching's icon in the menu bar (the circle with a person, by Control Center), on
  # a Mac with more than one person's account (uid 500 and up; the services' users are below),
  # so switching is one click instead of the lock screen. 18 is the icon, as System Settings,
  # Menu Bar, Fast User Switching writes it; a Mac with one person is left as it is.
  home.activation.userSwitcher = lib.hm.dag.entryAfter [ "setDarwinDefaults" ] ''
    people=$(/usr/bin/dscl . -list /Users UniqueID | /usr/bin/awk '$2 >= 500 { n++ } END { print n + 0 }')
    if [ "$people" -gt 1 ] &&
      [ "$(/usr/bin/defaults -currentHost read com.apple.controlcenter UserSwitcher 2>/dev/null)" != 18 ]; then
      run /usr/bin/defaults -currentHost write com.apple.controlcenter UserSwitcher -int 18
      run /usr/bin/killall ControlCenter || true
    fi
  '';

  home.activation.dockBefore = lib.hm.dag.entryBefore [ "setDarwinDefaults" ] ''
    dockBefore=$(/usr/bin/defaults export com.apple.dock - 2>/dev/null | /sbin/md5 || true)
  '';
  home.activation.dockRestart = lib.hm.dag.entryAfter [ "setDarwinDefaults" ] ''
    if [ "$(/usr/bin/defaults export com.apple.dock - 2>/dev/null | /sbin/md5 || true)" != "$dockBefore" ]; then
      run /usr/bin/killall -u "$(id -un)" Dock || true
    fi
  '';

  fonts.fontconfig.enable = true;
  # The home-configuration.nix(5) man page. Building it warns on every rebuild (an
  # upstream options.json issue); the same options are searchable online.
  manual.manpages.enable = false;
  # No "unread news items" line after every switch: home-manager's news is for its maintainers'
  # option changes, which nix flake check and the daily lock update already surface.
  news.display = "silent";

  programs = {
    zsh = {
      enable = true;
      autosuggestion.enable = true; # ghost text from history
      # Homebrew's completion folders belong to the account that manages the system, so in any
      # other account compinit calls them insecure and asks on every new shell. That account is
      # trusted with the whole Mac anyway, so there compinit loads them without asking (-u).
      completionInit = "autoload -U compinit && compinit" + lib.optionalString (!systemOwner) " -u";
      syntaxHighlighting.enable = true; # commands turn green when valid
      # Owner-only files by default (octal 077) in every zsh: terminals, claude-pool sessions and
      # the agents' shells, and scripts and launchd jobs that run zsh. With the old 022, other
      # users on this Mac (the services' own users) could read what these shells made. Anything
      # meant for another user sets its mode explicitly.
      envExtra = ''
        umask 077
        # Homebrew's commands (herdr, gh, tailscale's CLI helpers) for every zsh, ssh commands
        # included: login shells get them from /etc/zprofile, but `ssh studio herdr` and
        # `herdr --remote` run none. Appended, so Nix's tools stay ahead of Homebrew's.
        typeset -U path
        path+=(/opt/homebrew/bin /opt/homebrew/sbin)
      ''
      # `"opServiceAccount"` in the local config names a login keychain item holding a 1Password
      # service account token (the shared arcus account: its agents' own, scoped to the vaults they need).
      # Every zsh then signs `op` in with it, so no person has to authorize the CLI. Only the
      # keychain lookup is here; the token never enters this repository. A locked keychain (an SSH
      # shell) leaves the variable unset, and `op` falls back to the desktop app.
      + lib.optionalString ((localConfig.opServiceAccount or null) != null) ''
        if _op_sa=$(/usr/bin/security find-generic-password -s ${lib.escapeShellArg localConfig.opServiceAccount} -w 2>/dev/null) && [[ -n $_op_sa ]]; then
          export OP_SERVICE_ACCOUNT_TOKEN=$_op_sa
        fi
        unset _op_sa
      ''
      + lib.optionalString (workspacePeople != { }) ''
        # Commits are made as the person this shell's herdr workspace, or SSH key, names.
        typeset -gA workspace_authors=(${
          lib.concatStringsSep " " (
            lib.mapAttrsToList (
              person: author: "${lib.escapeShellArg person} ${lib.escapeShellArg author}"
            ) workspacePeople
          )
        })
        workspace_person_variable=${workspacePersonVariable}
        f=${config.home.homeDirectory}/.dotfiles/home/lib/workspace-author.zsh
        [[ -r $f ]] && source $f
        unset f
      ''
      + lib.optionalString herdrLoginSession ''
        # An SSH client attaching to herdr here (the MacBook's or the phone's herdr, or
        # `ssh -t <mac> herdr`) would start its server in the SSH session when none is running.
        # herdr-server ensure starts the login agent's instead, or refuses and says why.
        if [[ -n ''${SSH_CONNECTION-} && -z ''${HERDR_ENV-} &&
          ''${ZSH_EXECUTION_STRING-} == (*" remote-client-bridge"*|herdr) && ''${ZSH_EXECUTION_STRING-} != *--session* ]]; then
          ${config.home.homeDirectory}/.dotfiles/home/bin/herdr-server ensure || exit 1
        fi
      '';
      initContent = ''
        bindkey '^f' autosuggest-accept

        # Tell the terminal which directory we are in (OSC 7), on every cd.
        # WezTerm needs this to open a repo-relative path like lib/api/requestAPI.ts:142,
        # since otherwise it has no idea what the path is relative to. It pairs with the
        # hyperlink_rules in home/.config/wezterm/wezterm.lua.
        _osc7_cwd() { printf '\e]7;file://%s%s\e\\' "$HOST" "$PWD"; }
        autoload -Uz add-zsh-hook
        add-zsh-hook chpwd _osc7_cwd
        _osc7_cwd

        # Claude Code (`cc <session id>` resumes one): through the shared account pool, with
        # its saved defaults, when home/bin/claude-setup set one up; plain claude otherwise.
        # A session started in a project that keeps an auto mode file (.claude/auto-mode.json in
        # the folder or a parent) takes it with --settings: Claude Code reads autoMode only from
        # user settings or a --settings file, never a project's own settings.
        cc() {
          local dir=$PWD
          local -a extra=()
          if [[ $# -eq 0 || $1 == -* || $1 =~ '^[0-9a-f]{8}-' ]]; then
            while [[ -n $dir && $dir != / ]]; do
              if [[ -r $dir/.claude/auto-mode.json ]]; then extra=(--settings "$dir/.claude/auto-mode.json"); break; fi
              dir=''${dir:h}
            done
          fi
          if (( $+commands[claude-pool] )); then claude-pool "''${extra[@]}" "$@"; else claude "''${extra[@]}" "$@"; fi
        }
      ''
      + lib.optionalString herdrLoginSession ''

        # Plain `herdr` with no server running starts the login agent's (herdr-server ensure),
        # so the server runs in the login session even when this shell came in over SSH.
        # Named sessions and subcommands go straight to herdr.
        herdr() {
          if (( ! $# )) && [[ -z ''${HERDR_ENV-} ]]; then
            herdr-server ensure || return
          fi
          command herdr "$@"
        }

        # A herdr pane has its server's session for good, so this is read once per shell: outside
        # the login session the keychain, gh and Touch ID fail, and the prompt says so. The login
        # agent's panes are in Aqua, which takes one quick launchctl to see; any other is looked
        # at closer (home/lib/herdr-session.zsh).
        if [[ -n ''${HERDR_ENV-} && $(/bin/launchctl managername 2>/dev/null) != Aqua &&
          -r ${config.home.homeDirectory}/.dotfiles/home/lib/herdr-session.zsh ]]; then
          source ${config.home.homeDirectory}/.dotfiles/home/lib/herdr-session.zsh
          if ! herdr_in_login_session $$; then
            export HERDR_OUTSIDE_LOGIN="herdr outside the login session"
            print -u2 -r -- "This pane's herdr server runs outside the login session, so the login keychain, gh and Touch ID fail here. Fix: herdr server stop (it ends every pane; herdr brings the layout back), then herdr in a new WezTerm window."
          fi
        fi
      '';
      shellAliases = {
        ".." = "cd ..";
        ga = "git add .";
        gc = "git commit -m";
        gp = "git push";
        pull = "git pull";
        m = "git switch main";
        co = "codex --full-auto";
        stop = "herdr server stop";
      };
    };

    starship = {
      enable = true;
      settings = {
        add_newline = false;
        # The warning a herdr pane outside the login session sets (programs.zsh above).
        format = "\${env_var.HERDR_OUTSIDE_LOGIN}$directory$git_branch$git_status$cmd_duration$line_break$character";
        env_var.HERDR_OUTSIDE_LOGIN = {
          format = "[$env_value]($style) ";
          style = "bold red";
        };
        character = {
          success_symbol = "[❯](purple)";
          error_symbol = "[❯](red)";
        };
        cmd_duration.format = "[$duration]($style) ";
      };
    };
    git = {
      enable = true;
      lfs.enable = true;
      signing = {
        format = "ssh";
        key = "~/.ssh/id_ed25519.pub";
        signByDefault = signCommits;
      };
      settings = {
        user = {
          name = gitName;
          inherit email;
        };
        # Written by home/bin/github-setup from this Mac's own key.
        gpg.ssh.allowedSignersFile = "~/.ssh/allowed_signers";
        core.hooksPath = "${config.xdg.configHome}/git/hooks";
        init.defaultBranch = "main";
        # The Arcus checkouts are shared by group arcus but owned by one account (/opt/atg/atg by
        # ryaneto, the desk site's /opt/atg/web by arcus), so git in the others refuses them as
        # "dubious ownership" without this.
        safe.directory = [
          "/opt/atg/atg"
          "/opt/atg/web"
        ];
        pull.rebase = true;
        rebase.autoStash = true;
        push = {
          default = "simple";
          autoSetupRemote = true;
        };
        fetch.prune = true;
        merge.conflictStyle = "zdiff3";
        diff.algorithm = "histogram";
        alias.count-lines = ''!git log --author="$1" --pretty=tformat: --numstat | awk '{ add += $1; subs += $2; loc += $1 - $2 } END { printf "added lines: %s, removed lines: %s, total lines: %s\n", add, subs, loc }' #'';
      };
    };
    # Side-by-side, syntax-highlighted diffs in git and lazygit.
    delta = {
      enable = true;
      enableGitIntegration = true;
      options = {
        navigate = true;
        line-numbers = true;
      };
    };
  };
}
