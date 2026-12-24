#!/bin/bash

# Gnome/GTK apps read settings from here
gsettings set org.gnome.desktop.interface gtk-theme "Adwaita-dark"
gsettings set org.gnome.desktop.interface color-scheme "prefer-dark"
# gsettings set org.gnome.desktop.interface icon-theme "Yaru-blue"

# Set initial theme and background; keep the user's choice on re-runs
mkdir -p ~/.config/archype/current
[[ -e ~/.config/archype/current/theme ]] ||
  ln -snf ~/.config/archype/themes/archype ~/.config/archype/current/theme
[[ -e ~/.config/archype/current/background ]] ||
  ln -snf "$(find ~/.config/archype/current/theme/backgrounds/ -maxdepth 1 -type f | sort | head -1)" ~/.config/archype/current/background

# Vicinae: use the current Archype theme, skip its first-start screen
mkdir -p ~/.local/share/vicinae/themes ~/.local/state/vicinae
ln -snf ~/.config/archype/current/theme/vicinae.toml ~/.local/share/vicinae/themes/archype.toml
[[ -f ~/.local/state/vicinae/onboarding.json ]] ||
  echo '{"version":1,"completedAt":"archype-install"}' >~/.local/state/vicinae/onboarding.json

# The "Keyboard Layout" launcher command. vicinae finds scripts in this folder.
mkdir -p ~/.local/share/vicinae/scripts
ln -sfn ~/.config/archype/hyprland/vicinae/keyboard.sh ~/.local/share/vicinae/scripts/archype-keyboard.sh

# A running vicinae doesn't see newly installed or upgraded extensions until it restarts. Inside Hyprland,
# (re)start it; outside (first install from a TTY, ssh) the autostart starts it at login.
if [[ -n $HYPRLAND_INSTANCE_SIGNATURE ]]; then
  setsid uwsm app -- vicinae server --replace >/dev/null 2>&1 &
fi

# Keyboard layout OSD and waybar updates: autostart runs it at login; inside Hyprland, (re)start it now
if [[ -n $HYPRLAND_INSTANCE_SIGNATURE ]]; then
  pkill -f "archype-keyboard watch" || true
  setsid uwsm app -- archype-keyboard watch >/dev/null 2>&1 &
fi

# A running waybar reads its config only at startup; SIGUSR2 reloads config and style, so changes
# from this install show now. Outside Hyprland the autostart starts it with the new config.
if [[ -n $HYPRLAND_INSTANCE_SIGNATURE ]]; then
  pkill -SIGUSR2 -x waybar || true
fi

# Brave as the default browser, unless one was already chosen
if [[ -z "$(xdg-settings get default-web-browser 2>/dev/null)" ]]; then
  xdg-settings set default-web-browser brave-browser.desktop
fi

# Brave: frame colors from the current theme, applied as a managed browser policy
chromium_theme=~/.config/archype/current/theme/chromium.theme
if [[ -f $chromium_theme ]]; then
  IFS=, read -r red green blue <"$chromium_theme"
  policy=$(printf '{"BrowserThemeColor": "#%02x%02x%02x"}' "$red" "$green" "$blue")
  if [[ "$(cat /etc/brave/policies/managed/color.json 2>/dev/null)" != "$policy" ]]; then
    sudo mkdir -p /etc/brave/policies/managed
    echo "$policy" | sudo tee /etc/brave/policies/managed/color.json >/dev/null
  fi
fi

install_system_file() {
  if ! cmp -s "$1" "$2"; then
    sudo install -Dm644 "$1" "$2"
  fi
}

# Brave: settings that have a policy are locked by it (greyed out in Brave's settings); the rest are
# written into the profile while Brave is closed, as defaults the user can still change
install_system_file "$UNIT_PATH/default/brave-policy.json" /etc/brave/policies/managed/archype.json
archype-brave-prefs

# Default apps for file types, and foot as the terminal for launchers (xdg-terminal-exec, vicinae).
# System-wide files: ~/.config/mimeapps.list and ~/.config/xdg-terminals.list still win over them.
install_system_file "$UNIT_PATH/xdg/mimeapps.list" /etc/xdg/mimeapps.list
install_system_file "$UNIT_PATH/xdg/xdg-terminals.list" /etc/xdg/xdg-terminals.list
for entry in "$UNIT_PATH"/xdg/applications/*.desktop; do
  install_system_file "$entry" "/usr/local/share/applications/$(basename "$entry")"
done
