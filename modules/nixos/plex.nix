{ ... }:
{
  flake.modules.nixos.plex = {
    services.plex = {
      enable = true;
      openFirewall = true;
    };
    users.users.plex.extraGroups = [ "media" ];
  };
}
