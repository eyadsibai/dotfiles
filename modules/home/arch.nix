# Home Manager on its own, on the machines that run Omarchy on Arch. Omarchy and
# pacman own the system and every program, CLI tools included (arch/<host>.packages);
# this adds only the config every machine shares: shells, CLI tools, git, ssh, and the
# files/ packages. The shared modules check `isArch` to leave the programs out (or
# point Home Manager at pacman's copy, see pacman-bin.nix). Nix still installs its own
# tooling (nh, nil, nixd, devenv), and cava below.
{
  config,
  inputs,
  lib,
  pkgs,
  repoDir,
  ...
}:
let
  themedStarship = "${config.xdg.stateHome}/omarchy-theme-apps/starship.toml";

  # Everything the spotify-theme service applies besides the colours: the hook with its
  # lists of extensions and apps, and files/spotify. The service notes this hash when it
  # has run, so a switch can tell that any of it changed since.
  spotifyInputs = builtins.hashString "sha256" (
    lib.concatMapStrings (f: builtins.hashFile "sha256" f) (
      [ ../../files/omarchy/.config/omarchy/hooks/theme-set.d/10-spotify.sh ]
      ++ lib.filesystem.listFilesRecursive ../../files/spotify
    )
  );
  spotifyApplied = "${config.xdg.stateHome}/spotify-theme/applied";

  # Every Omarchy bar plugin linked by this host (local `files/<pkg>/.config/omarchy/plugins`
  # plus standalone plugin repos). Quickshell loads plugins once at startup, so when any
  # plugin file changes a switch triggers `omarchy-restart-shell` in the background;
  # untouched switches don't blink the bar.
  shellPluginDirs = lib.filter builtins.pathExists (
    map (pkg: ../../files + "/${pkg}/.config/omarchy/plugins") config.my.files
    ++ [
      inputs.omarchy-meetplanner
      inputs.omarchy-cava-bar
      "${inputs.omarchy-tv}/.config/omarchy/plugins"
      "${inputs.omarchy-tv-remote}/.config/omarchy/plugins"
    ]
  );
  shellPluginInputs = builtins.hashString "sha256" (
    lib.concatMapStrings (f: "${toString f}:${builtins.hashFile "sha256" f}\n") (
      lib.concatMap lib.filesystem.listFilesRecursive shellPluginDirs
    )
  );
  shellPluginsApplied = "${config.xdg.stateHome}/omarchy-shell/plugins-applied";
in
{
  imports = [
    ./standalone.nix
    ./default.nix
    ./files.nix
  ];

  # genericLinux (standalone.nix) would also link Nix's GPU drivers into /run, and
  # until that's done with sudo every switch warns that the GPU isn't set up. Nothing
  # Nix installs here draws with the GPU; pacman owns the programs that do.
  targets.genericLinux.gpu.enable = false;
  # pacman owns the MIME database. Nix's copy sits ahead of it on XDG_DATA_DIRS and
  # keeps *.png claimed by image/apng, so gvfs sftp drops content-type and the file
  # manager cannot open PNGs.
  xdg.mime.enable = false;

  # Standalone tools and plugins split into their own repos (live-linked from ~/dev/<name>
  # when cloned locally, otherwise from flake.lock); personal overrides in my.files win.
  my.repoFiles = [
    {
      name = "claude-config-backup";
      src = inputs.claude-config-backup;
    }
    {
      name = "omarchy-tv-remote";
      src = inputs.omarchy-tv-remote;
    }
    {
      name = "omarchy-tv";
      src = inputs.omarchy-tv;
    }
    {
      name = "omarchy-meetplanner";
      src = inputs.omarchy-meetplanner;
      targetPrefix = ".config/omarchy/plugins/eyad.meetplanner";
    }
    {
      name = "omarchy-cava-bar";
      src = inputs.omarchy-cava-bar;
      targetPrefix = ".config/omarchy/plugins/eyad.cava";
    }
  ];

  # Shared Omarchy tweaks and personal data (`tv.m3u`, `media/config` + `scenes/`);
  # each host adds its own host-<name> package last.
  my.files = [
    "alacritty"
    "foot"
    "ghostty"
    "herdr"
    "kitty"
    "hypr"
    "lazygit"
    "media"
    "meetings"
    "nvim"
    "omarchy"
    "scripts"
    "spotify"
    "systemd"
    "tv"
  ];

  home.packages = [
    # Easier from Nix than from Arch's repos. Its colours come from the theme-set
    # hook 40-cava.sh.
    pkgs.cava # audio visualizer; also drives the bar's (eyad.cava)
  ];
  programs.man.package = null; # pacman's man-db

  # Omarchy's theme-set links the current theme to ~/.config/btop/themes/current.theme
  programs.btop.settings.color_theme = "current";

  home.shellAliases = {
    hx = "helix"; # Arch names the binary helix
  };

  home.sessionVariables = {
    LC_ALL = "en_US.UTF-8";
    # The prompt in the current theme's colours: the theme-set hook
    # 60-omarchy-theme-apps.sh (from omarchy-eyad-theme) writes this copy of
    # ~/.config/starship.toml with the theme's palette added. Home Manager's own
    # value would otherwise win in every shell, SSH sessions included.
    STARSHIP_CONFIG = lib.mkForce "${themedStarship}";
  };

  # That copy is made at theme changes, so rebuild it whenever starship.toml may have
  # changed. Without the hook, link the plain config so STARSHIP_CONFIG never dangles.
  # The hook is written for a login shell's PATH (its Zen step needs awk), and
  # activation has only Nix's own tools there, so /usr/bin goes first.
  # Two apps under one name in the launcher: Omarchy's terminal launcher for a coding
  # agent, and the desktop app of the same name (the editor formerly called Cursor
  # ships as "Grok Build"). Each gets a copy in ~/.local/share/applications, which
  # wins over the shipped one, rebuilt from it on every switch so the package's own
  # command and icon stay current and only the name differs. An agent launcher is
  # renamed only where Omarchy installed one; it leaves an agent launcher alone once
  # it isn't its own copy word for word. A copy whose app is gone is removed again;
  # X-Dotfiles-Renamed marks the copies that are this step's. Activation runs with
  # Nix's tools only, nothing from /usr/bin, so awk and grep come from the store.
  #
  # cursor-bin 3.33 points its launcher (and /usr/bin/grok-build) at a grokbuild
  # binary it doesn't ship, so while that path is missing the copy runs the editor
  # from the one it does: /usr/share/cursor/cursor. A fixed package takes over again
  # by itself, since the substitution only happens while the shipped path is missing.
  home.activation.launcherNames = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    apps=$HOME/.local/share/applications
    omarchy=''${OMARCHY_PATH:-/usr/share/omarchy}
    # rename_launcher SOURCE NAME APP [installed-only] [MISSING-PATH WORKING-PATH]
    rename_launcher() {
      local src=$1 name=$2 app=$3 only_installed=''${4:-} missing=''${5:-} working=''${6:-}
      local dest=$apps/''${src##*/}
      if [[ ! -f $src || ! -x $app ]] ||
        { [[ $only_installed == installed-only ]] && [[ ! -f $dest ]]; }; then
        if [[ -f $dest ]] && ${pkgs.gnugrep}/bin/grep -q '^X-Dotfiles-Renamed=true$' "$dest"; then
          run rm -f "$dest"
        fi
        return 0
      fi
      if [[ -n $missing && ( -e $missing || ! -x $working ) ]]; then
        missing="" working=""
      fi
      local renamed
      renamed=$(${pkgs.gawk}/bin/awk -v name="$name" -v missing="$missing" -v working="$working" '
        /^\[/ { main = ($0 == "[Desktop Entry]"); print; if (main) print "X-Dotfiles-Renamed=true"; next }
        main && /^Name\[/ { next }
        main && /^Name=/ && !done { print "Name=" name; done = 1; next }
        missing != "" && /^Exec=/ { sub("^Exec=" missing, "Exec=" working) }
        { print }
      ' "$src")
      if [[ ! -f $dest ]] || [[ $(cat "$dest") != "$renamed" ]]; then
        run mkdir -p "$apps"
        if [[ -z ''${DRY_RUN:-} ]]; then printf '%s\n' "$renamed" >"$dest"; fi
      fi
    }
    rename_launcher /usr/share/applications/cursor.desktop "Grok Build Editor" /usr/share/cursor/cursor \
      "" /usr/share/cursor/grokbuild /usr/share/cursor/cursor
    rename_launcher "$omarchy/default/applications/omarchy-agent-grok.desktop" "Grok Build CLI" /usr/bin/grok installed-only
    rename_launcher /usr/share/applications/amp-desktop.desktop "Amp Desktop" /opt/amp/amp-desktop
    rename_launcher "$omarchy/default/applications/omarchy-agent-amp.desktop" "Amp CLI" /usr/bin/amp installed-only
  '';

  home.activation.themedStarship = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    hook="$HOME/.config/omarchy/hooks/theme-set.d/60-omarchy-theme-apps.sh"
    if [ -x "$hook" ]; then
      run env PATH="/usr/bin:$PATH" "$hook"
    else
      run mkdir -p "$(dirname "${themedStarship}")"
      run ln -sfn "$HOME/.config/starship.toml" "${themedStarship}"
    fi
  '';

  # Tools installed by their own installers, outside pacman and Nix
  home.sessionPath = [
    "$HOME/.local/share/supabase" # update-supabase
    "$HOME/.lmstudio/bin"
    "$HOME/.local/share/JetBrains/Toolbox/scripts"
    "$HOME/.kimi-code/bin"
    "$HOME/.maestro/bin"
    "$HOME/.grok/bin"
  ];

  # The Omarchy shell saves shell.json by writing a new file and moving it over the
  # old one, which turns the link into a plain file every time the bar is changed in
  # Settings. This puts the file back in the repo and relinks it each time, so the
  # change lands in git diff instead of waiting for `just omarchy-adopt`. It watches
  # the directory: a watch on the file itself dies with the first file replaced.
  # Other writes there trigger it too, and relink does nothing when all is linked.
  systemd.user.paths.omarchy-shell-json-sync = {
    Unit.Description = "Keep ~/.config/omarchy/shell.json linked to the dotfiles repo";
    Path.PathChanged = "%h/.config/omarchy";
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.omarchy-shell-json-sync = {
    Unit.Description = "Copy a detached shell.json into the dotfiles repo and relink it";
    Service = {
      Type = "oneshot";
      ExecStart = "${repoDir}/scripts/omarchy-links relink";
    };
  };

  # Spotify in the Omarchy theme, kept that way. The theme-set hook 10-spotify.sh does
  # the theming and turns on the extensions and apps it lists; this re-runs it (alone,
  # with the current theme) when pacman installs or upgrades Spotify or spicetify,
  # whose hook writes /run/spotify-updated (arch/spicetify.hook), and when a switch
  # finds Spotify unthemed or the hook or files/spotify changed. spicetify itself
  # comes from the AUR (arch/<host>.packages), like Spotify from pacman: it has to
  # know each new Spotify, and the AUR has its releases the day they're made, while
  # nixpkgs gets them later and only with a nixpkgs update.
  systemd.user.paths.spotify-theme = {
    Unit.Description = "Re-theme Spotify after pacman installs or upgrades it";
    Path.PathChanged = "/run/spotify-updated";
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.spotify-theme = {
    Unit.Description = "Theme Spotify from the current Omarchy theme (spicetify)";
    Service = {
      Type = "oneshot";
      Environment = [
        "PATH=${config.home.profileDirectory}/bin:/usr/share/omarchy/bin:/usr/local/bin:/usr/bin"
        "THEME_SET_ONLY=10-spotify.sh"
        "SPOTIFY_THEME_WAIT=1"
      ];
      ExecStart = "/usr/bin/bash %h/.config/omarchy/hooks/theme-set";
      # Only after the hook succeeded, so a failed apply is tried again at the next switch
      ExecStartPost = "/usr/bin/sh -c 'mkdir -p ${dirOf spotifyApplied} && echo ${spotifyInputs} > ${spotifyApplied}'";
    };
  };
  # By its full path: activation runs with Nix's own tools on PATH and nothing from
  # /usr/bin, so a bare `systemctl` isn't found and the service never starts.
  home.activation.spotifyTheme = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
    if [ -d /opt/spotify/Apps ] && {
      ! grep -qE '^current_theme *= *omarchy' "$HOME/.config/spicetify/config-xpui.ini" 2>/dev/null ||
        [ "$(cat ${spotifyApplied} 2>/dev/null)" != ${spotifyInputs} ]
    }; then
      run /usr/bin/systemctl --user start --no-block spotify-theme.service || true
    fi
  '';

  systemd.user.services.omarchy-shell-reload = {
    Unit.Description = "Restart the Omarchy shell after bar plugin changes";
    Service = {
      Type = "oneshot";
      Environment = [
        "PATH=${config.home.profileDirectory}/bin:/usr/share/omarchy/bin:/usr/local/bin:/usr/bin"
      ];
      ExecStart = "/usr/share/omarchy/bin/omarchy-restart-shell";
      ExecStartPost = "/usr/bin/sh -c 'mkdir -p ${dirOf shellPluginsApplied} && echo ${shellPluginInputs} > ${shellPluginsApplied}'";
    };
  };
  home.activation.omarchyShellReload = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
    if [ "$(cat ${shellPluginsApplied} 2>/dev/null)" != ${shellPluginInputs} ]; then
      if [ -d "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr" ] && [ -x /usr/share/omarchy/bin/omarchy-restart-shell ]; then
        run /usr/bin/systemctl --user start --no-block omarchy-shell-reload.service || true
      else
        run mkdir -p "${dirOf shellPluginsApplied}"
        echo ${shellPluginInputs} > "${shellPluginsApplied}"
      fi
    fi
  '';
}
