# Desktop running Omarchy on Arch, used remotely for development. Home Manager only.
# Interactive shells here are fish; bash stays the login shell and hands over to it.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  my.files = [ "host-cachy" ];

  # Keep bun's cache and global installs on cachy's /mnt/scratch disk
  home.sessionVariables.BUN_INSTALL = "/mnt/scratch/bun";
  home.sessionPath = [ "/mnt/scratch/bun/bin" ];

  # pacman's fish. The module formats the config files it writes with fish_indent at
  # build time, where /usr/bin isn't reachable, so Nix's fish_indent stays for that;
  # pacman's fish ships its own completions, so the man-page ones aren't generated.
  programs.fish.package = import ../../modules/home/pacman-bin.nix pkgs {
    bin = "fish";
    from = pkgs.fish;
    extra = "ln -s ${pkgs.fish}/bin/fish_indent $out/bin/fish_indent";
  };
  programs.fish.generateCompletions = false;
  home.stateVersion = "26.05";

  # aria2 as a download daemon that the other machines drive over JSON-RPC (vector's
  # `cdl`), so downloads land here on the big scratch disk. Only the tailnet reaches
  # port 6800: ufw lets tailscale0 in and drops everything else. The RPC secret stays
  # out of the repo in ~/.config/aria2/rpc-secret, made on first start, and goes into a
  # private runtime copy of the config rather than onto the command line, where ps
  # would show it. The session file keeps unfinished downloads across restarts.
  systemd.user.services.aria2-rpc = {
    Unit.Description = "aria2 download daemon (JSON-RPC on port 6800)";
    Service = {
      RuntimeDirectory = "aria2";
      RuntimeDirectoryMode = "0700";
      ExecStartPre = lib.getExe (
        pkgs.writeShellApplication {
          name = "aria2-rpc-config";
          runtimeInputs = [ pkgs.coreutils ];
          text = ''
            umask 077
            secret=$HOME/.config/aria2/rpc-secret
            [[ -s $secret ]] || head -c 32 /dev/urandom | base64 | tr -d '/+=\n' >"$secret"
            mkdir -p /mnt/scratch/downloads "$HOME/.local/state/aria2"
            touch "$HOME/.local/state/aria2/session"
            {
              cat "$HOME/.config/aria2/aria2.conf"
              printf 'rpc-secret=%s\n' "$(<"$secret")"
            } >"$RUNTIME_DIRECTORY/aria2.conf"
          '';
        }
      );
      ExecStart = lib.concatStringsSep " " [
        "/usr/bin/aria2c"
        "--conf-path=%t/aria2/aria2.conf"
        "--enable-rpc"
        "--rpc-listen-all"
        "--rpc-listen-port=6800"
        "--dir=/mnt/scratch/downloads"
        "--input-file=%h/.local/state/aria2/session"
        "--save-session=%h/.local/state/aria2/session"
        "--save-session-interval=60"
      ];
      Restart = "on-failure";
    };
    Install.WantedBy = [ "default.target" ];
  };

  programs.bash.initExtra = lib.mkOrder 400 ''
    if [[ $(ps --no-header --pid=$PPID --format=comm) != fish && -z ''${BASH_EXECUTION_STRING:-} && $SHLVL == 1 ]]; then
      shopt -q login_shell && exec fish --login || exec fish
    fi
  '';

  # The DGX, the workstation's extra names and Azure DevOps, as reached from here (the
  # workstation itself: modules/home/home-lan.nix). Order matters for the DGX: the
  # direct-cable Match has to come after `dgx` names it and before the tailnet fallback
  # sets HostName.
  programs.ssh = {
    includes = [ "~/.config/NVIDIA/Sync/config/ssh_config" ];
    settings = {
      "Host Eyads-laptop" = {
        HostName = "Eyads-laptop";
        User = "eyad";
      };
      "Host dgx".HostName = "aitopatom-tnerd";
      "Match host aitopatom-tnerd exec \"ping -c1 -W1 -I enp2s0 10.42.0.2 >/dev/null 2>&1\"" =
        lib.hm.dag.entryBetween [ "Host aitopatom-tnerd" ] [ "Host dgx" ]
          {
            HostName = "10.42.0.2";
            BindInterface = "enp2s0";
            AddressFamily = "inet";
          };
      "Host aitopatom-tnerd".HostName = "aitopatom-tnerd.gate-delta.ts.net";
      "Host ssh.dev.azure.com vs-ssh.visualstudio.com" = {
        User = "git";
        IdentityFile = "~/.ssh/id_rsa_azure";
        IdentitiesOnly = "yes";
      };
      "Host workstation-ts" = {
        HostName = config.my.machines.workstation.tailnet;
        HostKeyAlias = "workstation";
      };
      # drover's own key, so unattended jobs never wait on a 1Password prompt
      "Host workstation-drover" = {
        HostName = config.my.machines.workstation.tailnet;
        HostKeyAlias = "workstation";
        User = "eyad";
        IdentityFile = "~/.ssh/drover_workstation";
        IdentitiesOnly = "yes";
        IdentityAgent = "none";
      };
    };
  };

  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      # fd for fzf's file and directory pickers, with previews
      set -gx FZF_DEFAULT_COMMAND 'fd --type f --hidden --follow --exclude .git'
      set -gx FZF_CTRL_T_COMMAND 'fd --type f --hidden --follow --exclude .git'
      set -gx FZF_ALT_C_COMMAND 'fd --type d --hidden --follow --exclude .git'
      set -gx FZF_CTRL_T_OPTS '--preview "bat --style=numbers --color=always --line-range=:300 {}"'
      set -gx FZF_ALT_C_OPTS '--preview "eza --tree --level=1 --icons --color=always {}"'

      test -r ~/.config/secrets/env; and source ~/.config/secrets/env
    '';
  };
}
