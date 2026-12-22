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
