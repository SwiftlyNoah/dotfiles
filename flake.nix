{
  description = "One Mac, declared: nix-darwin, home-manager and Homebrew";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    # Homebrew itself. nix-homebrew pins it too but bumps it only now and then, and an old
    # Homebrew can't upgrade formulae that use newer install steps. The daily update
    # workflow moves this to Homebrew's latest release. (The store path names nix-homebrew's
    # own pin, such as brew-7.0.15-patched, whatever source it gets.)
    brew-src = {
      url = "github:Homebrew/brew/7.0.24";
      flake = false;
    };
    nix-homebrew.inputs.brew-src.follows = "brew-src";
  };

  outputs =
    {
      nixpkgs,
      nix-darwin,
      nix-homebrew,
      home-manager,
      ...
    }:
    let
      # The two lines to change for another Mac. bootstrap.sh offers to rewrite `user`.
      user = "noahbrauner";
      system = "aarch64-darwin"; # "x86_64-darwin" on an Intel Mac

      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs) lib;

      # Your own settings (home/lib/local-config.zsh): local/config.json, a clone of your
      # private dotfiles-local repo, or the example. rebuild.sh builds from a `path:` flake,
      # which sees local/; CI and other git checkouts don't, and use the example.
      localConfig = builtins.fromJSON (
        builtins.readFile (
          if builtins.pathExists ./local/config.json then ./local/config.json else ./local.example.json
        )
      );
      # The Mac being built, by its LocalHostName, which rebuild.sh writes beside the settings;
      # null in CI and other checkouts. Both Macs share one dotfiles-local, so a setting that
      # belongs to one of them names it (`backup.host`, a backup target's `serve.host`).
      hostName =
        if builtins.pathExists ./local/host-name then
          lib.removeSuffix "\n" (builtins.readFile ./local/host-name)
        else
          null;

      # One Mac's whole configuration. `xcode = false` leaves out the few tools that need
      # the full Xcode app, for a new Mac's first switch (rebuild.sh picks it then). `settings`
      # and `host` stand in for local/config.json and this Mac's name (the checks below).
      mkMac =
        {
          user,
          system,
          xcode ? true,
          settings ? localConfig,
          host ? hostName,
        }:
        nix-darwin.lib.darwinSystem {
          specialArgs = {
            inherit user xcode;
            localConfig = settings;
            hostName = host;
          };
          modules = [
            ./configuration.nix
            nix-homebrew.darwinModules.nix-homebrew
            home-manager.darwinModules.home-manager
            {
              nixpkgs.hostPlatform = system;
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = {
                  inherit user;
                  localConfig = settings;
                  hostName = host;
                  systemOwner = true;
                };
                backupFileExtension = "hm-bak";
                users.${user} = import ./home.nix;
              };
            }
          ];
        };

      # One account's home (home.nix) alone, on a Mac whose system another account manages.
      # `settings` stands in for local/config.json (the checks below).
      mkHome =
        {
          settings ? localConfig,
        }:
        home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
          extraSpecialArgs = {
            inherit user hostName;
            localConfig = settings;
            systemOwner = false;
          };
          modules = [ ./home.nix ];
        };
    in
    {
      # Every Mac comes as <name> and <name>-without-xcode. Another Mac is one more line in
      # this list, with its own user and platform; then HOST=<name> in rebuild.sh there.
      darwinConfigurations = lib.concatMapAttrs (name: args: {
        ${name} = mkMac args;
        "${name}-without-xcode" = mkMac (args // { xcode = false; });
      }) { mac = { inherit user system; }; };

      # Just the home part (home.nix), for an account on a Mac whose system another account
      # manages, such as a friend's account on my Studio: Homebrew, the apps and the system
      # settings already come from that account's darwin switch, and this one must never run
      # its own, which would replace them. rebuild.sh picks this on its own when the system
      # belongs to another account (home/bin/mac-system-owner). No sudo: it changes only $HOME.
      homeConfigurations.${user} = mkHome { };

      formatter.${system} = pkgs.nixfmt;

      # `nix flake check` runs these, locally and in CI.
      checks.${system} = {
        lint =
          pkgs.runCommand "lint"
            {
              nativeBuildInputs = with pkgs; [
                deadnix
                gitleaks
                jq
                lua5_4 # Hammerspoon's Lua
                nixfmt
                python3
                shellcheck
                statix
                zsh
              ];
            }
            ''
              cd ${./.}
              gitleaks dir . --redact --no-banner --log-level warn
              shellcheck bootstrap.sh rebuild.sh wallpaper/build.sh wallpaper/new-displays.sh home/.claude/hooks/*.sh home/.claude/statusline.sh home/.config/git/hooks/dispatch apps/noahs-mac/Tests/fake-noah apps/noahs-mac/Tests/fake-ssh
              # Each script in the language its first line names (menubar-hidden is Python).
              for f in home/bin/* home/lib/*.zsh apps/*/*.sh apps/*/*.zsh; do
                case "$(head -n 1 "$f")" in
                  *python*) python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" ;;
                  *) zsh -n "$f" ;;
                esac
              done
              nixfmt --check ./*.nix
              deadnix --fail .
              statix check .
              jq empty home/.claude/settings.json home/lib/agent-browser-mcp/*.json local.example.json
              python3 -c 'import sys, tomllib; [tomllib.load(open(f, "rb")) for f in sys.argv[1:]]' \
                home/.config/herdr/config.toml
              find home -name '*.lua' -not -path 'home/.config/sketchybar/*' -exec luac -p {} +
              # What the mouse's side buttons and Caps Lock do to the room, under plain Lua.
              lua home/.hammerspoon/room-input.test.lua
              # How the app menus Hammerspoon reads become the bar's rows.
              lua home/.hammerspoon/app-menus.test.lua
              # When the bar goes private, and why.
              lua home/.hammerspoon/bar-privacy.test.lua
              # The bar parses and passes its tests with the Lua it runs (SbarLua's, 5.5).
              shellcheck -x home/.config/sketchybar/test/*.sh
              LUA=${pkgs.lua5_5}/bin/lua sh home/.config/sketchybar/test/run.sh
              # Hammerspoon's init.lua passes its stub tests with the Lua it runs (5.4).
              shellcheck home/.hammerspoon/test/run.sh
              LUA=${pkgs.lua5_4}/bin/lua sh home/.hammerspoon/test/run.sh
              jq empty palette.json
              python3 palette.py --check
              # sshd's phone-keys command (configuration.nix, phoneKeys) against forged lines and hostile files.
              python3 -I ssh/test_phone_keys.py
              touch $out
            '';

        # The zsh tests beside the scripts they check (home/bin/*.test.zsh, home/lib/*.test.zsh),
        # and the Claude hooks' (home/.claude/hooks/*.test.mjs); node also lets once.test.zsh
        # run its guard cross checks. Each stubs the tools it calls (repo-push's pushes go to bare
        # repos it makes) and writes only to temp folders. The two that put themselves under
        # sandbox-exec by hand (mac-check.test.zsh and studio-watch.test.zsh) can't here, since
        # macOS refuses a sandbox inside nix's own: they run in full as the build user, once
        # their canary proves it reaches no person's session or files (home/lib/test-sandbox.zsh,
        # checked by home/lib/test-sandbox.test.zsh). None is ever skipped.
        # zsh -f, since nix-darwin's /etc/zshenv would otherwise reset PATH to the Mac's, without node.
        tests =
          pkgs.runCommand "tests"
            {
              nativeBuildInputs = with pkgs; [
                git # mac-slop.test.zsh, mac-backup.test.zsh and repo-push.test.zsh build their repos with it
                jq
                nodejs
                openssh # mac-backup.test.zsh: ssh-keygen makes an ssh target's key
                rclone # mac-backup.test.zsh: the append-only server an ssh target's Mac runs
                restic # mac-backup.test.zsh backs up to temp repositories with it
                zsh
              ];
            }
            ''
              cd ${./.}
              for t in home/bin/*.test.zsh home/lib/*.test.zsh; do
                zsh -f "$t"
              done
              node --test home/.claude/hooks/guard.test.mjs home/.claude/hooks/herdr-cc-resume.test.mjs
              touch $out
            '';

        # Mac Jobs (apps/mac-jobs): main.c compiled with build.sh's warnings, and its tests run
        # against that binary. Signing needs Apple's codesign, so the app's build and its
        # reproducible cdhash are checked by `zsh apps/mac-jobs/test.zsh` on the Mac.
        mac-jobs = pkgs.runCommandCC "mac-jobs" { nativeBuildInputs = [ pkgs.zsh ]; } ''
          cd ${./.}
          $CC -Os -Wall -Wextra -Werror -o "$TMPDIR/mac-jobs" apps/mac-jobs/main.c
          MAC_JOBS_EXE="$TMPDIR/mac-jobs" zsh -f apps/mac-jobs/test.zsh
          touch $out
        '';

        # configuration.nix with a shared ssh account (a made-up one: this flake has no local/)
        # refuses users.users.<name>.openssh.authorizedKeys, which its phone-keys command would leave
        # unused (services.openssh.extraConfig there), and has no failing assertion without them.
        shared-ssh =
          let
            failing =
              modules:
              map (assertion: assertion.message) (
                builtins.filter (assertion: !assertion.assertion)
                  ((mkMac { inherit user system; }).extendModules {
                    specialArgs.localConfig = localConfig // {
                      sharedAccounts = [
                        {
                          user = "phonetest";
                          ssh = { };
                        }
                      ];
                    };
                    inherit modules;
                  }).config.assertions
              );
            refused =
              messages: builtins.any (lib.hasPrefix "users.users.<name>.openssh.authorizedKeys") messages;
          in
          assert lib.assertMsg (failing [ ] == [ ]) "a shared ssh account fails: ${toString (failing [ ])}";
          assert lib.assertMsg (refused (failing [
            { users.users.${user}.openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA test" ]; }
          ])) "openssh.authorizedKeys.keys is taken with a shared ssh account";
          assert lib.assertMsg (refused (failing [
            { users.users.someone.openssh.authorizedKeys.keyFiles = [ ./local.example.json ]; }
          ])) "openssh.authorizedKeys.keyFiles is taken with a shared ssh account";
          pkgs.runCommand "shared-ssh" { } "touch $out";

        # One dotfiles-local for two Macs (made-up ones here): the Mac backed up (`backup.host`)
        # gets mac-backup's jobs and none of the serving side; the Mac a target's `serve.host`
        # names gets the hidden account, the root-owned key file whose one line forces rclone's
        # append-only restic server on that target's folder, and sshd's Match block for it, after
        # the global lines a shared ssh account adds, and no jobs; any other Mac gets neither,
        # and a warning. Without `backup.host`, every Mac but the serving one gets the jobs. A key
        # that could carry more than a key is refused, and so are two served targets whose names
        # differ only in case.
        backup-serve =
          let
            key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMadeUpForTheFlakeCheckOnlyMadeUpForTheCheck mac-backup-mb@Studio";
            mac = host: serve: macWith host serve { };
            # `backup` in place of the one below's keys.
            macWith =
              host: serve: backup:
              (mkMac {
                inherit user system host;
                settings = localConfig // {
                  sharedAccounts = [
                    {
                      user = "phonetest";
                      ssh = { };
                    }
                  ];
                  backup = {
                    host = "Studio";
                    targets = [
                      {
                        name = "t9";
                        repository = "/Volumes/T9/restic";
                      }
                      {
                        name = "mb";
                        ssh = "laptop";
                        serve = {
                          host = "Laptop";
                        }
                        // serve;
                      }
                    ];
                  }
                  // backup;
                };
              }).config;
            laptop = mac "laptop" { inherit key; };
            studio = mac "Studio" { inherit key; };
            other = mac "Other" { inherit key; };
            jobs = config: builtins.attrNames config.home-manager.users.${user}.launchd.agents;
            hasJobs =
              config:
              builtins.all (job: builtins.elem job (jobs config)) [
                "mac-backup"
                "mac-backup-catch-up"
                "mac-backup-drill"
              ];
            anyJob = config: builtins.any (lib.hasPrefix "mac-backup") (jobs config);
            failing = config: map (a: a.message) (builtins.filter (a: !a.assertion) config.assertions);
            # Without the store paths' context, which lib.hasInfix's regex refuses.
            activation =
              config: builtins.unsafeDiscardStringContext config.system.activationScripts.postActivation.text;
            line = builtins.unsafeDiscardStringContext ''restrict,command="${pkgs.rclone}/bin/rclone serve restic --stdio --append-only --config /dev/null /var/mac-backup/mb" ${key}'';
          in
          assert lib.assertMsg (
            hasJobs studio && !anyJob laptop && !anyJob other
          ) "only backup.host gets mac-backup's jobs";
          assert lib.assertMsg (
            hasJobs (macWith "Other" { inherit key; } { host = null; })
            && !anyJob (macWith "laptop" { inherit key; } { host = null; })
          ) "without backup.host, every Mac but the serving one gets them";
          assert lib.assertMsg (
            laptop.users.users ? _macbackup && !(studio.users.users ? _macbackup)
          ) "only serve.host gets the _macbackup account";
          assert lib.assertMsg (lib.hasInfix "<<'MAC_BACKUP_KEYS'\n${line}\nMAC_BACKUP_KEYS\n" (
            activation laptop
          )) "the serving Mac's key file holds the one forced, append-only line";
          assert lib.assertMsg (lib.hasInfix "/bin/rm -f /etc/ssh/mac-backup-keys" (
            activation studio
          )) "a Mac that serves nothing has no key file";
          assert lib.assertMsg (lib.hasInfix
            ''
              AuthorizedKeysCommandUser _phonekeys
              Match User _macbackup
                AuthorizedKeysFile /etc/ssh/mac-backup-keys
                AuthorizedKeysCommand none
            ''
            laptop.services.openssh.extraConfig
          ) "sshd's Match block for _macbackup follows the global lines";
          assert lib.assertMsg (
            !(lib.hasInfix "_macbackup" studio.services.openssh.extraConfig)
          ) "sshd has no _macbackup block where nothing is served";
          assert lib.assertMsg (
            laptop.warnings == [ ] && studio.warnings == [ ] && other.warnings != [ ]
          ) "a Mac that neither backs up nor serves is warned";
          assert lib.assertMsg (
            failing laptop == [ ] && failing (mac "Laptop" { key = "${key}\" x"; }) != [ ]
          ) "a serve.key that is more than a key is refused";
          assert lib.assertMsg (
            failing (
              macWith "Laptop" { } {
                targets =
                  map
                    (name: {
                      inherit name;
                      ssh = "laptop";
                      serve = {
                        host = "Laptop";
                        inherit key;
                      };
                    })
                    [
                      "mb"
                      "MB"
                    ];
              }
            ) == [ "backup.targets: two targets this Mac serves have the same name (in any case)" ]
          ) "two served targets whose names differ only in case are refused";
          pkgs.runCommand "backup-serve" { } "touch $out";

        # studio-watch's job (home.nix): only on the Mac `studioWatch.host` names (a made-up one here),
        # at minutes 0, 5, ... 55 as 12 calendar entries, while every other calendar job keeps its one.
        studio-watch =
          let
            agents =
              host:
              (mkMac {
                inherit user system host;
                settings = localConfig // {
                  studioWatch = {
                    host = "Laptop";
                    notify = "/Users/test/.local/bin/claude-pool";
                    tailscale = "/usr/local/bin/tailscale";
                  };
                };
              }).config.home-manager.users.${user}.launchd.agents;
            laptop = agents "laptop";
            studio = agents "Studio";
            calendar = agent: agent.config.StartCalendarInterval or null;
            others = lib.filterAttrs (name: agent: name != "studio-watch" && calendar agent != null) laptop;
          in
          assert lib.assertMsg (
            laptop ? "studio-watch" && !(studio ? "studio-watch")
          ) "only studioWatch.host gets studio-watch";
          assert lib.assertMsg (
            map (entry: entry.Minute) (calendar laptop."studio-watch") == lib.genList (step: step * 5) 12
          ) "studio-watch runs at minutes 0, 5, ... 55";
          assert lib.assertMsg (
            others != { }
            && builtins.all (agent: builtins.length (calendar agent) == 1) (builtins.attrValues others)
          ) "every other calendar job keeps one entry";
          pkgs.runCommand "studio-watch" { } "touch $out";

        # herdr's login agent and SSH guard (home.nix, herdrLoginSession): on by default for the
        # account that manages the Mac's system only, since another account may be reached only
        # over SSH, where they would refuse every herdr client; `herdrLoginSession` decides it
        # either way.
        herdr-login-session =
          let
            settings = value: localConfig // { herdrLoginSession = value; };
            systemAccount =
              value:
              (mkMac {
                inherit user system;
                settings = settings value;
              }).config.home-manager.users.${user};
            otherAccount = value: (mkHome { settings = settings value; }).config;
            agent = home: home.launchd.agents ? herdr-server;
            guard = home: lib.hasInfix "herdr-server ensure" home.programs.zsh.envExtra;
            on = home: agent home && guard home;
            off = home: !(agent home) && !(guard home);
          in
          assert lib.assertMsg (on (systemAccount null)) "the system's account gets them by default";
          assert lib.assertMsg (off (otherAccount null)) "another account gets neither by default";
          assert lib.assertMsg (
            off (systemAccount false) && on (otherAccount true)
          ) "herdrLoginSession overrides the default";
          pkgs.runCommand "herdr-login-session" { } "touch $out";
      };
    };
}
