# GUI applications for Linux desktops (macOS hosts get these via Homebrew casks)
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    ghostty
    spotify
    jetbrains.idea
    zed-editor
    vscode
    varia # download manager (aria2 underneath) for batches of links

    # chat
    slack
    signal-desktop
    zoom-us
    discord
  ];
}
