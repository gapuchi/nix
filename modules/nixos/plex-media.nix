{ lib, ... }:
let
  # nixpkgs' default ffmpeg (the "small" build) enables VAAPI on Linux,
  # including hevc_vaapi. This does not use Jellyfin's ffmpeg fork.
  plexMedia =
    pkgs:
    let
      plan = pkgs.writeText "plex-media-plan.jq" (builtins.readFile ./plex-media.jq);
    in
    pkgs.writeShellApplication {
      name = "plex-media";
      runtimeInputs = [
        pkgs.ffmpeg
        pkgs.jq
        pkgs.coreutils
        pkgs.gnused
        pkgs.findutils
      ];
      meta = {
        description = "Standardize and convert Plex media with AMD VAAPI";
        mainProgram = "plex-media";
      };
      text = ''
        PLAN_JQ=${lib.escapeShellArg "${plan}"}
      ''
      + builtins.readFile ./plex-media.sh;
    };
in
{
  perSystem =
    { pkgs, ... }:
    {
      packages = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        plex-media = plexMedia pkgs;
      };
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        plex-media = plexMedia pkgs;
      };
    };

  flake.modules.nixos.plexMedia =
    { config, pkgs, ... }:
    {
      hardware.graphics.enable = true;

      users.groups.media = { };

      users.users.${config.my.nixos.username}.extraGroups = [
        "media"
        "render"
        "video"
      ];

      environment.systemPackages = [
        pkgs.ffmpeg
        (plexMedia pkgs)
      ];
    };
}
