# CI

## GitHub Actions (always on)

`.github/workflows/check.yml` runs on every push, and every Saturday:

- **eval**: every NixOS, macOS, and Home Manager configuration and every flake check,
  without building, then the shell regression tests (`tests/shell/run`). The list is
  `evalTargets` in `flake.nix`, the same one `just check` evaluates, so a new host is
  picked up by itself.
- **packages**: builds everything in `pkgs/` on x86 and ARM Linux and Apple Silicon, so
  a re-released download with a new hash fails here instead of at the next switch.
- **homes**: builds the Home Manager configurations of vector and cachy.
- **full**: builds every host in `hostInventory`, only on Saturdays and when started by
  hand. The largest closures may not fit on a hosted runner.
- **format & lint**: `nix fmt -- --ci`, `statix`, `deadnix`, `shellcheck`, and `ruff`.

`homelab.yml` boots the homelab in a VM (`tests/homelab.nix`) when the homelab
modules, the test, `flake.nix` or `flake.lock` change.

Standalone tools split into their own repositories (`omarchy-tv`,
`omarchy-meetplanner`, `omarchy-cava-bar`, `claude-config-backup`) run their unit and
integration tests in each repo's own `.github/workflows/ci.yml`.

`updates.yml` runs on Mondays: it updates `flake.lock`, evaluates everything, and opens
a PR listing the upstream commits, unless an earlier one is still open. The repository
has to allow Actions to create pull requests. GitHub doesn't start `check` by itself on
a PR opened with the workflow's own token, so run it by hand on the branch before
merging. `just upgrade` still updates inputs by hand. Dependabot
(`.github/dependabot.yml`) proposes newer versions of the pinned actions every week.

## Buildkite on the workstation (opt-in)

`modules/nixos/ci/buildkite.nix` defines two Buildkite agents (`it-1`, `it-2`) for
running integration tests on `workstation` (with RTX 4090 access and CPU/memory caps).
It isn't imported by default; to enable it, create `secrets/buildkite.yaml`
(`just secret buildkite` with `agent-token` and `ssh-key`) and import
`../../modules/nixos/ci/buildkite.nix` from `hosts/workstation/default.nix`.
