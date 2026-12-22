#!/bin/bash

# udiskie starts with the Hyprland session. Restarted now if a session is running, so updates take effect.
systemctl --user link ~/.config/archype/disks/archype-disks.service
systemctl --user enable archype-disks.service
if systemctl --user is-active --quiet graphical-session.target; then
  systemctl --user restart archype-disks.service
fi
