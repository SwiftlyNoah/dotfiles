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
      url = "github:Homebrew/brew/7.0.19";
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

      # One Mac's whole configuration. `xcode = false` leaves out the few tools that need
      # the full Xcode app, for a new Mac's first switch (rebuild.sh picks it then).
      mkMac =
        {
          user,
          system,
          xcode ? true,
        }:
        nix-darwin.lib.darwinSystem {
          specialArgs = { inherit user xcode localConfig; };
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
                  inherit user localConfig;
                  systemOwner = true;
                };
                backupFileExtension = "hm-bak";
                users.${user} = import ./home.nix;
              };
            }
          ];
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
      homeConfigurations.${user} = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
        extraSpecialArgs = {
          inherit user localConfig;
          systemOwner = false;
        };
        modules = [ ./home.nix ];
      };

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
              # The bar parses and passes its tests with the Lua it runs (SbarLua's, 5.5).
              shellcheck -x home/.config/sketchybar/test/*.sh
              LUA=${pkgs.lua5_5}/bin/lua sh home/.config/sketchybar/test/run.sh
              jq empty palette.json
              python3 palette.py --check
              # sshd's phone-keys command (configuration.nix, phoneKeys) against forged lines and hostile files.
              python3 -I ssh/test_phone_keys.py
              touch $out
            '';

        # The zsh tests beside the scripts they check (home/bin/*.test.zsh, home/lib/*.test.zsh),
        # and the guard hook's (home/.claude/hooks/guard.test.mjs); node also lets once.test.zsh
        # run its guard cross checks. Each stubs the tools it calls (repo-push's pushes go to bare
        # repos it makes) and writes only to temp folders.
        # zsh -f, since nix-darwin's /etc/zshenv would otherwise reset PATH to the Mac's, without node.
        tests =
          pkgs.runCommand "tests"
            {
              nativeBuildInputs = with pkgs; [
                git # mac-slop.test.zsh, mac-backup.test.zsh and repo-push.test.zsh build their repos with it
                jq
                nodejs
                restic # mac-backup.test.zsh backs up to temp repositories with it
                zsh
              ];
            }
            ''
              cd ${./.}
              for t in home/bin/*.test.zsh home/lib/*.test.zsh; do
                zsh -f "$t"
              done
              node --test home/.claude/hooks/guard.test.mjs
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
      };
    };
}
