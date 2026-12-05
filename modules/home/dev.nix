# On Arch, pacman owns the programs (arch/<host>.packages) and this sets only their
# config; Nix still installs its own tooling there (nil, nixd, devenv). Claude Code
# comes from pacman there (Omarchy moved the coding agents from mise to packages) and
# from its own installer everywhere else (programs.claude-code below).
{
  config,
  inputs,
  lib,
  pkgs,
  useremail,
  isArch,
  ...
}:
let
  pacmanBin = import ./pacman-bin.nix pkgs;
  prettyLog = "log --pretty=format:\"%C(yellow)%h%Cred%d\\\\ %Creset%s%Cblue\\\\ [%cn]\" --decorate";
in
{
  imports = [ inputs.direnv-instant.homeModules.direnv-instant ];

  home.packages =
    with pkgs;
    [
      nil
      nixd
      devenv # per-project environments: devenv.nix + `use devenv` in .envrc
    ]
    # Universal runtimes and standalone dev tooling across non-Arch hosts (Arch gets
    # make, uv and node from pacman, coderabbit from ~/.local/bin or mise). Project
    # language SDKs (Go, Rust, JDK, Ruby, PHP, R, TeX, etc.) live in each repo's devenv.nix.
    ++ lib.optionals (!isArch) [
      gnumake
      uv
      nodejs
      pkgs.coderabbit # `coderabbit`/`cr`: AI review of local changes
    ]
    # On NixOS codex comes from its own installer (~/.local/bin/codex), like Claude Code,
    # so it updates itself the day a release is out instead of compiling here on every bump;
    # the Macs get codex from Homebrew.
    ++ lib.optionals (stdenv.hostPlatform.isLinux && !isArch) [
      beads # `bd`: git-backed issue tracker for agents
      dolt # the database beads stores issues in
      trash-cli # `trash`: delete to the freedesktop trash instead of rm
    ];

  # The module wraps its own Neovim; on Arch, Omarchy's LazyVim runs pacman's nvim,
  # and the editor variable and alias are set by hand below
  home.sessionVariables.EDITOR = lib.mkIf isArch "nvim";
  home.shellAliases.vim = lib.mkIf isArch "nvim";
  programs.neovim = {
    enable = lib.mkDefault (!isArch); # omarchy.nix turns it off for Omarchy on NixOS
    defaultEditor = true;
    vimAlias = true;
    # keep pre-26.05 behaviour
    withRuby = true;
    withPython3 = true;
  };

  programs.direnv = {
    enable = true;
    package = lib.mkIf isArch (pacmanBin {
      bin = "direnv";
      from = pkgs.direnv;
    });
    nix-direnv.enable = true;
  };
  # Takes over direnv's shell hooks: the .envrc loads in the background and the
  # prompt comes back at once (inside tmux, a pane shows a slow load's progress)
  programs.direnv-instant.enable = true;

  # Pager for diff, log, show and `git add -p`
  programs.delta = {
    enable = true;
    package = lib.mkIf isArch (pacmanBin {
      bin = "delta";
      from = pkgs.delta;
    });
    enableGitIntegration = true;
    options = {
      navigate = true;
      side-by-side = true;
      line-numbers = true;
      syntax-theme = "ansi"; # follows the terminal's Omarchy theme colours
    };
  };

  programs.git = {
    enable = true;
    package = lib.mkIf isArch null;
    lfs = {
      enable = true;
      package = lib.mkIf isArch null;
    };
    settings = {
      user.name = "eyadsibai";
      user.email = useremail;
      github.user = "eyadsibai";
      init.defaultBranch = "master";
      push = {
        default = "current";
        autoSetupRemote = true;
      };
      pull.rebase = true;
      rebase.autoStash = true;
      merge.conflictStyle = "zdiff3"; # conflicts show the common ancestor too
      # The dotfiles' .gitattributes sends flake.lock here. Every machine moves the
      # shared lock, so a plain `git pull` (and its autostash) would otherwise leave
      # conflict markers in it; this keeps whichever lock is newer, and Nix re-locks
      # any input flake.nix changed on the next build. Git runs drivers from the top
      # of the worktree, so the path is the dotfiles checkout's own script.
      merge.flake-lock = {
        name = "keep the newer flake.lock";
        driver = "scripts/upgrade --merge-lock %A %B";
      };
      diff.colorMoved = "default";
      apply.whitespace = "fix";
      help.autocorrect = "prompt";
      feature.manyFiles = true;
      # `git clone gh:owner/repo`, `gst:<id>`
      url."git@github.com:".insteadOf = "gh:";
      url."git@gist.github.com:".insteadOf = "gst:";
      alias = {
        br = "branch";
        co = "checkout";
        ci = "commit";
        st = "status";
        df = "diff";
        ls = prettyLog;
        ll = "${prettyLog} --numstat";
        cm = "commit -m";
        ca = "commit -am";
        dc = "diff --cached";
        amend = "commit --amend -m";
        update = "submodule update --init --recursive";
        foreach = "submodule foreach";

        # history
        l1 = "log --graph";
        l2 = "log --stat --no-merges";
        l3 = "log --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit --date=relative";
        all = "log --pretty=oneline --abbrev-commit --all --no-merges";
        me = "config user.email";
        today = "!git all --since='12am' --committer=\"$(git me)\"";
        last = "show --name-status";
        changes = "diff --name-status -r";
        diffstat = "diff --stat -r";
        lasttag = "describe --tags --abbrev=0";
        peeps = "!git log --pretty=format:'%Cblue%aN%Creset' --no-merges | sort | uniq -c | sort -rn";

        # undo and reset
        undo = "reset --soft HEAD^";
        r = "reset";
        r1 = "reset HEAD^";
        rh = "reset --hard";
        rh1 = "reset HEAD^ --hard";
        save = "!git commit -am 'save game'";
        credit = "!f() { git commit --amend --author \"$1 <$2>\" -C HEAD; }; f";

        # conflicts
        ours = "!f() { git checkout --ours \"$@\" && git add \"$@\"; }; f";
        theirs = "!f() { git checkout --theirs \"$@\" && git add \"$@\"; }; f";

        # stash
        sl = "stash list";
        sa = "stash apply";
        ss = "stash push";

        # files and repo
        top = "rev-parse --show-toplevel";
        f = "!git ls-files | grep -i";
        dirty = "!git status --porcelain -uno | wc -l";
        assume = "update-index --assume-unchanged";
        unassume = "update-index --no-assume-unchanged";
        assumed = "!git ls-files -v | grep ^h | cut -c 3-";
        la = "!git config --get-regexp '^alias\\.' | cut -c 7-";

        # remotes and branches
        fp = "fetch --prune";
        up = "pull --ff-only --all -p";
        rso = "remote show origin";
        prune-all = "!git remote | xargs -n 1 git remote prune";
        cleanup-local = "!git branch --merged | grep -vE '^\\*|^\\s*(master|main|develop)$' | xargs -rn 1 git branch -d";
        unfuck = "!git fsck && git remote prune origin && git gc";
      };
    };
    ignores = [
      ".direnv"
      ".vscode"
      ".DS_Store"
      "Thumbs.db"
      "ehthumbs.db"
      "Icon?"
      "*.swp"
      "*.swo"
      "**/.claude/.cc-writes/"
      "**/.claude/settings.local.json"
    ];
  };

  # The module without its package: Claude Code itself comes from pacman on Arch
  # (arch/common.packages) and elsewhere from its own installer (~/.local/bin/claude),
  # so new versions arrive the day they're released through its auto-updater; on NixOS
  # it runs through nix-ld. Settings stay in ~/.claude/settings.json,
  # writable by Claude Code itself.
  programs.claude-code = {
    enable = true;
    package = null;
  };

  programs.gh = {
    enable = true;
    package = lib.mkIf isArch (pacmanBin {
      bin = "gh";
      from = pkgs.gh;
    });
    gitCredentialHelper.enable = true;
    settings = {
      git_protocol = "ssh";
      aliases = {
        co = "pr checkout";
        pv = "pr view";
      };
    };
    # `gh dash`: PRs and issues dashboard (on Arch, pacman's gh-dash-bin, linked below)
    extensions = lib.optional (!isArch) pkgs.gh-dash;
  };

  # gh runs an extension from ~/.local/share/gh/extensions/gh-<name>/gh-<name>
  xdg.dataFile."gh/extensions/gh-dash/gh-dash" = lib.mkIf isArch {
    source = config.lib.file.mkOutOfStoreSymlink "/usr/bin/gh-dash";
  };
}
