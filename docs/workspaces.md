# Workspaces across screens

Goal: a workspace spans every screen. Workspace 1 holds windows on the laptop and on the external
monitor; switching to 2 switches both screens. Dragging a window to the other screen changes its
screen, not its workspace. When a screen goes away (lid closed, cable unplugged), its windows join the
same workspace on the screen that's left.

Hyprland can't do this natively (a workspace lives on one monitor, a monitor shows one workspace), so
Archype pairs workspaces and keeps them in step from Lua.

## Model

- Screens are ordered into slots: the laptop panel (`eDP-*`) is slot 0, other monitors follow in the
  order they were connected (monitor id), so a new screen never renumbers the others. Slot `s` owns
  Hyprland workspaces `10*s + 1 … 10*s + 10`.
- "Workspace N" (1–10, Super+1…0) is the group `{N, 10+N, 20+N, …}`, one per screen. With a laptop and
  one external: laptop 1–10, external 11–20.
- A screen that's alone, whichever it is, is slot 0 and uses plain 1–10.
- A window's group is `(id - 1) % 10 + 1`. Its slot is decided by the screen it's on.

## Step 1 (done)

Everything stays on the screen that remained; a screen that comes back starts empty. No memory of
where windows were.

### One function: `arrange()`

Stateless and idempotent, so it can run on any event and after a reload. It reads the real state
(enabled monitors, lid, windows) and fixes it up:

1. Work out the active screens: enabled monitors, minus the laptop panel when the lid is closed and
   another monitor is connected. Order them into slots.
2. Disable or enable the laptop panel to match (1), if it doesn't already.
3. Point workspace rules at the right screen: slot `s`'s workspaces bound to its monitor, the first
   five persistent (as waybar shows 1–5 today). Rules for slots that no longer exist are disabled.
4. Move every workspace to its slot's monitor, then move every window whose workspace doesn't match
   its screen's slot to `10*slot + group` (silently, no focus change).
5. Bring every screen to the active group.

It runs on `hyprland.start`, `config.reloaded`, `monitor.added`, `monitor.removed`, and lid
close/open. Order inside a change matters: on lid close, the laptop's workspaces and windows move to
the external before the panel is disabled.

### Switching in step

- A `workspace.active` handler: when a screen switches to group N (a waybar click, Super+N, anything
  else), every other screen switches to its own workspace of group N. Guarded so its own switches
  don't trigger it again.
- Super+N: focus `10*slot + N` on the focused screen (focus stays on that screen); the handler does the
  rest.
- Super+Shift+N: move the window to `10*slot + N` on its own screen and follow, like today.
- Super+Tab / Super+Shift+Tab / Super+scroll: next / previous group that has windows on any screen.
- Super+Shift+O: move the active window to the next screen (wrapping), same workspace, focus follows.
  Nothing happens with one screen.
- Dragging a window to the other screen: Hyprland already puts it on that screen's visible workspace,
  which is the same group. Nothing to do.

### Lid

- Lua lid binding (`switch:on:Lid Switch` / `switch:off:Lid Switch`, locked so it works on the lock
  screen) calls `arrange()`. The lid state is read from `/proc/acpi/button/lid/*/state`, so booting or
  reloading with the lid closed works the same.
- logind stays at its defaults: closing the lid with an external connected doesn't suspend
  (`HandleLidSwitchDocked=ignore`); without one it suspends as before.
- Safety: if no screen would be left enabled (lid closed, then the external unplugged), the laptop
  panel is enabled regardless of the lid, so resume never lands on a black screen.

### Files

- `units/hyprland/default/workspaces.lua` (new): `arrange()`, the event handlers, the workspace and lid
  bindings. Loaded from `archype.lua`.
- `units/hyprland/default/bindings.lua`: the workspace bindings move out to `workspaces.lua`.
- `units/hyprland/config/waybar/config.jsonc`: `format-icons` show 11–20 as 1–0; `persistent-workspaces`
  removed (Hyprland's persistent rules from `arrange()` take over, per screen). On-click `activate`
  stays; the `workspace.active` handler syncs the other screen.
- `docs/notes.md`: whatever the Lua API turns out to do differently from the stubs.

No external daemon or script: everything runs inside Hyprland's Lua, so it can't die separately.

### Lua API

All of the above was checked against Hyprland 0.57 before writing it; what the stubs don't say is in
`notes.md` (Hyprland section).

### Testing

Tested 2026-12-14 on the laptop (switching, moving, bars, lid close/open, HDMI unplug/replug).

- VM: a second output with `hyprctl output create headless` / `hyprctl output remove`, to test
  switching, waybar, plug and unplug. The lid can't be tested there (`arrange()` can be called with a
  fake lid state instead).
- Laptop: HDMI plug/unplug, lid close/open with and without the external, boot and resume with the
  lid closed, unplugging while the lid is closed.

## Step 2 (later)

Remember screens: when a screen goes away, record which windows were on it; when it comes back, move
the windows that still exist back to it (into whatever group they're in by then). Only changes the
"where does a window go when screens split" decision in `arrange()`.

## Not in this plan

Resolution, scale and physical position (`monitors.lua` rules by monitor description), and a binding
to move focus between screens. Next topics after step 1.
