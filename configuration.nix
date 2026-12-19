{
  config,
  lib,
  pkgs,
  user,
  xcode,
  localConfig,
  hostName,
  ...
}:

let
  # Other accounts on this Mac that this one's system guards and lets in over SSH
  # (`sharedAccounts` in local/config.json), such as an account two people share. Each names its
  # `user`, its shared browsers' `browserPorts` (only that account may connect to them, or listen
  # on them), the tailnet addresses it may start connections to (`tailnetAllow`: 100.64.0.0/10
  # and fd7a:115c:a1e0::/48 addresses or ranges; none by default, like every other account), and
  # with `ssh` the environment variables its keys may set (`ssh.environment`). Its SSH keys are in
  # /etc/ssh/shared_keys.d/<user>, a root-owned file outside this public repo, so the account
  # can't add a key. The one exception is a phone claude-pool pairs to it: from the account's own
  # ~/.ssh/authorized_keys, sshd takes only the lines in claude-pool's phone-key form, whose key can
  # do nothing but run that account's claude-pool (phoneKeys, below). Checked here, since each value
  # lands in pf rules and sshd's configuration.
  octet = text: builtins.stringLength text <= 3 && lib.toInt text <= 255;
  tailnetAddress =
    address:
    let
      v4 = builtins.match "100\\.(0|[1-9][0-9]{0,2})\\.(0|[1-9][0-9]{0,2})\\.(0|[1-9][0-9]{0,2})(/([1-9][0-9]?))?" address;
      v6 = builtins.match "fd7a:115c:a1e0:([0-9a-f:]*[0-9a-f]|:)(/([1-9][0-9]{1,2}))?" address;
      second = lib.toInt (builtins.elemAt v4 0);
      v4Prefix = builtins.elemAt v4 4;
      v6Prefix = builtins.elemAt v6 2;
    in
    if v4 != null then
      second >= 64
      && second <= 127
      && builtins.all octet (lib.sublist 1 2 v4)
      && (v4Prefix == null || (lib.toInt v4Prefix >= 10 && lib.toInt v4Prefix <= 32))
    else
      v6 != null
      && !(lib.hasInfix ":::" address)
      && builtins.length (lib.splitString "::" address) <= 2
      && builtins.all (group: builtins.stringLength group <= 4) (
        lib.splitString ":" (lib.head (lib.splitString "/" address))
      )
      && (v6Prefix == null || (lib.toInt v6Prefix >= 48 && lib.toInt v6Prefix <= 128));
  sharedAccounts = map (
    account:
    let
      name = account.user;
      ports = account.browserPorts or [ ];
      allow = account.tailnetAllow or [ ];
      environment = (account.ssh or { }).environment or [ ];
    in
    assert lib.assertMsg (
      builtins.match "[a-z_][a-z0-9_-]{0,30}" name != null && name != user
    ) "sharedAccounts: bad user \"${name}\"";
    assert lib.assertMsg (builtins.all (
      port: builtins.isInt port && port > 1024 && port < 65536
    ) ports) "sharedAccounts.${name}: browserPorts must be port numbers above 1024";
    assert lib.assertMsg (builtins.all tailnetAddress allow)
      "sharedAccounts.${name}: tailnetAllow takes tailnet addresses and ranges only (100.64.0.0/10, fd7a:115c:a1e0::/48)";
    assert lib.assertMsg (builtins.all (
      variable: builtins.match "[A-Z][A-Z0-9_]*" variable != null
    ) environment) "sharedAccounts.${name}: ssh.environment takes variable names only";
    {
      inherit
        name
        ports
        allow
        environment
        ;
      ssh = account ? ssh;
    }
  ) (localConfig.sharedAccounts or [ ]);
  sshAccounts = builtins.filter (account: account.ssh) sharedAccounts;
  sshEnvironment = lib.unique (lib.concatMap (account: account.environment) sshAccounts);
  # With such an account, sshd reads keys only from /etc/ssh/shared_keys.d/<user> by default,
  # and an account's own ~/.ssh/authorized_keys only for the accounts named here (`sshOwnKeys` in
  # local/config.json; this one always). Failing closed matters: macOS finds an account by any
  # spelling of its name (ARCUS, its full name), and sshd's Match User sees only the spelling
  # typed, so a rule written for "arcus" alone could be stepped around.
  sshOwnKeys = lib.unique (
    [ user ]
    ++ map (
      name:
      assert lib.assertMsg (
        builtins.match "[a-z_][a-z0-9_-]{0,30}" name != null
        && !(builtins.elem name (map (account: account.name) sharedAccounts))
      ) "sshOwnKeys: \"${name}\" must be an account name, and not a shared account's";
      name
    ) (localConfig.sshOwnKeys or [ ])
  );
  # sshd's AuthorizedKeysCommand for the shared ssh accounts: ssh/phone_keys.py with their names
  # written in, on the store's python3 in isolated mode and without site (-IS: nixpkgs' python
  # adds the folders NIX_PYTHONPATH names at site time, isolated or not, so -I alone would let the
  # environment load code). It prints, for one of those accounts only, the lines of its
  # ~/.ssh/authorized_keys that are exactly claude-pool's phone-key form (restrict,
  # a forced `<home>/coding/claude-pool/claude-pool remote serve <the key's id>`, and nothing that
  # widens it), rebuilt from their checked parts, so the account can let in its paired phones but
  # can't give itself a shell key. sshd runs it as phoneKeysUser, a hidden service account with a
  # group of its own, which may only search that home and ~/.ssh and read authorized_keys (the
  # activation below).
  phoneKeysUser = "_phonekeys";
  phoneKeys =
    let
      source = builtins.readFile ./ssh/phone_keys.py;
      marker = "\nACCOUNTS = frozenset()  # the shared ssh accounts: configuration.nix writes them in\n";
      accounts = "\nACCOUNTS = frozenset(${builtins.toJSON (map (account: account.name) sshAccounts)})\n";
    in
    assert lib.assertMsg (lib.hasInfix marker source)
      "ssh/phone_keys.py has no ACCOUNTS line to write the accounts into";
    pkgs.writeScript "phone-keys" (
      "#!${pkgs.python3.interpreter} -IS\n" + builtins.replaceStrings [ marker ] [ accounts ] source
    );
  # Installed root-owned outside the store, since sshd refuses a command in a folder its group can
  # write (it checks every folder up from the command's real path, and /nix/store is group nixbld,
  # 1775), and replaced whole. Then each shared ssh account lets phoneKeysUser search its home and
  # ~/.ssh and read ~/.ssh/authorized_keys with ACLs that the account adds itself (sudo -u), so a
  # link it planted leads only where it could already write; ~/.ssh hands that read on to each file
  # made in it, so the file claude-pool replaces whole stays readable. Nothing else changes: an
  # ~/.ssh that is missing is made 0700. The account can take these ACLs away again, which only
  # stops its phones (phone-keys then prints nothing). An account made later gets them at the next
  # switch.
  phoneKeysActivation = lib.optionalString (sshAccounts != [ ]) (
    ''
      tmp=$(/usr/bin/mktemp /etc/ssh/.phone-keys.XXXXXX)
      /bin/cat ${phoneKeys} > "$tmp"
      /usr/sbin/chown root:wheel "$tmp"
      /bin/chmod 0555 "$tmp"
      /bin/mv -f "$tmp" /etc/ssh/phone-keys
    ''
    + lib.concatMapStrings (
      account:
      let
        as = "/usr/bin/sudo -n -u ${account.name} --";
      in
      ''
        if /usr/bin/id -u ${account.name} >/dev/null 2>&1 && [ -d ~${account.name} ]; then
          home=~${account.name}
          { ${as} /bin/mkdir -p -m 0700 "$home/.ssh" &&
            ${as} /bin/chmod +a "user:${phoneKeysUser} allow search" "$home" "$home/.ssh" &&
            ${as} /bin/chmod +a "user:${phoneKeysUser} allow read,file_inherit,only_inherit" "$home/.ssh" &&
            { [ ! -f "$home/.ssh/authorized_keys" ] ||
              ${as} /bin/chmod +a "user:${phoneKeysUser} allow read" "$home/.ssh/authorized_keys"; }
          } || echo "warning: sshd can't read the phone keys of ${account.name} until this works" >&2
        fi
      ''
    ) sshAccounts
  );

  # mac-backup's ssh targets (home/bin/mac-backup) that this Mac serves: those whose
  # `serve.host` is its LocalHostName (flake.nix, hostName). Each one's `serve.key`, made by
  # `mac-backup init` on the Mac backed up, logs in to backupUser, a hidden account with no
  # password that owns backupHome, and can do nothing but run rclone's restic server,
  # append-only, on that target's folder in it: restic's snapshots go in and are read back, and
  # nothing there can be deleted or overwritten (only restic's own lock files come and go), nor
  # can the key run any other command or forward anything. The keys are in a root-owned file
  # the account can't change, /etc/ssh/mac-backup-keys, and since only that account and root
  # can write backupHome, neither can my own account's SSH keys (which the other Mac may hold too).
  # sshd's Match User sees the name as typed, so another spelling of it finds no keys at all.
  backupUser = "_macbackup";
  backupHome = "/var/mac-backup";
  backup = if (localConfig.backup or null) == null then { } else localConfig.backup;
  sameHost =
    name: hostName != null && builtins.isString name && lib.toLower name == lib.toLower hostName;
  servedTargets = builtins.filter (target: sameHost (target.serve.host or null)) (
    backup.targets or [ ]
  );
  backupKeys = lib.concatMapStrings (
    target:
    lib.optionalString (target.serve ? key) ''
      restrict,command="${pkgs.rclone}/bin/rclone serve restic --stdio --append-only --config /dev/null ${backupHome}/${target.name}" ${target.serve.key}
    ''
  ) servedTargets;
  # The home made by hand rather than by sysadminctl, which would fill it with a user's folders.
  # Time Machine leaves it out: it is the other Mac's backup, encrypted. Remote Login takes only
  # the accounts in com.apple.access_ssh when that group exists (the Mac's Sharing settings).
  backupServeActivation =
    if servedTargets == [ ] then
      ''
        /bin/rm -f /etc/ssh/mac-backup-keys
      ''
    else
      ''
        /bin/mkdir -p ${backupHome}
        /usr/sbin/chown ${backupUser}:${backupUser} ${backupHome}
        /bin/chmod 0700 ${backupHome}
        /usr/bin/tmutil addexclusion ${backupHome} 2>/dev/null || true
        tmp=$(/usr/bin/mktemp /etc/ssh/.mac-backup-keys.XXXXXX)
        /bin/cat > "$tmp" <<'MAC_BACKUP_KEYS'
        ${backupKeys}MAC_BACKUP_KEYS
        /usr/sbin/chown root:wheel "$tmp"
        /bin/chmod 0644 "$tmp"
        /bin/mv -f "$tmp" /etc/ssh/mac-backup-keys
        if /usr/bin/dscl . -read /Groups/com.apple.access_ssh >/dev/null 2>&1 &&
          ! /usr/sbin/dseditgroup -o checkmember -m ${backupUser} com.apple.access_ssh >/dev/null 2>&1; then
          /usr/sbin/dseditgroup -o edit -a ${backupUser} -t user com.apple.access_ssh
        fi
      '';

  # noah-os's sign-in vault (`noah signin`) runs as signinUser, a hidden service account, so the
  # 1Password service account token it holds is out of reach of my own account and every agent
  # in it. Its daemon, token and folders are placed by noah-os's installer
  # (signin-helper/install.sh), not here: they belong to the code that uses them, and /var/run is
  # emptied at every boot, which a rebuild would not notice.
  signinUser = "_nbsignin";
in
{
  # Determinate already manages the Nix daemon, so nix-darwin shouldn't.
  nix.enable = false;

  nixpkgs.config.allowUnfree = true;

  users = lib.mkMerge [
    { users.${user}.home = "/Users/${user}"; }
    # phoneKeysUser (above): a hidden service account with no shell, no home and a group of its own,
    # so it reads nothing through staff. uid and gid 410 are free here, among the services' users
    # below 500 and clear of Apple's and the Nix build users' (350 up).
    (lib.mkIf (sshAccounts != [ ]) {
      knownUsers = [ phoneKeysUser ];
      knownGroups = [ phoneKeysUser ];
      users.${phoneKeysUser} = {
        uid = 410;
        gid = 410;
        description = "SSH phone keys";
        home = "/var/empty";
        shell = "/usr/bin/false";
        isHidden = true;
      };
      groups.${phoneKeysUser} = {
        gid = 410;
        description = "SSH phone keys";
      };
    })
    # backupUser (above), on a Mac that serves a backup target: hidden, with no password, and a
    # shell only so sshd can run its keys' one command. uid and gid 411, next to phoneKeysUser's.
    (lib.mkIf (servedTargets != [ ]) {
      knownUsers = [ backupUser ];
      knownGroups = [ backupUser ];
      users.${backupUser} = {
        uid = 411;
        gid = 411;
        description = "mac-backup served repositories";
        home = backupHome;
        createHome = false;
        shell = "/bin/sh";
        isHidden = true;
      };
      groups.${backupUser} = {
        gid = 411;
        description = "mac-backup served repositories";
      };
    })
    # signinUser (above): hidden, with no shell, no home and a group of its own. uid and gid 412,
    # next to backupUser's.
    {
      knownUsers = [ signinUser ];
      knownGroups = [ signinUser ];
      users.${signinUser} = {
        uid = 412;
        gid = 412;
        description = "Noah sign-in vault";
        home = "/var/empty";
        shell = "/usr/bin/false";
        isHidden = true;
      };
      groups.${signinUser} = {
        gid = 412;
        description = "Noah sign-in vault";
      };
    }
  ];

  system = {
    primaryUser = user;
    stateVersion = 6;
    defaults = {
      # The settings that belong to a person (dark mode, key repeat, Finder, the trackpad, the
      # Dock's look) are in home.nix (targets.darwin.defaults), so every account on this Mac
      # gets them. These are the Mac's own, and the Dock's pinned apps, which only nix-darwin
      # can write.
      dock = {
        persistent-apps = [
          "/Applications/Google Chrome.app"
        ]
        # The agents' shared browsers, each opened from a launcher (home/bin/agent-browser-launchers)
        ++ map (browser: "/Users/${user}/Applications/${browser.name}.app") localConfig.browsers
        ++ [
          "/System/Applications/App Store.app"
          "/Applications/WezTerm.app"
          "/Applications/1Password.app"
          "/System/Applications/iPhone Mirroring.app"
          "/System/Applications/System Settings.app"
          "/Applications/ColorSlurp.app" # from the App Store, installed by hand
        ];
        persistent-others = [
          {
            folder = {
              path = "/Users/${user}/Downloads";
              arrangement = "date-modified"; # newest first
            };
          }
        ];
      };
      # Device security, as a security review asks of every laptop that touches company data
      # (FileVault, a screen lock within 5 minutes, prompt updates, a firewall).
      # home/bin/mac-check reports all of them.
      SoftwareUpdate.AutomaticallyInstallMacOSUpdates = true;
      # Full paths: a bare domain here would land in root's own preferences, which
      # macOS never reads for these.
      CustomSystemPreferences = {
        "/Library/Preferences/com.apple.SoftwareUpdate" = {
          AutomaticCheckEnabled = true;
          AutomaticDownload = true;
          CriticalUpdateInstall = true; # security responses and system data files
          ConfigDataInstall = true;
        };
        "/Library/Preferences/com.apple.commerce".AutoUpdate = true; # App Store apps
      };
    };
  };

  system.activationScripts.postActivation.text = ''
    # The display sleeps, and so locks, after 5 minutes idle, on battery and on power.
    # (power.sleep.display only sets the power adapter profile.)
    pmset -a displaysleep 5

    # Homebrew's JDK as the system Java, so /usr/bin/java and java_home find it. Homebrew
    # keeps it out of /Library/Java on its own (keg-only).
    ln -sfn /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk /Library/Java/JavaVirtualMachines/openjdk-21.jdk
  ''
  + phoneKeysActivation
  + backupServeActivation;

  # Touch ID or my Apple Watch for sudo (a double-click of its side button), including
  # inside herdr and other terminal multiplexers. The Watch covers a keyboard without Touch ID.
  security.pam.services.sudo_local = {
    touchIdAuth = true;
    watchIdAuth = true;
    reattach = true;
  };

  # Root commands agents may run without a password, so long missions don't stop for a password
  # (Noah, 2026-12-18). Each one either only reads or has fixed arguments, and none of them runs
  # code an agent can edit: no darwin-rebuild (it builds this repo, which agents edit, so it would
  # be root for anyone who can write here) and no shells. Everything else still asks for Touch ID.
  security.sudo.extraConfig = ''
    Cmnd_Alias AGENT_READ = /usr/bin/du, /usr/bin/tmutil listlocalsnapshots *, /usr/sbin/lsof
    Cmnd_Alias AGENT_SPACE = /usr/bin/tmutil thinlocalsnapshots *, /usr/bin/tmutil deletelocalsnapshots *, /nix/var/nix/profiles/default/bin/nix-collect-garbage --delete-older-than 14d
    Cmnd_Alias AGENT_PORTAL = /Library/Application\ Support/noahbrauner/bin/install.sh ""
    ${user} ALL=(root) NOPASSWD: AGENT_READ, AGENT_SPACE, AGENT_PORTAL
  '';

  launchd.daemons = {
    # What other accounts on this Mac (a friend's, and the services' own users) may not reach,
    # enforced by pf, since every account shares 127.0.0.1 and the Mac's one tailnet:
    # - ${user}'s shared browsers: their DevTools ports (`browsers` in local/config.json) take
    #   no password, and whatever connects to one drives that signed-in Chrome. Only ${user}'s
    #   processes may connect.
    # - ${user}'s tailnet: Tailscale signs the whole Mac in, so every account would otherwise
    #   reach every device on it (King, the phone). Other people's accounts (uid 500 and up)
    #   can't start a connection to it; connections coming in (their own phone over SSH, through
    #   a machine share) and MagicDNS still work. Services' users are below 500 and unaffected.
    # - `sharedAccounts` (above): each one's browser ports, which only that account may connect
    #   to (${user} neither), and the tailnet addresses it alone may reach. An account that
    #   doesn't exist yet gets its rules once it does.
    # The rules live in an anchor under com.apple, which /etc/pf.conf loads. A reload of pf.conf
    # (macOS, a VPN client) can drop them, and accounts come and go, so this job checks every
    # 15 seconds and loads them again when either changed. Log: /var/log/account-guard.log.
    account-guard = {
      script = ''
        anchor=com.apple/account-guard
        # The browser guard's earlier anchor, before this job also guarded the tailnet.
        /sbin/pfctl -a com.apple/agent-browsers -F rules >/dev/null 2>&1 || true
        owner=$(/usr/bin/id -u ${user})
        tailnet='{ 100.64.0.0/10, fd7a:115c:a1e0::/48 }'
        magicdns='{ 100.100.100.100, fd7a:115c:a1e0::53 }'
        loaded=
        while :; do
          others=$(/usr/bin/dscl . -list /Users UniqueID |
            /usr/bin/awk -v owner="$owner" '$2 >= 500 && $2 != owner { printf "%s ", $2 }')
          # Only ${user} may connect to its browsers' ports (out), or listen on them (in: for a
          # connection coming in, pf's user is the one listening), so no other account can stand
          # in for one of those browsers while it is closed.
          rules="${
            lib.optionalString ((localConfig.browsers or [ ]) != [ ]) (
              let
                ports = lib.concatMapStringsSep " " (browser: toString browser.port) localConfig.browsers;
              in
              "block out quick proto tcp from any to 127.0.0.1 port { ${ports} } user != ${user}\n"
              + "block in quick on lo0 proto tcp from any to 127.0.0.1 port { ${ports} } user != ${user}\n"
            )
          }"
          # The shared accounts' rules, which come before the tailnet's blocks for the others.
          shared=
          ${lib.concatMapStrings (account: ''
            if uid=$(/usr/bin/id -u ${account.name} 2>/dev/null) && [ "$uid" -ge 500 ]; then
              shared="''${shared}${
                lib.optionalString (account.ports != [ ]) (
                  let
                    ports = lib.concatMapStringsSep " " toString account.ports;
                  in
                  "block out quick proto tcp from any to 127.0.0.1 port { ${ports} } user != $uid\n"
                  + "block in quick on lo0 proto tcp from any to 127.0.0.1 port { ${ports} } user != $uid\n"
                )
              }${
                lib.optionalString (account.allow != [ ])
                  "pass out quick on ! lo0 proto { tcp udp } from any to { ${lib.concatStringsSep ", " account.allow} } user $uid\n"
              }"
            fi
          '') sharedAccounts}
          blocks=
          if [ -n "$others" ]; then
            blocks=$(printf '%s\n' \
              "pass out quick on ! lo0 proto { tcp udp } from any to $magicdns port 53 user { $others}" \
              "block out quick on ! lo0 proto tcp from any to $tailnet flags S/SA user { $others}" \
              "block out quick on ! lo0 proto udp from any to $tailnet user { $others}")
          fi
          if [ "$rules$shared$blocks" != "$loaded" ] || ! /sbin/pfctl -a "$anchor" -s rules 2>/dev/null | /usr/bin/grep -q .; then
            if printf '%s\n' "$rules$shared$blocks" | /sbin/pfctl -a "$anchor" -f - 2>&1; then
              loaded=$rules$shared$blocks
              echo "$(/bin/date -u +%FT%TZ) rules loaded:"
              printf '%s\n' "$loaded"
            # pf takes an anchor whole or not at all: a shared account's rules it can't load must
            # not cost everyone else theirs.
            elif [ -n "$shared" ] && printf '%s\n' "$rules$blocks" | /sbin/pfctl -a "$anchor" -f - 2>&1; then
              loaded=$rules$shared$blocks
              echo "$(/bin/date -u +%FT%TZ) the shared accounts' rules failed to load; loaded the rest:"
              printf '%s\n' "$rules$blocks"
            fi
          fi
          if ! /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q '^Status: Enabled'; then
            /sbin/pfctl -E >/dev/null 2>&1 && echo "$(/bin/date -u +%FT%TZ) pf enabled"
          fi
          /bin/sleep 15
        done
      '';
      serviceConfig = {
        RunAtLoad = true;
        KeepAlive = true;
        StandardOutPath = "/var/log/account-guard.log";
        StandardErrorPath = "/var/log/account-guard.log";
      };
    };

    # The fans (apps/fan-control), automatic or at a speed set with `fan-speed` (home/bin) for a
    # while: root, since only root can write to the SMC. It reads the one-line request only
    # ${user}'s account can write, never goes below the fans' minimum, and hands them back to macOS
    # when a set speed runs out, when the CPU passes 90°C, when the temperature reading (the
    # sensor log below) goes stale, and when it stops. On with `fanControl` in local/config.json.
    fan-control =
      let
        fanControl = pkgs.runCommandCC "fan-control" { } ''
          mkdir -p $out/bin
          $CC -O2 -Wall -Wextra -framework IOKit -o $out/bin/fan-control ${./apps/fan-control/fan-control.c}
        '';
      in
      lib.mkIf (localConfig.fanControl or false) {
        command = "${fanControl}/bin/fan-control daemon '/Users/${user}/Library/Application Support/fan-control/request' /Users/Shared/fan-control.json";
        serviceConfig = {
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 10;
          StandardErrorPath = "/var/log/fan-control.log";
        };
      };

    # The Studio's sensor log (apps/studio-sensors): macmon's power, load, memory pressure and
    # temperatures every 10 seconds, plus who is using the Mac and the network, in
    # /Users/Shared/studio-sensors for every account and for `studio-stats` (home/bin) over ssh
    # from other Macs. It runs as the
    # account `studioSensors.user` names in local/config.json (a friend's, at his request), from
    # boot, logged in or not; a Mac whose local config names none gets no job.
    studio-sensors =
      let
        # 26.05's macmon (0.6.1) panics reading the M5 Max's sensors; 0.11.0 reads them.
        # Drop this once the channel has 0.11 or newer.
        macmon = pkgs.macmon.overrideAttrs (old: rec {
          version = "0.11.0";
          src = pkgs.fetchFromGitHub {
            owner = "vladkens";
            repo = "macmon";
            tag = "v${version}";
            hash = "sha256-TWrT5NG8XW/C7rgKMw06s+Ynsvly6bM1s+ffcV19tgo=";
          };
          cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
            inherit (old) pname;
            inherit version src;
            hash = "sha256-H6CaEsLR1yXtMTU8m30P1nUSG2QidK+IaOwzn6zgRxk=";
          };
          # It samples launchd, which the build sandbox can't see.
          checkFlags = [ "--skip=procs::tests::samples_current_process" ];
        });
      in
      lib.mkIf ((localConfig.studioSensors or null) != null) {
        path = [
          macmon
          pkgs.python3
        ];
        command = "${pkgs.python3}/bin/python3 -I ${./apps/studio-sensors/studio-sensors}";
        serviceConfig = {
          UserName = localConfig.studioSensors.user;
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 30;
          ProcessType = "Background";
          LowPriorityIO = true;
          StandardErrorPath = "/Users/Shared/studio-sensors.log";
        };
      };
  };

  # The Hue Bridge sits alone on a private cable to the Studio's built-in Ethernet port (en0):
  # the Mac is 192.168.77.1, the bridge 192.168.77.10. This job owns that link. It does
  # nothing on a Mac whose en0 is not wired Ethernet (the MacBook's en0 is Wi-Fi), so it can
  # never hand out addresses on someone else's network.
  # - DHCP: macOS's bootpd (enabled by hand on the Studio) gives the bridge its reserved
  #   address with the Mac as router and DNS. With no gateway the bridge's main program
  #   restarted about every 40 seconds for days (fixed 2026-11-20 by giving it one).
  # - A way out for the bridge and only the bridge: IPv4 forwarding and a NAT rule for its one
  #   address in pf's com.apple anchor (which /etc/pf.conf already loads), so it can set its
  #   clock and update its 2020 firmware. Nobody on another network can route through the Mac
  #   to the bridge link or the tailnet, and the bridge can't reach the tailnet.
  # - DNS: dnsmasq on the link address only.
  # Logs: /var/log/hue-bridge-dns.log (the bridge's lookups) and /var/log/hue-bridge-nat.log
  # (pf's state and the bridge's connections every minute), each cut at 2 MB.
  # The bridge's hardware address lives in local/config.json (`hueBridge.mac`), not in this
  # public repo; a Mac whose local config names no bridge gets no job at all.
  launchd.daemons.hue-bridge-nat = lib.mkIf (localConfig ? hueBridge) {
    script = ''
      if ! /usr/sbin/networksetup -listallhardwareports | /usr/bin/grep -A1 -x 'Hardware Port: Ethernet' | /usr/bin/grep -qx 'Device: en0'; then
        echo "en0 is not a wired Ethernet port on this Mac: no bridge link here, nothing to do" >&2
        exec /bin/sleep 3600
      fi
      # Wait for the link's own address: at boot en0 has none yet, and dnsmasq on macOS exits
      # when its listen address is missing (bind-dynamic is Linux only).
      until /sbin/ifconfig en0 2>/dev/null | /usr/bin/grep -q '^[[:space:]]*inet 192\.168\.77\.1 netmask 0xffffff00 '; do /bin/sleep 10; done
      if [ -f /etc/bootpd.plist ] && [ ! -f /etc/bootpd.plist.before-hue ]; then /bin/cp -p /etc/bootpd.plist /etc/bootpd.plist.before-hue; fi
      /bin/cat > /etc/bootpd.plist <<'PLIST'
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
        <key>bootp_enabled</key><false/>
        <key>detect_other_dhcp_server</key><array><string>en0</string></array>
        <key>dhcp_enabled</key><array><string>en0</string></array>
        <key>reply_threshold_seconds</key><integer>0</integer>
        <key>Subnets</key>
        <array>
          <dict>
            <key>name</key><string>hue-bridge</string>
            <key>net_address</key><string>192.168.77.0</string>
            <key>net_mask</key><string>255.255.255.0</string>
            <key>net_range</key><array><string>192.168.77.10</string><string>192.168.77.50</string></array>
            <key>allocate</key><false/>
            <key>use_server_config</key><false/>
            <key>lease_min</key><integer>86400</integer>
            <key>lease_max</key><integer>86400</integer>
            <key>dhcp_router</key><string>192.168.77.1</string>
            <key>dhcp_domain_name_server</key><array><string>192.168.77.1</string></array>
          </dict>
        </array>
      </dict>
      </plist>
      PLIST
      /bin/cat > /etc/bootptab <<'TAB'
      %%
      # hostname   hwtype  hwaddr             ipaddr
      hue-bridge   1       ${localConfig.hueBridge.mac or ""}  192.168.77.10
      TAB
      /bin/launchctl kickstart -k system/com.apple.bootpd || true
      # Forwarding goes on only once pf is enabled with these blocks loaded: with forwarding on,
      # macOS stops checking which interface a packet for one of its addresses came in on.
      /sbin/pfctl -a com.apple/hue-bridge -f - <<'RULES' || { echo "pf rules not loaded: forwarding stays off" >&2; /usr/sbin/sysctl -w net.inet.ip.forwarding=0; exit 1; }
      nat on en10 inet from 192.168.77.10 to any -> (en10)
      nat on en1 inet from 192.168.77.10 to any -> (en1)
      block in quick on { en1 en10 } inet from any to 192.168.77.0/24
      block in quick on { en1 en10 } inet from any to 100.64.0.0/10
      block in quick on en0 inet from 192.168.77.0/24 to 100.64.0.0/10
      RULES
      /sbin/pfctl -E >/dev/null 2>&1 || true
      if ! /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q '^Status: Enabled'; then
        echo "pf is not enabled: forwarding stays off" >&2; /usr/sbin/sysctl -w net.inet.ip.forwarding=0; exit 1
      fi
      /usr/sbin/sysctl -w net.inet.ip.forwarding=1
      log=/var/log/hue-bridge-nat.log
      { /bin/date -u +%Y-%m-%dT%H:%M:%SZ; echo "started"; /sbin/pfctl -s info 2>&1 | /usr/bin/head -n 2
        /sbin/pfctl -a com.apple/hue-bridge -s nat 2>&1; /sbin/pfctl -a com.apple/hue-bridge -s rules 2>&1; } >> "$log"
      (
        while :; do
          # If pf or the blocks go away (a reload of /etc/pf.conf, pfctl -d), forwarding goes off
          # and the whole job restarts ($$ is dnsmasq after the exec) to set everything up again.
          if ! /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q '^Status: Enabled' ||
             ! /sbin/pfctl -a com.apple/hue-bridge -s rules 2>/dev/null | /usr/bin/grep -q .; then
            /usr/sbin/sysctl -w net.inet.ip.forwarding=0 >/dev/null
            echo "$(/bin/date -u +%FT%TZ) pf or its hue-bridge anchor is gone: forwarding off, restarting" >> "$log"
            kill $$
          fi
          # Turning Internet Sharing off sets forwarding back to 0 behind this job's back, which
          # cut the bridge off until its clock reset to 1980 (2026-12-15). pf and the blocks are
          # checked just above, so forwarding can go back on safely.
          if [ "$(/usr/sbin/sysctl -n net.inet.ip.forwarding)" != 1 ]; then
            /usr/sbin/sysctl -w net.inet.ip.forwarding=1 >/dev/null
            echo "$(/bin/date -u +%FT%TZ) forwarding was off (Internet Sharing resets it): on again" >> "$log"
          fi
          { /bin/date -u +%Y-%m-%dT%H:%M:%SZ
            states=$(/sbin/pfctl -s state 2>/dev/null | /usr/bin/grep -F '192.168.77.10:')
            echo "bridge states: $(printf '%s' "$states" | /usr/bin/grep -c .)"
            printf '%s\n' "$states" | /usr/bin/head -n 8; } >> "$log" 2>&1
          for f in "$log" /var/log/hue-bridge-dns.log; do
            if [ -f "$f" ] && [ "$(/usr/bin/stat -f %z "$f")" -gt 2000000 ]; then /bin/cp "$f" "$f.1"; : > "$f"; fi
          done
          /bin/sleep 60
        done
      ) &
      /usr/libexec/ApplicationFirewall/socketfilterfw --add ${pkgs.dnsmasq}/bin/dnsmasq >/dev/null
      /usr/libexec/ApplicationFirewall/socketfilterfw --unblockapp ${pkgs.dnsmasq}/bin/dnsmasq >/dev/null
      exec ${pkgs.dnsmasq}/bin/dnsmasq --keep-in-foreground --user=nobody --no-hosts \
        --listen-address=192.168.77.1 --bind-dynamic --except-interface=lo0 \
        --resolv-file=/etc/resolv.conf --cache-size=200 --log-queries --log-facility=-
    '';
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      StandardErrorPath = "/var/log/hue-bridge-dns.log";
    };
  };

  # home-manager owns the interactive shell (home.nix). Left on, nix-darwin's /etc/zshrc
  # runs its own compinit with a different fpath, so the two rewrite ~/.zcompdump on
  # every launch (about 1.5s per new shell), and loads a prompt starship then replaces.
  programs.zsh = {
    enableCompletion = false;
    enableBashCompletion = false;
    promptInit = "";
  };

  # SSH into the `sharedAccounts` that have `ssh`: their keys come only from a root-owned file,
  # /etc/ssh/shared_keys.d/<user> (%u is the account's real name, however it was typed), never
  # from the account's own ~/.ssh/authorized_keys, which stays in use only for `sshOwnKeys` (above).
  # Not /etc/ssh/authorized_keys.d: nix-darwin refuses to activate while that folder exists.
  # The one exception is AuthorizedKeysCommand, phone-keys (phoneKeys, above), run for every
  # account: for a shared ssh account it prints the claude-pool phone keys in that account's own
  # file, and for any other account nothing. It gets %u and %U (the uid) and checks both against the
  # account it looks up itself. A key in the root-owned file may set the variables the account
  # names with environment="NAME=value" (who is connecting, for commits; advisory, since the
  # account can also set them itself); a phone key sets none. sshd allows PermitUserEnvironment
  # only outside a Match block, so it names those variables for every account, which may set
  # nothing else. This file (100-nix-darwin.conf) comes before sshd_config's own
  # AuthorizedKeysFile and nix-darwin's 101-authorized-keys.conf, and sshd keeps the first value it
  # reads, so its AuthorizedKeysFile and AuthorizedKeysCommand are the ones used; a Match block
  # here ends with the file. That leaves 101's command, which prints the keys in
  # users.users.<name>.openssh.authorizedKeys, unused for every account, so setting such a key
  # while a shared account has ssh is an error (the assertion below).
  # Every account but Noah's and `sshOwnKeys` takes keys only: no password or keyboard-interactive
  # login. Written as "everyone except" because Match User compares the name as typed and macOS
  # logs in ARCUS as arcus; a shared account's password is for fast user switching at the Mac.
  # On a Mac that serves a backup target, backupUser (above) takes keys from its own root-owned
  # file only, and no AuthorizedKeysCommand: a value in a matching Match block wins over the
  # global one, wherever that is.
  services.openssh.extraConfig =
    lib.optionalString (sshAccounts != [ ]) (
      lib.optionalString (sshEnvironment != [ ]) ''
        PermitUserEnvironment ${lib.concatStringsSep "," sshEnvironment}
      ''
      + ''
        AuthorizedKeysFile /etc/ssh/shared_keys.d/%u
        AuthorizedKeysCommand /etc/ssh/phone-keys %u %U
        AuthorizedKeysCommandUser ${phoneKeysUser}
      ''
    )
    + lib.optionalString (servedTargets != [ ]) ''
      Match User ${backupUser}
        AuthorizedKeysFile /etc/ssh/mac-backup-keys
        AuthorizedKeysCommand none
        PasswordAuthentication no
        KbdInteractiveAuthentication no
        AuthenticationMethods publickey
        PermitTTY no
        PermitUserRC no
        DisableForwarding yes
    ''
    + lib.optionalString (sshAccounts != [ ]) ''
      Match User ${lib.concatStringsSep "," sshOwnKeys}
        AuthorizedKeysFile .ssh/authorized_keys
      Match User *,${lib.concatMapStringsSep "," (name: "!" + name) ([ user ] ++ sshOwnKeys)}
        PasswordAuthentication no
        KbdInteractiveAuthentication no
        AuthenticationMethods publickey
    '';
  # Every Mac shares one dotfiles-local, so one that is neither the Mac backed up nor one that
  # serves a target gets no backup jobs (home.nix): said at each rebuild, in case this Mac's
  # name changed (System Settings, General, Sharing, Local hostname).
  warnings =
    lib.optional
      (
        hostName != null
        && builtins.isString (backup.host or null)
        && !sameHost backup.host
        && servedTargets == [ ]
      )
      "backup.host is ${backup.host} and no backup target names ${hostName} in serve.host, so this Mac runs no backups and serves none";
  assertions = [
    {
      assertion = builtins.all (
        target:
        builtins.match "[A-Za-z0-9][A-Za-z0-9._-]*" (target.name or "") != null
        &&
          builtins.match "ssh-ed25519 [A-Za-z0-9+/]+=*( [A-Za-z0-9@._-]+)?" (
            target.serve.key or "ssh-ed25519 A"
          ) != null
      ) servedTargets;
      message = "backup.targets: a target this Mac serves needs a name (letters, digits, . _ -) and a serve.key that mac-backup init made (ssh-ed25519)";
    }
    {
      # Each one's folder in backupHome, on a disk that ignores case.
      assertion =
        let
          names = map (
            target: if builtins.isString (target.name or null) then lib.toLower target.name else ""
          ) servedTargets;
        in
        lib.length (lib.unique names) == lib.length names;
      message = "backup.targets: two targets this Mac serves have the same name (in any case)";
    }
    {
      assertion =
        sshAccounts == [ ]
        || builtins.all (
          account:
          account.openssh.authorizedKeys.keys == [ ] && account.openssh.authorizedKeys.keyFiles == [ ]
        ) (builtins.attrValues config.users.users);
      message = "users.users.<name>.openssh.authorizedKeys would go unused: with a shared ssh account, sshd's AuthorizedKeysCommand is phone-keys (configuration.nix, services.openssh.extraConfig)";
    }
  ];

  # Dev servers (Expo, Firebase emulator, Proxyman, Android emulator) all bind
  # listening sockets; the firewall asks before an unsigned one takes connections.
  # blockAllIncoming stays false so localhost development still works. Stealth mode
  # stays off: it drops the HomePod's AirPlay clock replies (PTP), so audio to it
  # never syncs and stays silent.
  networking.applicationFirewall = {
    enable = true;
    enableStealthMode = false;
    blockAllIncoming = false;
    allowSigned = true;
    allowSignedApp = true;
  };

  nix-homebrew = {
    enable = true;
    inherit user;
    # Take over a Homebrew installed the normal way instead of erroring out.
    # Harmless on a Mac that has never had Homebrew.
    autoMigrate = true;
    # nix-homebrew's brew sets "nix" as Homebrew's own git revision before and after an update,
    # and since 7.0.17 Homebrew takes only a real revision there: without these, every
    # `brew update` fails ("update-report should not be called directly!") and stops the daily
    # mac-update. One revision for both says Homebrew itself did not change, which is true: Nix
    # updates it, not brew.
    extraEnv =
      let
        unchanged = lib.strings.replicate 40 "0";
      in
      {
        HOMEBREW_UPDATE_BEFORE = unchanged;
        HOMEBREW_UPDATE_AFTER = unchanged;
      };
  };

  homebrew = {
    enable = true;
    onActivation = {
      # "zap" removes anything not listed below, so this list is the single source of
      # truth: add a new tool here, never with a bare `brew install`, or the next
      # rebuild deletes it.
      cleanup = "zap";
      # A rebuild only installs and removes, so it stays quick. Upgrades happen daily in
      # mac-update (home/bin/mac-update).
      autoUpdate = false;
      upgrade = false;
      extraFlags = [ "--force" ];
    };
    taps = [
      "meta/fb" # idb-companion (Facebook's tap, now under Meta)
      "cameroncooke/axe" # axe
    ];
    brews = [
      "herdr" # terminal workspace manager for AI coding agents
      "gh" # GitHub CLI
      "age" # encrypts the Claude pool's shared tokens
      "php"
      "cocoapods"
      "fastlane"
      "openjdk@21" # Java toolchain for Android/Gradle builds
      "bundletool" # reads Android App Bundles (manifest checks before a Play upload)
      "cameroncooke/axe/axe" # iOS simulator accessibility automation, for app tests
      "ffmpeg" # ffprobe, for video tests
      "tectonic" # self-contained LaTeX engine
      "poppler" # pdftotext, pdfimages
      "tidy-html5" # HTML checks
      "cliclick" # scripted mouse and keyboard control
      "terminal-notifier" # macOS notifications from scripts (mac-check, mac-update)
      "xcodegen" # generates the claude-pool iOS app's Xcode project
      "lima" # Linux VMs, for testing claude-pool's Linux and WSL support end to end
      "cloudflared" # Cloudflare Tunnel, for sites served from this Mac
      "dafny" # verification-aware language with z3, for the CS2520r verified checker (formula disabled 2027-11-10)
    ]
    # These build against the full Xcode app, so a Mac without it yet leaves them out.
    ++ lib.optionals xcode [
      "meta/fb/idb-companion" # iOS simulator automation, for app tests
    ];
    casks = [
      "wezterm"
      "1password"
      "1password-cli" # op, for saving and reading secrets from scripts
      "google-chrome"
      "visual-studio-code"
      "codex" # OpenAI's coding agent CLI (the `co` alias)
      "xcodes-app"
      "proxyman"
      "gcloud-cli" # Google Cloud CLI
      "alt-tab" # ⌘Tab through every window, so each Chrome profile's window is one key away
      "hammerspoon" # app hotkeys (home/.hammerspoon/init.lua)
      "maccy" # clipboard history on ⌃⌘V
      # Objective-See: an outbound firewall, an alert when something installs itself to run
      # in the background, and an alert when the mic or camera turns on.
      "lulu"
      "blockblock"
      "oversight"
      "tailscale-app" # private network, so the claude-pool iOS app reaches this Mac's sessions over SSH
      "claude" # Claude desktop
      "slack"
      "zoom"
      "logi-options+" # the Logitech mouse's buttons and scrolling
      "sf-symbols" # Apple's symbol browser, for app icons and UI
      "android-studio" # Android builds of the apps
      "markedit" # a plain Markdown editor
      "keychron-assistant" # the Keychron Q1 Ultra's keys and firmware
    ];
    # No masApps: once any App Store app is listed, zap uninstalls every App Store app that
    # isn't (on a Studio it took GarageBand, iMovie, Keynote, Numbers and Pages). Install these
    # from the App Store by hand instead: ColorSlurp (1287239339), Transporter (1450874784),
    # Amphetamine on a laptop (937984704).
  };
}
