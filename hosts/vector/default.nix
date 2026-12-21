# Dell XPS 14 (2026), Omarchy on Arch: the laptop I carry. Home Manager only.
{
  config,
  pkgs,
  repoDir,
  ...
}:
{
  my.files = [ "host-vector" ];

  # cdl: downloads on cachy's aria2 daemon (hosts/cachy) from here, over the tailnet.
  # `cdl <url|magnet|file.torrent>...` adds them, bare `cdl` opens the live view, and
  # anything else is an aria2p command (`cdl show`, `cdl pause -a`). The secret is a
  # copy of cachy's ~/.config/aria2/rpc-secret, kept out of the repo.
  home.packages = [
    (pkgs.writeShellApplication {
      name = "cdl";
      runtimeInputs = [ pkgs.python3Packages.aria2p ];
      text = ''
        secret_file=$HOME/.config/aria2/rpc-secret
        [[ -r $secret_file ]] || {
          echo "cdl: no $secret_file; copy it from cachy: scp cachy:.config/aria2/rpc-secret $secret_file" >&2
          exit 2
        }
        rpc=(--host http://${config.my.machines.cachy.tailnet} --port 6800 --secret "$(<"$secret_file")")
        case ''${1:-} in
          "") exec aria2p "''${rpc[@]}" top ;;
          *://* | magnet:* | *.torrent | *.metalink | *.meta4) exec aria2p "''${rpc[@]}" add "$@" ;;
          *) exec aria2p "''${rpc[@]}" "$@" ;;
        esac
      '';
    })
  ];

  # Keep LG Developer Mode's 1000-hour timer reset so sideloaded moonlight-tv never
  # expires. Quiet no-op until a token is saved (`beam devmode fetch` or `set`).
  systemd.user.services.lgtv-devmode-renew = {
    Unit.Description = "Renew the LG TV's Developer Mode session (for Moonlight)";
    Service = {
      Type = "oneshot";
      Environment = "PATH=${config.home.profileDirectory}/bin:/usr/local/bin:/usr/bin";
      ExecStart = "/usr/bin/beam devmode renew --quiet";
    };
  };
  systemd.user.timers.lgtv-devmode-renew = {
    Unit.Description = "Weekly LG TV Developer Mode session renewal";
    Timer = {
      OnCalendar = "weekly";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # Sanabil's light/dark pairs (~/dev/omarchy-sanabil-theme): sanabil-mode on
  # PATH, Super+Alt+T to toggle (files/host-vector bindings-local.lua), and light
  # from 07:00, dark from 19:00. sanabil-mode only acts while a Sanabil theme is
  # current, so the timer leaves any other theme alone. It reads Wayland and
  # Omarchy's PATH from the session environment uwsm gives the user manager.
  home.file.".local/bin/sanabil-mode".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dev/omarchy-sanabil-theme/extras/sanabil-mode";
  systemd.user.services.sanabil-mode = {
    Unit = {
      Description = "Switch the Sanabil theme to light or dark for the time of day";
      After = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      Environment = [
        "SANABIL_LIGHT_AT=07:00"
        "SANABIL_DARK_AT=19:00"
      ];
      ExecStart = "%h/.local/bin/sanabil-mode auto";
    };
  };
  systemd.user.timers.sanabil-mode = {
    Unit = {
      Description = "Switch the Sanabil theme at 07:00 and 19:00";
      PartOf = [ "graphical-session.target" ];
    };
    Timer = {
      OnCalendar = [
        "*-*-* 07:00:00"
        "*-*-* 19:00:00"
      ];
      OnStartupSec = "30";
      Persistent = true;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  home.stateVersion = "26.05";
}
