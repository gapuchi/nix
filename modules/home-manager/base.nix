{ inputs, ... }:

let
  identity = inputs.nix-private.identity;
in
{
  flake.modules.homeManager.base =
    {
      lib,
      pkgs,
      config,
      ...
    }:
    let
      cfg = config.my.home;
    in
    {
      options.my.home = {
        username = lib.mkOption {
          type = lib.types.str;
          default = "gapuchi";
        };
        homeDirectory = lib.mkOption {
          type = lib.types.str;
        };
        git = {
          name = lib.mkOption {
            type = lib.types.str;
            default = identity.git.personal.name;
          };
          email = lib.mkOption {
            type = lib.types.str;
            default = identity.git.personal.email;
          };
        };
      };

      config = {
        home = {
          username = cfg.username;
          homeDirectory = cfg.homeDirectory;
          stateVersion = "25.11";
        };
        home.packages = with pkgs; [
          btop
          cowsay
          fastfetch
          fzf
          gh
          gocryptfs
          jq
          just-lsp
          ncdu
          nixd
          nixfmt
          nixfmt-tree
          rustup
          zellij
        ];
        home.sessionPath = [
          "$HOME/.cargo/bin"
          "$HOME/.local/bin"
        ];
        programs.home-manager.enable = true;
      };
    };
}
