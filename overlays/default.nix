# Overlays applied on every host (NixOS, macOS and the Arch Home Manager configs).
{
  # pkgs/ as pkgs.<name>
  additions = final: _prev: import ../pkgs final;

  # Fixes to nixpkgs packages. Each says when it can go; patches sit beside this file.
  modifications = _final: _prev: { };
}
