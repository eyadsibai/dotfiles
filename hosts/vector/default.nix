# Dell XPS 14 (2026), Omarchy on Arch: the laptop I carry. Home Manager only.
{ config, repoDir, ... }:
{
  my.files = [ "host-vector" ];

  # Keep LG Developer Mode's 1000-hour timer reset so sideloaded moonlight-tv never
  # expires. Quiet no-op until a token is saved (`media devmode fetch` or `set`).
  systemd.user.services.lgtv-devmode-renew = {
    Unit.Description = "Renew the LG TV's Developer Mode session (for Moonlight)";
    Service = {
      Type = "oneshot";
      Environment = "PATH=${config.home.profileDirectory}/bin:/usr/local/bin:/usr/bin";
      ExecStart = "%h/.local/bin/lgtv devmode renew --quiet";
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
