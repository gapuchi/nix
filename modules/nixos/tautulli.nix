{ ... }:
{
  flake.modules.nixos.tautulli = {
    services.tautulli.enable = true;
  };
}
