# 1Password as the SSH agent: private keys live in the vault and SSH asks the app
# to sign. Turn it on once in the app: Settings → Developer → "Use the SSH agent".
#
# Logged in over SSH, the local app's approval prompt would appear on a screen nobody
# is looking at, so a forwarded agent (`ssh -A`, i.e. your own 1Password) wins when
# there is one; without one, SSH falls back to this machine's app.
#
# A pane in hc or herdr outlives the login that opened it, so it has no (or a dead)
# $SSH_AUTH_SOCK even while the laptop is connected and forwarding its agent. On Linux,
# SSH from a pane looks for a forwarded agent that answers before trying the local app.
{
  config,
  lib,
  pkgs,
  useremail,
  isArch,
  hostname ? "",
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  signingKey = import ../common/signing-key.nix;
  home = config.home.homeDirectory;
  agentSocket =
    if isDarwin then
      "${home}/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
    else
      "${home}/.1password/agent.sock";

  # Kept at a fixed path: an option name (the Match line) can't refer to the store
  useLocalAgent = ".ssh/use-local-1password-agent";
  useForwardedAgent = ".ssh/use-forwarded-agent";
  # A link the script points at whichever forwarded agent is alive
  forwardedSocket = "${home}/.ssh/forwarded-agent.sock";

  # Own machines that receive a forwarded 1Password agent (spark has no key of its own;
  # workstation, cachy and desktop use it for git/SSH). Unattended aliases like
  # workstation-drover stay out so they never wait on a prompt.
  forwardedHosts = lib.filter (h: h != hostname) [
    "workstation"
    "workstation-ts"
    "cachy"
    "spark"
    "desktop"
  ];

  # These work around the clock, with the laptop asleep and nobody to approve a prompt,
  # so each has a GitHub key of its own on disk (~/.ssh/<hostname>_github, made by hand
  # with ssh-keygen and added to the GitHub account; revoke it there)
  unattendedGitHub = lib.elem hostname [
    "cachy"
    "workstation"
  ];
  forwardedSpace = lib.concatStringsSep " " forwardedHosts;
  forwardedComma = lib.concatStringsSep "," forwardedHosts;
in
{
  programs.ssh = {
    settings."Match host * exec ~/${useLocalAgent}".IdentityAgent = ''"${agentSocket}"'';
    # `ssh -A` forwards $SSH_AUTH_SOCK, which is launchd's empty agent on a Mac and
    # gnome-keyring's on Omarchy, never 1Password's; name the socket when using the
    # local desktop app, and fall back to forwarding the incoming agent on headless
    # hops (e.g. laptop -> spark -> workstation).
    # Match `originalhost`, not `host`: home-lan.nix rewrites HostName to an IP first.
    settings."Match originalhost ${forwardedComma} exec ~/${useLocalAgent}" =
      lib.hm.dag.entryBefore (map (h: "Host ${h}") forwardedHosts ++ [ "Host ${forwardedSpace}" ])
        {
          ForwardAgent = ''"${agentSocket}"'';
        };
    settings."Host ${forwardedSpace}" = {
      ForwardAgent = "yes";
    };
    # SSH keeps the first value it finds, so these two come before the local app's
    settings."Match host * exec ~/${useForwardedAgent}" = lib.mkIf isLinux (
      lib.hm.dag.entryBefore [ "Match host * exec ~/${useLocalAgent}" ] {
        IdentityAgent = ''"${forwardedSocket}"'';
      }
    );
    # No agent at all, so a push never waits for an approval
    settings."Host github.com gist.github.com" = lib.mkIf unattendedGitHub (
      lib.hm.dag.entryBefore
        [
          "Match host * exec ~/${useForwardedAgent}"
          "Match host * exec ~/${useLocalAgent}"
        ]
        {
          IdentityFile = "~/.ssh/${hostname}_github";
          IdentitiesOnly = "yes";
          IdentityAgent = "none";
        }
    );
    settings."Match originalhost ${forwardedComma} exec ~/${useForwardedAgent}" = lib.mkIf isLinux (
      lib.hm.dag.entryBefore [ "Match originalhost ${forwardedComma} exec ~/${useLocalAgent}" ] {
        ForwardAgent = ''"${forwardedSocket}"'';
      }
    );
  };
  home.file.${useLocalAgent} = {
    executable = true;
    text = ''
      #!/bin/sh
      [ -S "${agentSocket}" ] && { [ -z "$SSH_CONNECTION" ] || [ -z "$SSH_AUTH_SOCK" ]; }
    '';
  };

  # Only in a pane: a plain terminal at the desk keeps using the app on its own screen.
  # sshd puts the sockets in ~/.ssh/agent since OpenSSH 10.1, in /tmp before that, and
  # leaves dead ones behind, so each has to answer with keys. The timeout is for a laptop
  # that went to sleep and whose connection hasn't been dropped yet.
  home.file.${useForwardedAgent} = lib.mkIf isLinux {
    executable = true;
    text = ''
      #!/bin/sh
      [ -n "$HC_TERMINAL_ID$HERDR_PANE_ID" ] || exit 1
      for sock in $(ls -t "$HOME"/.ssh/agent/s.*.sshd.* /tmp/ssh-*/agent.* 2>/dev/null); do
        [ -S "$sock" ] && [ -O "$sock" ] || continue
        if SSH_AUTH_SOCK=$sock timeout 2 ssh-add -l >/dev/null 2>&1; then
          ln -sfn "$sock" "${forwardedSocket}"
          exit 0
        fi
      done
      exit 1
    '';
  };

  # API keys as 1Password references rather than values: the variable holds the
  # op:// path, and only a command run as `op run -- <command>` (or `opr <command>`)
  # sees the secret itself, so it never sits in a file or in every shell's env.
  # Add one per key: "op://<vault>/<item>/<field>", as 1Password's "Copy Secret
  # Reference" gives it.
  home.sessionVariables = {
    # OPENAI_API_KEY = "op://Private/OpenAI/credential";
  };
  home.shellAliases.opr = "op run --";

  # Commits aren't signed: signing through 1Password kept failing when its approval
  # prompt couldn't reach the app. Older commits were signed with this key (the "id_rsa"
  # item, an ed25519 key), and this lets `git log --show-signature` still verify them.
  programs.git.settings.gpg.ssh.allowedSignersFile = "${config.xdg.configHome}/git/allowed_signers";
  xdg.configFile."git/allowed_signers".text = "${useremail} ${signingKey}\n";

  # Start the app hidden at login so the agent is always there (a login item on macOS).
  # Not on Arch: pacman's 1Password adds its own entry when Settings → General →
  # "Start at login" is on (autostart/com.onepassword.OnePassword.desktop), and with
  # both, two copies ran.
  xdg.configFile."autostart/1password.desktop" = lib.mkIf (isLinux && !isArch) {
    text = ''
      [Desktop Entry]
      Type=Application
      Name=1Password
      Exec=1password --silent
    '';
  };
}
