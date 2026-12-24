#!/bin/bash

# udiskie starts with the Hyprland session. Restarted now if a session is running, so updates take effect.
systemctl --user link ~/.config/archype/disks/archype-disks.service
systemctl --user enable archype-disks.service
if systemctl --user is-active --quiet graphical-session.target; then
  systemctl --user restart archype-disks.service
fi

# Yazi: mount, unmount and eject drives (M in yazi), with udisks2 like udiskie
if ya pkg list | grep -q 'yazi-rs/plugins:mount'; then
  ya pkg upgrade yazi-rs/plugins:mount
else
  ya pkg add yazi-rs/plugins:mount
fi

# Disks (archype-disk) in the launcher
install_system_file() {
  if ! cmp -s "$1" "$2"; then
    sudo install -Dm644 "$1" "$2"
  fi
}
for entry in "$UNIT_PATH"/xdg/applications/*.desktop; do
  install_system_file "$entry" "/usr/local/share/applications/$(basename "$entry")"
done

# archype-disk-format became archype-disk-write
sudo rm -f /usr/local/libexec/archype-disk-format /usr/local/libexec/archype-disk-format.bak.*
