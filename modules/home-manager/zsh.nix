{ ... }:
{
  flake.modules.homeManager.zsh =
    { pkgs, ... }:
    {
      programs.zsh = {
        enable = true;
        enableCompletion = true;
        syntaxHighlighting.enable = true;

        shellAliases = {
          vim = "nvim";
          za = "zellij attach";
          zs = "zellij -s";
        };

        oh-my-zsh = {
          enable = true;
          plugins = [
            "git"
            "fzf"
          ];
        };

        initContent = ''
          [[ ! -f ${./p10k.zsh} ]] || source ${./p10k.zsh}

          cdw() {
            local dir
            dir=$(ls -d ~/workspace/*/ | xargs -n1 basename | fzf -1 -q "''${1:-}")
            [[ -n "$dir" ]] && cd ~/workspace/"$dir"
          }

          cdf() {
            local dir
            local -a dirs
            dirs=( *(N/) )
            (( $#dirs )) || return
            dir=$(printf '%s\n' "''${(@)dirs%/}" | fzf -1 -q "''${1:-}")
            [[ -n "$dir" ]] && cd "$dir"
          }

          cdww() {
            local base=~/.cursor/worktrees repo worktree
            repo=$(ls -d "$base"/*/ 2>/dev/null | xargs -n1 basename | fzf -1 -q "''${1:-}")
            [[ -z "$repo" ]] && return
            worktree=$(ls -d "$base/$repo"/*/ 2>/dev/null | xargs -n1 basename | fzf -1 -q "''${2:-}")
            [[ -n "$worktree" ]] && cd "$base/$repo/$worktree"
          }

          gswf() {
            local branch
            branch=$(git for-each-ref --format='%(refname:short)' refs/heads/ | fzf -1 -q "''${1:-}")
            [[ -n "$branch" ]] && git switch "$branch"
          }

          nixshell() {
            nix shell "''${@/#/nixpkgs#}"
          }
        '';

        plugins = [
          {
            name = "powerlevel10k";
            src = pkgs.zsh-powerlevel10k;
            file = "share/zsh-powerlevel10k/powerlevel10k.zsh-theme";
          }
        ];
      };
    };
}
