{
  lib,
  pkgs,
  isArch,
  ...
}:
let
  pacmanBin = import ./pacman-bin.nix pkgs;
in
{
  # Helpers carried over from the old fish setup, as scripts so every shell has them
  home.packages = [
    (pkgs.writeShellApplication {
      name = "x"; # extract any archive
      runtimeInputs = with pkgs; [
        gnutar
        bzip2
        gzip
        xz
        zstd
        unzip
        p7zip
        unrar
      ];
      text = ''
        [ -f "$1" ] || { echo "'$1' is not a valid file" >&2; exit 1; }
        case "$1" in
          *.tar.bz2|*.tbz2) tar xjf "$1" ;;
          *.tar.gz|*.tgz) tar xzf "$1" ;;
          *.tar.xz|*.tar.zst|*.tar) tar xf "$1" ;;
          *.bz2) bunzip2 "$1" ;;
          *.gz) gunzip "$1" ;;
          *.rar) unrar x "$1" ;;
          *.zip) unzip "$1" ;;
          *.7z) 7z x "$1" ;;
          *) echo "'$1' cannot be extracted via x" >&2; exit 1 ;;
        esac
      '';
    })
    (pkgs.writeShellApplication {
      name = "wh"; # where a command really lives
      runtimeInputs = [ pkgs.coreutils ];
      text = ''
        (($# >= 1)) || { echo "usage: wh <command>" >&2; exit 2; }
        target=$(command -v -- "$1") || { echo "wh: $1: not found" >&2; exit 1; }
        if [[ $target == /* ]]; then
          readlink -f -- "$target"
        else
          printf '%s\n' "$target"
        fi
      '';
    })
    (pkgs.writeShellScriptBin "gitignore" ''
      set -euo pipefail
      (($# >= 1)) || { echo "usage: gitignore <lang>" >&2; exit 2; }
      ${pkgs.curl}/bin/curl -fsSL "https://www.toptal.com/developers/gitignore/api/$1"
    '')
    (pkgs.writeShellScriptBin "getip" "${pkgs.curl}/bin/curl -fsS https://ifconfig.me; echo")
    # Block global pip/pip3 across every shell (bash, zsh, fish, nushell, scripts) from one
    # place; inside an activated venv/conda env, delegate to that environment's own pip.
    (pkgs.runCommandLocal "pip-guard" { } ''
      mkdir -p $out/bin
      cat > $out/bin/pip <<'EOF'
      #!/usr/bin/env bash
      set -euo pipefail
      cmd=''${0##*/}
      for env_dir in "''${VIRTUAL_ENV:-}" "''${CONDA_PREFIX:-}"; do
        [[ -n $env_dir ]] || continue
        if [[ -x $env_dir/bin/$cmd ]]; then
          exec "$env_dir/bin/$cmd" "$@"
        fi
        echo "$cmd is not installed in $env_dir. Use: uv pip $*" >&2
        exit 1
      done
      echo 'pip is blocked outside a virtualenv. Use: uv venv .venv && source .venv/bin/activate && uv sync' >&2
      exit 1
      EOF
      chmod +x $out/bin/pip
      ln -s pip $out/bin/pip3
    '')
  ];

  home.shellAliases = {
    df = "df -h";
    free = "free -m";
    cp = "cp -i";
  };

  # pip only inside a virtualenv (the guard above says what to run instead), and
  # bytecode in one cache folder rather than __pycache__ beside the code
  home.sessionVariables = {
    PIP_REQUIRE_VIRTUALENV = "true";
    PYTHONPYCACHEPREFIX = "$HOME/.cache/pycache";
  };

  # On Arch the shells and tools come from pacman; Home Manager writes their config
  programs.bash = {
    enable = true;
    package = lib.mkIf isArch null;
    # On Arch, ~/.bashrc is this file, so it has to load Omarchy itself (on NixOS,
    # nixarchy does it from /etc); the environment part runs for scripts as well
    bashrcExtra =
      lib.optionalString isArch ''
        [[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap
      ''
      + ''
        # Home Manager's own guard below is `[[ $- == *i* ]] || return`, which returns 1,
        # so `ssh host exit` fails and hc's `machine login` (it runs `ssh host exit`) breaks
        [[ $- == *i* ]] || return 0
      '';
    initExtra = lib.mkMerge [
      (lib.mkBefore (lib.optionalString isArch ''source "$OMARCHY_PATH/default/bash/rc"''))
      ''
        # Tokens and keys stay out of the repo (mode 600, untracked)
        [[ -r ~/.config/secrets/env ]] && source ~/.config/secrets/env
      ''
    ];
  };

  programs.zsh = {
    enable = true;
    package = lib.mkIf isArch null;
    enableCompletion = true;
    initContent = ''
      # Tokens and keys stay out of the repo (mode 600, untracked)
      [[ -r ~/.config/secrets/env ]] && source ~/.config/secrets/env
    '';
  };

  programs.nushell = {
    enable = true;
    package = lib.mkIf isArch null;
    loadSessionVariables = false; # keep pre-26.11 behaviour
  };

  # The nushell hooks for carapace and starship are made by running the program at
  # build time, which pacman's copy can't do from inside the build; on Arch, nushell
  # goes without them
  programs.carapace = {
    enable = true;
    package = lib.mkIf isArch (pacmanBin {
      bin = "carapace";
      from = pkgs.carapace;
    });
    enableBashIntegration = true;
    enableZshIntegration = true;
    enableNushellIntegration = !isArch;
  };

  # Omarchy's prompt plus context that shows only when it applies (see starship.toml),
  # the same on every host; nushell is the only shell Omarchy's own init doesn't cover
  programs.starship = {
    enable = true;
    package = lib.mkIf isArch (pacmanBin {
      bin = "starship";
      from = pkgs.starship;
    });
    enableBashIntegration = true;
    enableZshIntegration = true;
    enableNushellIntegration = !isArch;
    settings = lib.importTOML ./starship.toml;
  };
}
