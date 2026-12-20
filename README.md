<div align="center">

# ❄️ dotfiles

**Every machine I own, in one flake.**

NixOS on the desk, Omarchy on Arch on the laptop I carry, nix-darwin on the Macs, Home
Manager underneath all of them. About 7,600 lines of Nix, and every setting lives in exactly one place.

[![check](https://github.com/eyadsibai/dotfiles/actions/workflows/check.yml/badge.svg)](https://github.com/eyadsibai/dotfiles/actions/workflows/check.yml)
[![NixOS unstable](https://img.shields.io/badge/NixOS-unstable-5277C3?logo=nixos&logoColor=white)](https://nixos.org)
[![nix-darwin](https://img.shields.io/badge/nix--darwin-Apple%20Silicon-000000?logo=apple&logoColor=white)](https://github.com/nix-darwin/nix-darwin)
[![Omarchy](https://img.shields.io/badge/desktop-Omarchy%20on%20Hyprland-1a1b26)](https://github.com/olafkfreund/nixarchy)
[![1Password](https://img.shields.io/badge/keys-1Password-0094F5?logo=1password&logoColor=white)](#keys-live-in-1password)

</div>

---

## What this is

My personal configuration, not a framework. The desktop is [Omarchy](https://omarchy.org),
brought to NixOS by [nixarchy](https://github.com/olafkfreund/nixarchy), so the Nix machines
start from the same desktop as the Arch ones I sit at: Omarchy's Hyprland keybinds, its bar,
its Tokyo Night. What I've added on top (`files/`: my own bindings, theme hooks, bar widgets,
the TV) is on the Arch machines only. Everything in here is something I actually run, and
the non-obvious parts are commented with the reason.

## The machines

| Host | What it is | Notes |
|---|---|---|
| `workstation` | NixOS · Intel, 128 GB, RTX 4090 | The machine for all the dirty work: builds, Docker and libvirt, Ollama and LM Studio on the GPU, anything that needs cores or VRAM. Logs in at boot and locks itself, never sleeps, streams to the Macs over Sunshine. Used over Tailscale as much as at the desk. |
| `eyad-nixos` | NixOS · AMD ThinkPad | Same Omarchy desktop, plus the laptop quirks (kernel params this ThinkPad needed, power-profiles-daemon, trackpoint). |
| `eyad-m3`, `eyad-mac` | macOS · Apple Silicon | One configuration, two names. macOS defaults, Homebrew casks managed declaratively, a Linux builder VM, Rosetta. |
| `vector` | Omarchy on Arch · Dell XPS 14 (2026) | The laptop I carry. Arch and Omarchy own the system; Home Manager on its own adds the shell, CLI, git and the files in `files/`. |
| `cachy` | Omarchy on Arch · desktop | Reached remotely for development. Same as `vector`, with fish as the interactive shell. |
| `spark` | Ubuntu · NVIDIA DGX Spark (arm64) | Where the models run, reached over ssh. Ubuntu owns the system; Home Manager on its own adds the shell, CLI, git and ssh setup, and Nix installs the programs to go with it, since apt has few of them ([Setting up spark](#setting-up-spark)). |
| `vm-fusion`, `vm-utm` | NixOS · aarch64 VM on the Macs | A full GNOME desktop that runs full screen on a Mac, for dev work in Linux while the Mac keeps its apps ([Mitchell Hashimoto's setup](https://github.com/mitchellh/nixos-config)). One for VMware Fusion, one for UTM; see [A NixOS VM on the Mac](docs/mac-vm.md). |
| `home-server` | NixOS | Not installed yet. It will replace the Unraid box: backups and data, Plex, and the long list of homelab services that go with them. Encrypted and unlocked by the TPM, a root wiped on every boot, updated from here with `just deploy` ([docs/home-server.md](docs/home-server.md)). |

The large models run on `spark`, where only my own setup is managed from here, not the
system or the model stack; the workstation keeps the small ones.

## How it's put together

```mermaid
flowchart LR
  flake["flake.nix<br/>mkNixos · mkDarwin · mkArch · mkLinux"]

  subgraph hosts["hosts/"]
    ws[workstation]
    lap[eyad-nixos]
    srv[home-server]
    vms["vm-fusion · vm-utm"]
    mac["mac<br/>(eyad-m3, eyad-mac)"]
    arch["vector · cachy<br/>(Omarchy on Arch)"]
    spark["spark<br/>(Ubuntu DGX)"]
  end

  subgraph modules["modules/"]
    common["common<br/>Nix settings, caches, nh"]
    nixos["nixos<br/>base · ssh · users · secrets · 1Password"]
    optin["opt-in<br/>desktop · sunshine · ai · virtualisation"]
    darwin["darwin<br/>defaults · Homebrew · apps"]
    home["home<br/>shells · CLI · git · ssh · 1Password<br/>newsboat · herdr · mpv"]
  end

  files["files/<br/>Omarchy configs · tv · beam · scripts"]

  flake --> hosts
  ws & lap & srv & vms --> nixos
  ws --> optin
  lap -->|desktop| optin
  mac --> darwin
  nixos & darwin --> common
  nixos & darwin --> home
  arch -->|Home Manager only| home
  arch -->|my.files| files
  spark -->|Home Manager only| home
  spark -->|host-spark| files
```

```
flake.nix          inputs, mkNixos / mkDarwin / mkArch / mkLinux, hosts, packages, checks
hosts/<name>/      hardware and what that machine is for; nothing shared lives here
modules/common/    Nix itself: caches, GC, nh, trusted users (both platforms)
modules/nixos/     every NixOS host gets default.nix; desktop, sunshine, ai and
                   virtualisation are opt-in by import; homelab/ is home-server's services
modules/darwin/    macOS defaults, Homebrew, Mac-only apps
modules/home/      Home Manager for every machine: shells, CLI, git, ssh, 1Password,
                   newsboat, herdr, mpv; firefox and the GUI apps only on Linux desktops
files/<package>/   plain config files mirroring ~, linked one by one (like stow); a host
                   lists the packages it wants, host-<name> last
pkgs/, overlays/   packages not in nixpkgs (pkgs.<name> everywhere), fixes to nixpkgs
scripts/           what the Arch and Omarchy `just` recipes run
tests/             the homelab booted in a VM (a flake check, which CI runs)
docs/              longer procedures: the Mac VMs, installing home-server, the homelab, CI
omarchy-defaults/  the Omarchy default each file in files/ was last merged against
arch/              the two root-owned files an Arch/Ubuntu machine needs,
                   common.packages + <host>.packages: what each Arch host has installed
                   beyond Omarchy's own lists, and <host>.ufw: extra firewall rules
apt/               <host>.packages: what I've installed with apt on spark on top of the image
secrets/           sops-encrypted, recipients in .sops.yaml
```

The one rule: **a setting has one home.** Anything needing root, hardware or a daemon goes
in `modules/nixos` or `modules/darwin`; everything else goes in Home Manager so every
machine gets it. A host file only says what makes that machine different. Optional
features are modules you import, and the few custom options live under `my.*`
(`my.files`, `my.desktop.autoLogin`, `my.server`, `my.homelab`, `my.secureBoot`).

## Omarchy on Arch

`vector` and `cachy` are `homeConfigurations` (`eyad@vector`, `eyad@cachy`): Home Manager
without NixOS. The two root-owned files they need are `arch/nix.conf` (flakes, and me as a
trusted user so my own `~/.config/nix/nix.conf`, written by Home Manager with the same
caches as every other machine, is honoured) and the pacman hook `arch/spicetify.hook`
that keeps Spotify patchable. `just switch` compares both with what's installed
(`scripts/host-system`) and asks for sudo only when one differs, after showing the
difference. The same script reconciles the firewall: `arch/<host>.ufw` lists what a
machine lets in beyond Omarchy's rules (vector: sshd, Sunshine), tagging its
own rules with `comment=dotfiles` so added lines go in and dropped lines come out
without touching Omarchy's own rules. An untagged rule that already matches the list
stays unmanaged. Preview adoption with `just host-system --check --migrate` and run
`just host-system --migrate` to tag exact matches during normal reconciliation.

Pacman installs the system, Omarchy and every program, the CLI tools and shells included
(`arch/common.packages` plus `arch/<host>.packages`; `just switch` installs what they list
and the machine lacks, and never removes anything); Home Manager writes only their config. Where a
module can't be told to skip its program, it gets a link to pacman's copy
(`modules/home/pacman-bin.nix`). Nix still installs its own tooling (nh, nil, nixd, devenv)
and cava, which is easier from Nix than from Arch's repos.
mpv has one configuration everywhere; on Arch its binary and uosc come from pacman, as
Nix's mpv can't reach the GPU there.

Spotify follows the Omarchy theme through spicetify, and stays themed: a theme change, a
new Spotify or spicetify from pacman, and a fresh machine's first `just switch` all
apply it (the theme-set hook `10-spotify.sh`, re-run by the `spotify-theme` user service).
spicetify comes from the AUR, which has the release that knows a new Spotify the day
it's made. The same hook holds spicetify's settings and the two lists of what it adds:
extensions (an unbiased shuffle, vim keys, the album over the whole window, a trash bin,
and from `files/spotify`: `alwaysPrivateSession.js`, which keeps Spotify in a private
session, and the loaders for Spicy Lyrics and Sort Play) and apps (lyrics, new releases,
and the Marketplace for the community's extensions). Change a list and the next `just switch` applies it. Spotify runs natively
on Wayland (`files/spotify/.config/spotify-flags.conf`), so it follows the monitor's scale.

The files in `files/` are linked to the checkout, not copied into the store, so editing
`~/.config/hypr/bindings.lua` edits the repo. Where one of them replaces an Omarchy default,
Omarchy updates can't silently overwrite it or leave it behind:

- Anything Omarchy writes into a linked file lands in the repo and shows up in `git diff`.
- `omarchy-defaults/` keeps the default each file was last merged against, and each
  machine keeps the rest of Omarchy's defaults as it last saw them: the templates I don't
  override, and Omarchy's own `default/` tree that Hyprland and bash source. After
  `omarchy update` the post-update hook says how many changed, and `just omarchy-check
  --diff` shows them. `just omarchy-review` (a step of `just upgrade`) takes them all
  into my versions without asking: 3-way, so only Omarchy's change is applied (JSON by
  structure); where we both changed the same lines Omarchy's side wins, and my file as it
  was is kept under `~/.local/state/dotfiles/omarchy-defaults/mine/` (git has the repo's).
  New templates are copied where I have none. It refuses to run on a machine with an older Omarchy than the recorded
  one.
- A file Omarchy replaces instead of writing through loses its link. The bar's
  `shell.json` does on every change in Settings, so a user path unit copies it back into
  the repo and relinks it; `just omarchy-links` lists any other, and `just omarchy-adopt`
  takes them in.
- Monitors on vector belong to [hyprmoncfg](https://hyprmoncfg.dev): its panel in the bar
  (the `crmne.hyprmoncfg` plugin) saves a profile per place, and its daemon applies the one
  that matches the screens connected, on plugging in, closing the lid and waking. The
  profiles are `files/hyprmoncfg`, linked as a whole folder so a saved one lands in the
  repo. The layout it generates stays out of it (`~/.config/hypr/hyprmoncfg-monitors.lua`,
  loaded by the last line of `hyprland.lua`, which does nothing where the file is absent).

## TV, the living room, and standalone plugins

Four self-contained projects live in their own public repositories (`flake = false` inputs in
`flake.nix`, linked live from `~/dev/<repo>` when cloned locally and from the pinned flake input
otherwise via `modules/home/files.nix`):

- **[omarchy-tv](https://github.com/eyadsibai/omarchy-tv)**: live TV in mpv (`tv`) with grouped
  `uosc` menus, favourites, instant dual-window Hyprland PiP (`tv --pip`, `tv --swap`), weekly
  streak-based pruning/revival (`tv-check`), and the `eyad.tv` bar widget. Only the personal
  playlist (`files/tv/.config/tv/tv.m3u`) stays in this repo.
- **[omarchy-meetplanner](https://github.com/eyadsibai/omarchy-meetplanner)**: WorldTimeBuddy-style
  hour grid and shared working-hours overlap widget (`eyad.meetplanner`) for Elsewhen's cities.
- **[omarchy-cava-bar](https://github.com/eyadsibai/omarchy-cava-bar)**: MPRIS-gated `cava`
  spectrum visualizer (`eyad.cava`) for the Omarchy bar.
- **[claude-config-backup](https://github.com/eyadsibai/claude-config-backup)**: `backup-claude-config`
  CLI archiving `~/.claude`, filtered `~/.claude.json`, and `~/.agents` without caches or transcripts.

**[Beam](https://github.com/eyadsibai/beam-tv)** isn't one of them: the commands (`beam`, `lgtv`,
`cast`, `tv-screen` and the rest) come from the AUR (`beam-tv-bin`, in `arch/common.packages`),
and the `eyad.beam` bar panel, remote and caster from `omarchy plugin`, which `just switch` runs
for the plugins in `arch/common.plugins` (`scripts/omarchy-plugins`). Only the TV and Sonos names
and the scenes stay here, in `files/beam/.config/beam/`.

Editing a file in a cloned one is live at once, like anything under `files/`. Adding,
moving or removing a file is not: which files get a link is read from the revision
`flake.lock` pins, so the change has to be pushed and the lock moved (`just upgrade` offers
both, or `git push` there and `just update <repo>` here) before a switch links it. For the
same reason a checkout that's behind the lock leaves links dangling until it's pulled, which
`just upgrade` also offers. A checkout on a branch of its own (a pull request's) is fine for
as long as the branch only edits files; once it adds or removes one, only merging it settles
that, since the lock follows `main`. `just switch`, `just upgrade` and `just doctor` name the
files a checkout has that the lock doesn't link, or the other way round, and say which of
these it is (`scripts/repos`).

A repo-only file at the top of one of these repos (a changelog, a linter's config) needs its
name in `modules/home/files.ignore`, or the next switch links it into `~`.

## Decisions worth knowing

- **nixarchy follows main.** Main runs ahead of the release tags and carries fixes they
  don't have yet, so `just upgrade` moves it with everything else. It's one maintainer's
  project: `just vm` before switching a NixOS machine to a big jump.
- **Only three binary caches are trusted:** `cache.nixos.org`, nix-community, and the
  community CUDA cache (through nixarchy's `cudaCache`, which only applies where the NVIDIA
  driver is on). Hyprland therefore comes from nixpkgs, not nixarchy's hyprwm input, and
  nixarchy's own small pieces build locally. A mirror sits in front of `cache.nixos.org`
  because the CDN route from home caps at ~1 MB/s and the mirror does 3–4× that, same
  signatures.
- **The workstation logs in at boot, then locks within a second.** Sunshine and gliff need
  a session to attach to after a reboot nobody is standing in front of. Sleep is disabled
  at the systemd level for the same reason: a remote machine that suspends is a brick.
- **Closed NVIDIA driver, LTS kernel.** The 4090 works with the open modules too, but this
  is what the machine has always run, and nixarchy's default of the newest kernel is one
  more thing to break on a machine I fix over SSH.
- **CUDA per package, never globally.** `nixpkgs.config.cudaSupport = true` only ever
  rebuilt Firefox and btop. Ollama gets `ollama-cuda`; btop gets an override.
- **Ollama listens on the tailnet, on its port only.** It has no authentication, so the
  firewall opens 11434 on `tailscale0` and nothing else. Same for Sunshine. nixarchy's
  trusted-tailnet option would open everything; this doesn't.
- **Rebuilds by hand, with a diff.** `nh os switch` shows what changes before activating,
  and `nh clean` keeps the last 10 generations and 7 days. No machine updates itself,
  home-server included: `just deploy home-server` builds it here and switches it over
  Tailscale, so nothing on the server pulls code.
- **Claude Code and codex update themselves.** Both come from their own installers into
  `~/.local/bin` (codex from Homebrew on the Macs and mise on Arch), so a release arrives
  the day it's out, and codex isn't compiled here on every nixpkgs bump. On NixOS Claude
  Code runs through nix-ld.
- **Homebrew with `cleanup = "zap"`.** On the Macs, anything not in `homebrew.nix` is
  removed on the next switch. The list *is* the Mac.
- **Two-tier toolchains: universal runtimes global, project SDKs in `devenv`.** Machines
  ship `devenv`, `direnv`, the editors, and the two runtimes needed outside project folders
  (`uv` and `node`, plus `mise` on Arch for ad-hoc standalone CLIs not in pacman). Language
  SDKs and heavy toolchains (Go, Rust, Java, .NET, Ruby, Scala, PHP, R, TeX, project-pinned
  Python/Node) live in each repo's `devenv.nix`.

## Keys live in 1Password

My own SSH key isn't on any of these disks. The SSH agent and git authentication go through
the 1Password app, with one wrinkle for a machine that's used over SSH:

- **The right agent for the session.** At the desk, SSH asks the local 1Password. Over SSH
  with a forwarded agent (`ssh -A`), the forwarded one wins, so the approval prompt appears
  on the screen I'm actually looking at. Over SSH *without* one, it falls back to the local
  app rather than having no key at all. One `Match exec` rule in
  `modules/home/onepassword.nix` decides. Logging in to the workstation, cachy or desktop
  forwards 1Password's agent by its socket: plain `ssh -A` forwards `$SSH_AUTH_SOCK`,
  which is gnome-keyring's on Omarchy and launchd's on a Mac. Panes in hc and herdr
  outlive the login that opened them, so SSH in a pane looks for whichever forwarded
  agent is alive right now.
- **Commits aren't signed.** They were, through 1Password, but signing kept failing when
  its approval prompt couldn't reach the app. The older commits still verify
  (`git log --show-signature`) against the key in `modules/common/signing-key.nix`.
- **Three keys are on disk on purpose**, for work that runs with nobody there to approve a
  prompt. On `cachy`, drover has a key of its own for the workstation. `cachy` and the
  workstation each have one for GitHub (`~/.ssh/<hostname>_github`), so agents there can
  push while the laptop is asleep; it can be revoked on GitHub without touching the rest.

API keys for the shell work the same way: in `modules/home/onepassword.nix` a variable
holds a 1Password reference (`OPENAI_API_KEY = "op://Private/OpenAI/credential"`), and
only a command run under `op run --` (alias `opr`) sees the value.

System secrets use [sops-nix](https://github.com/Mic92/sops-nix): age keys derived from each
host's SSH host key, plus a personal key backed up in 1Password. A machine decrypts its own
secrets at activation, into RAM, never into the store.

## Where nixarchy needed help

Fixed here, reported upstream. The workarounds live in `modules/nixos/desktop.nix`,
`modules/home/omarchy.nix` and `modules/home/omarchy-apps.nix`, and go once nixarchy main
has the fix.

| Gap | Fix | Upstream |
|---|---|---|
| After a switch, a changed prompt stays stale until the next login or theme change: omatheme copies the new `starship.toml` but doesn't re-render from it. | An activation step runs `hyprchroma shell` after omatheme's own. | omatheme#60 |
| Superwhisper, an Omarchy preinstall, isn't in nixarchy. | Packaged in `pkgs/` and installed for the user, with its user service and Omarchy bar panel. | not reported |
| nixi, nixarchy's beginner guide, brings in codex through codex-acp. nixpkgs' codex isn't in the binary cache, so it compiled here on every update, with about 3 GB of downloads. | Off: `services.nixi.enable = false`. | not reported |

## Setting up an Arch machine

Omarchy first, then Nix from pacman, then Home Manager:

```bash
sudo pacman -S nix
git clone git@github.com:eyadsibai/dotfiles.git ~/dev/dotfiles
cd ~/dev/dotfiles
sudo cp arch/nix.conf /etc/nix/nix.conf    # flakes, the caches, me as a trusted user
sudo systemctl enable --now nix-daemon.socket
sudo systemctl restart nix-daemon

cp -r hosts/vector hosts/$(hostname -s)    # new machine only: also add it to homeConfigurations
                                           # in flake.nix and give it a files/host-<name>
nix develop -c just switch                 # just and nh come from the dev shell until then;
                                           # asks for sudo to install the Spotify pacman hook,
                                           # then installs the pacman/AUR packages that
                                           # arch/<host>.packages lists
```

Arch's `nix` no longer has a `nix-users` group; the daemon socket is open to every
local user, so there's no group to join. The first `switch` moves any file it would
replace aside as `*.hm-backup`: go through them (`find ~ -name '*.hm-backup'`) and move
anything worth keeping into the repo. Then open a new terminal for the Nix `PATH`,
`direnv allow` in the repo, and `systemctl --user enable --now tv-check.timer`.
Finally sign in to the 1Password app at the machine and turn on Settings → Developer →
"Use the SSH agent", or pushing to GitHub can't use the key.

## Setting up spark

Ubuntu as NVIDIA ships it, then Nix from its own installer (apt's is too old), then Home
Manager on its own as on the Arch machines. The difference is who installs the programs:
there is no pacman list here, so Nix does, as on NixOS (`mkLinux` in `flake.nix`;
`hosts/spark` picks the shared modules, leaving out what needs a desk).

```bash
sh <(curl -L https://nixos.org/nix/install) --daemon    # then open a new shell
git clone https://github.com/eyadsibai/dotfiles.git ~/dev/dotfiles
cd ~/dev/dotfiles
sudo cp arch/nix.conf /etc/nix/nix.conf    # flakes, the caches, me as a trusted user
sudo systemctl restart nix-daemon
nix develop -c just switch                 # just and nh come from the dev shell until then
```

The first switch downloads about 2 GB and compiles only a few small things. It moves
Ubuntu's `~/.bashrc`, `~/.profile`, `~/.zshrc` and the hand-written `~/.ssh/config` aside
as `*.hm-backup`; what installers had appended to them is in `hosts/spark`. spark has no
key of its own, so pushing from it (and `ssh` from it to the others) needs an agent
forwarded from the machine you came from.

apt keeps what Nix can't provide or shouldn't: drivers, services, libraries to build
against, desktop apps from a vendor's repository. What I've installed with it on top of
the image is `apt/spark.packages`, read from apt's own history (`scripts/apt-packages`).
After Home Manager, `just switch` installs what the list has and the machine lacks, then
asks about each package I've installed since that isn't listed, and about any whose
commands Nix installs as well, so a program ends up in one place: add it to
`hosts/spark` and let the review uninstall apt's copy.

## More

- [docs/mac-vm.md](docs/mac-vm.md): `vm-fusion`/`vm-utm`, a NixOS desktop VM on the Macs,
  and setting up a new Mac from an existing one.
- [docs/home-server.md](docs/home-server.md): installing home-server (encrypted, TPM-unlocked,
  a root wiped on every boot, updated with `just deploy`).
- [docs/homelab.md](docs/homelab.md): home-server's services (Plex and the *arr apps,
  Miniflux, Immich, Paperless, games streamed to the TVs, ...), how to add one, and
  turning on disks, the domain, the VPN and backups as they're decided.
- [docs/ci.md](docs/ci.md): GitHub Actions, and the opt-in Buildkite agent module for
  running builds and integration tests on `workstation`.
- [CLAUDE.md](CLAUDE.md) (also `AGENTS.md`): how to check a change and write commits, for
  coding agents and for me.

## Day to day

Clone to `~/dev/dotfiles` (the path `nh` and Omarchy's Update menu expect), `direnv allow`
once for the dev shell. Two commands are the same on every machine, and are all a normal
day needs:

- **`just switch`** makes this machine match the repo, after editing it or pulling.
- **`just upgrade`** gets the newest of everything and then switches. It asks before each
  step and skips the ones a machine has no use for: on NixOS and macOS it's `git pull`,
  `nix flake update`, the switch and a commit of `flake.lock`; on Arch `omarchy update`
  and what follows it (detached links, changed defaults) come after the pull, and the
  package list is checked at the end. `flake.lock` is shared, so after upgrading one
  machine and pushing, the others need only `git pull` and `just switch`; on an Arch
  machine run `just upgrade` there too, which pulls the new lock itself, and say no to
  the flake update, since its pacman packages are its own. It also pulls the standalone
  repos cloned beside this one (below), which a new lock expects to be at the revisions
  it pins.

| Command | Does |
|---|---|
| `just switch [host]` | build, show the package diff, activate; on NixOS it first fetches the big files only the slow CUDA cache has over many connections (`scripts/slow-caches`); on Arch also the two root-owned files, and any firewall rule `arch/<host>.ufw` or package `arch/<host>.packages` lists that's missing |
| `just upgrade` | pull, the newest of everything, then switch, commit and reboot if the kernel changed, asking before each (`scripts/upgrade`) |
| `just build [host]` | build and show the diff only |
| `just boot [host]` | NixOS: activate on next boot, for desktop or login changes |
| `just vm [host]` | NixOS: boot the exact configuration in a throwaway QEMU VM (no NVIDIA) |
| `just deploy <host> [addr]` | NixOS: build a host here and switch it over SSH (Tailscale name by default), then say whether it needs a reboot; how home-server is updated |
| `just vm-install <host> <ip>` | Mac: install `vm-fusion` or `vm-utm` on a VM booted from the NixOS ISO |
| `just mac-copy <name> <user@ip>` | Mac: copy a Mac's built system to a new Mac before its first switch |
| `just update [input...]` | only move `flake.lock`, without switching: every input, or the ones named |
| `just check` | evaluate every host and flake check, run shell tests, formatting and linting |
| `just check-fast [host]` | evaluate one host and check formatting and linting |
| `just test` | run isolated shell regression tests with mock package managers, firewall and home directories |
| `just hosts` | list hosts, configuration types, platforms and build targets |
| `just plan [host]` | build and show the generation diff on NixOS and macOS. On standalone Linux, preview root files, firewall, package lists and home files |
| `just audit` | run the local doctor and evaluate the fleet with deprecation warnings |
| `just update-preview [input...]` | write candidate pins to a temporary lock and show upstream commit subjects when GitHub is available |
| `just rollback` | confirm activation of the previous NixOS, Darwin or standalone Home Manager generation |
| `just lint` | run repo-wide Nix (`statix`, `deadnix`), shell (`shellcheck`), and Python (`ruff`) linters |
| `just fmt` | format the Nix files |
| `just generations` | NixOS: list the system generations |
| `just clean` | drop old generations, GC the store |
| `just secret <name>` | edit `secrets/<name>.yaml` |
| `just home-preview` / `home-backup` | Arch and spark: list every file in `~` a switch would replace or add, with diffs / and archive the existing ones first |
| `just host-system [--check] [--migrate]` | Arch and spark: install root-owned files (`nix.conf`, Spotify hook) and missing firewall rules (`just switch` runs it) |
| `just arch-save` | Arch: rewrite `arch/<host>.packages` from what's installed beyond `arch/common.packages`, after installing or removing something by hand (`just upgrade` offers it when the two differ) |
| `just omarchy-check [--diff]` / `omarchy-review` | list every Omarchy default that changed since I last went through them (with the diffs) / take them all into mine |
| `just omarchy-links` / `omarchy-adopt` | Arch: list linked files an Omarchy update detached / copy them into the repo and relink them |
| `just omarchy-diff [paths]` | diff my setup against stock Omarchy |

`host` defaults to the current machine; on Arch, `switch` and `build` act on the Home Manager
configuration. A generation rollback leaves live checkout edits, apt and pacman
packages, firewall rules and service data in place. Home Manager can move conflicting
files to `*.hm-backup`. The private `just home-backup` archive also covers known
activation paths such as authorized keys, launchers and MIME preferences at their
default locations. It does not capture arbitrary changes made by external hooks.

The Git merge driver uses Python 3.9+ and merges independent lock nodes against
their common ancestor. Conflicting edits to one node require manual resolution.
During a pull that overlaps local edits to `flake.lock`, `just upgrade` prints the
recovery directory. Copy out any files you need before temporary storage is cleaned.
After updating this checkout, switch once to register the three-argument Git driver.

CI evaluates every host, runs regression tests and linting, builds both Arch homes
and builds local packages on native Linux and Apple Silicon runners. The homelab VM
runs when its inputs change. Every Saturday, and on manual dispatch of `check`, a
separate job builds each host. Large closures may exceed hosted runner storage.

Dependabot checks action pins weekly. Monday's flake workflow evaluates a candidate
before opening a PR, skipping weeks with a pending proposal. The repository must
allow Actions to create pull requests. Review the upstream summaries and run checks
before merging. No workflow activates a generation.

Small things in `modules/home/` I'd miss if they were gone:

- **newsboat** with 269 feeds and 475 YouTube channels (`newsboat-yt`), vim keys, and macros
  to send a link to mpv, yt-dlp or `download_arxiv`; `rssadd` and `ytadd` subscribe to a
  site or a channel; `transcribe` turns a video or podcast episode into text (the site's
  captions when it has them, Whisper otherwise). The feed lists are plain files linked into `~/.config`, so
  `rssadd <url>` edits the repo.
- **herdr**, a tmux-style workspace manager for coding agents, with keys mirroring Omarchy's
  tmux config. Its config is linked from the repo too.
- **`x`** extracts any archive, **`wh`** says where a command really lives, **`getip`**,
  **`gitignore <lang>`**.
- **`dl`** and **`ul`** copy files between a machine I'm logged in to over SSH and the one
  I'm typing on, from any terminal.
- About 50 git aliases (`l3`, `today`, `undo`, `ours`/`theirs`, `cleanup-local`, `unfuck`),
  and `gh:owner/repo` as a clone URL.
- Firefox with its extensions installed through policies and the privacy and telemetry
  prefs I want; mpv with the same h/j/k/l keys everywhere.

## When it breaks

Ten generations in the boot menu (two on the workstation: with the NVIDIA driver in the
initrd, its boot partition has room for no more), `nh os rollback` over SSH, and `just vm`
before anything that touches the login path. The Omarchy machines also have a second boot
entry, "gnome": the same system with GNOME instead of the Omarchy session, for when an
update breaks Hyprland or the desktop itself (`modules/nixos/fallback-desktop.nix`).
home-server snapshots its apps' state before every switch, because rolling NixOS back
doesn't roll back what the new versions did to their databases. The boot-menu editor is
off on every host, so nobody at the keyboard gets a root shell with `init=/bin/sh`.

## Built on

[nixpkgs](https://github.com/NixOS/nixpkgs) ·
[Home Manager](https://github.com/nix-community/home-manager) ·
[nix-darwin](https://github.com/nix-darwin/nix-darwin) ·
[nixarchy](https://github.com/olafkfreund/nixarchy) /
[Omarchy](https://github.com/basecamp/omarchy) ·
[sops-nix](https://github.com/Mic92/sops-nix) ·
[nix-index-database](https://github.com/nix-community/nix-index-database) ·
[nixos-hardware](https://github.com/NixOS/nixos-hardware) ·
[nh](https://github.com/nix-community/nh)

<div align="center">
<sub>Not meant to be used as-is: the hostnames, keys and feeds are mine. Borrow anything.</sub>
</div>
