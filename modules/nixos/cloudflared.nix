{ inputs, ... }:
{
  flake.modules.nixos.cloudflared =
    { pkgs, config, ... }:
    {
      age.secrets.cloudflared-token.file = "${inputs.nix-private}/secrets/cloudflared-token.age";

      # Remotely managed tunnel: published hostnames live in the Cloudflare dashboard.
      systemd.services.cloudflared = {
        description = "Cloudflare Tunnel";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        serviceConfig = {
          ExecStart = "${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run --token-file %d/token";
          LoadCredential = "token:${config.age.secrets.cloudflared-token.path}";
          DynamicUser = true;
          Restart = "always";
        };
      };
    };
}
