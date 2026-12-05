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

  home.stateVersion = "26.05";
}
