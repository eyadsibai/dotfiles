-- Host-specific Hyprland bindings for vector (loaded by hypr/bindings.lua).

-- X: Super+Shift+X opens/focuses the X web app (single window, no duplicates)
o.rebind("SUPER + SHIFT + X", "X", "omarchy-launch-or-focus-webapp chrome-x.com https://x.com/")

-- TV remote (eyad.media): touchpad, buttons and typing for the living-room TV
o.bind("SUPER + SHIFT + R", "TV remote", "omarchy-shell eyad.media remote")

-- Sanabil: swap the current Sanabil theme for its light or dark partner
-- (sanabil-mode, from ~/dev/omarchy-sanabil-theme; linked in hosts/vector)
o.bind("SUPER + ALT + T", "Sanabil light/dark", os.getenv("HOME") .. "/.local/bin/sanabil-mode toggle")
