{ lib, ... }:
let
  mediaConvert =
    pkgs:
    let
      plan = pkgs.writeText "media-convert-plan.jq" (builtins.readFile ./media-convert.jq);
    in
    pkgs.writeShellApplication {
      name = "media-convert";
      runtimeInputs = [
        pkgs.ffmpeg
        pkgs.jq
        pkgs.coreutils
        pkgs.gnused
        pkgs.findutils
      ];
      meta.mainProgram = "media-convert";
      text = ''
        PLAN_JQ=${lib.escapeShellArg "${plan}"}
      ''
      + builtins.readFile ./media-convert.sh;
    };
in
{
  perSystem =
    { pkgs, ... }:
    {
      packages = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        media-convert = mediaConvert pkgs;
      };
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        media-convert = mediaConvert pkgs;
      };
    };

  flake.modules.nixos.mediaConvert =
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
        (mediaConvert pkgs)
      ];
    };
}
