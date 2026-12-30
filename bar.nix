# `bar off` (home/bin/bar) turns the Lilac Moon bar off until `bar on`, through reboots and
# rebuilds: while its file is there, launchd neither keeps SketchyBar alive nor lets it start at
# login (the wrapper exits at once), and macOS's own menu bar shows. Removing the file starts it
# again. Noah's Mac (apps/noahs-mac/Sources/Bar.swift) reads the same file. Imported by home.nix.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  off = "${config.home.homeDirectory}/.local/state/bar-off";
in
{
  launchd.agents.sketchybar.config = lib.mkIf config.programs.sketchybar.enable {
    KeepAlive = lib.mkForce { PathState.${off} = false; };
    Program = lib.mkForce (
      toString (
        pkgs.writeShellScript "sketchybar-unless-off" ''
          [ -e ${lib.escapeShellArg off} ] && exit 0
          exec ${lib.getExe config.programs.sketchybar.finalPackage}
        ''
      )
    );
  };
}
