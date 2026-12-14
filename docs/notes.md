# Notes

Things learned the hard way. Each one cost a debugging session.

## Hyprland

- **Config is Lua since 0.55** (hyprlang `.conf` is deprecated and gets dropped). Hyprland picks
  `hyprland.lua` over `hyprland.conf` at **start**; a reload doesn't switch formats.
- **`hyprctl dispatch` takes Lua** with a Lua config: `hyprctl dispatch 'hl.dsp.dpms({ action = "disable" })'`.
  The old `hyprctl dispatch dpms off` fails. Check `hypridle.conf` and scripts when adding commands.
- `hyprctl keyword` doesn't work with a Lua config. Try an option live with
  `hyprctl eval 'hl.config({ input = { follow_mouse = 2 } })'`; a reload resets it.
- **"Lockscreen app died" after the screen wakes** means hyprlock aborted (`coredumpctl list`). With
  0.57's default `quirks.skip_non_kms_dmabuf_formats = true` it crashed on every DPMS wake; `envs.lua`
  sets it to `false`. Recover from a TTY: `hyprctl -i 0 eval 'hl.config({ misc = { allow_session_lock_restore = true } })'`,
  then `hyprctl -i 0 dispatch 'hl.dsp.exec_cmd("hyprlock")'`.
- `require()` caches modules for Hyprland's lifetime. `archype.lua` clears `archype.*` and `hypr.*` from
  `package.loaded` so `hyprctl reload` sees edits.
- **Hyprland reloads when its config files change.** If a file or the `~/.config/archype/hyprland` link
  is missing at that moment, the reload fails into emergency mode (no keybindings) until the next
  reload. That's why the installer swaps links with `mv -T` and writes copies via a temp file + rename,
  and why `boot.sh` (which deletes and re-clones) is only for the first install.
- Keybindings and waybar clicks run in the session environment, not a shell. `~/.local/bin` is on the
  session `PATH` only through `~/.config/uwsm/env`.
- **Lua API** (`/usr/share/hypr/stubs/hl.meta.lua` lists it; behaviour checked on 0.57):
  - `hyprctl eval` only prints `ok`. To see values, have the Lua write to a file.
  - A reload throws away the whole Lua state: `hl.on` handlers, runtime binds and workspace rules,
    globals. Nothing piles up, but anything that must survive needs a file.
  - `hl.monitor({ output, disabled = true/false })` works at runtime but applies **asynchronously**
    (`monitor.added`/`removed` follow); re-enabling keeps the mode and scale. `hl.get_monitors()` lists
    enabled monitors only, `{ all = true }` the disabled ones too.
  - `monitor:set_workspace(id)` switches that monitor without moving focus and fires no
    `workspace.active` (that event is only for the focused monitor).
  - `hl.dsp.window.move({ workspace, window, follow = false })` takes a window object or
    `"address:0x…"`. A workspace that doesn't exist yet opens on the **focused** monitor.
  - `hl.workspace_rule()` works at runtime; the newest rule for a workspace wins, `rule:set_enabled(false)`
    drops it (and an empty persistent workspace with it).
  - `hl.bind()` takes a Lua function; the lid is `switch:on:Lid Switch` / `switch:off:Lid Switch`.
  - `hl.dispatch()` returns `{ ok, error, code }` instead of raising.
  - `hyprctl output create headless <name>` / `hyprctl output remove <name>` fakes a second screen for
    testing hotplug.
- waybar's workspaces module only draws window icons (`workspace-taskbar`) when `format` contains
  `{windows}`. A module instance name becomes a CSS class (`hyprland/workspaces#minimized` gets
  `.minimized`), and since 0.16 so does each workspace's name (`special:hidden` gets `.hidden`), so
  never style a bare `.hidden`. With `ignore-workspaces`, windows opened after waybar
  started never show up when moved to a shown special workspace (waybar 0.15 compares
  `special:hidden` with `hidden`; still in 0.16), so the hidden-windows module hides the other
  workspaces with CSS. Select them with `#workspaces.minimized > button`: since 0.16 each window icon
  is a button too, and a plain descendant selector hides the hidden windows as well.
- waybar can lose its connection to Hyprland's event socket and never reconnects: workspaces stop
  updating. `archype-restart-app waybar` fixes it (`SUPER + CTRL + B` only hides/shows the same bar).
- Killing waybar abruptly can leave a blank "ghost" layer on top (`hyprctl layers` shows `pid: -1`).
  Seen only during testing; a reboot clears it.
- QEMU's `screendump` doesn't work with the GL display ("no surface"); take screenshots with `grim`
  inside the session.

## Installer and sudo

- With `curl ... | bash`, stdin is the script itself: a child that reads stdin eats the rest of
  `boot.sh`. `boot.sh` runs `install.sh </dev/tty`.
- gum's TUI crashes when its output goes into a pipe (`install.sh` tees everything into
  `~/.local/log/archype/install_<date>.log`, on every run; `boot.sh` adds no log of its own). Avoid
  interactive TUIs in the installer; better yet, don't ask anything during install.
- **makepkg installs with `sudo -k`**, which ignores cached credentials. yay is bootstrapped with
  `makepkg -s` + our own `sudo pacman -U`.
- A background loop's `sleep` keeps the stdout pipe open after the script exits, so `tee` waits for it.
  The sudo keepalive loop sends its output to `/dev/null`.
- sudo's timestamp is per terminal: unattended runs over ssh need a forced pty (`ssh -tt`).
- `/boot` (the EFI partition from archinstall) is root-only; check files there with `sudo test -f`.
- `pacman -Sy` followed by `pacman -S` is a partial upgrade; always `pacman -Syu --needed`.
- `powerprofilesctl` needs `python-gobject` (only an optional dependency of power-profiles-daemon).
  Switching profiles over ssh fails (polkit only allows the active seat session).
- With `pipefail`, `cmd | grep -q` can fail although it matched: grep exits at the first match and
  `cmd` dies of SIGPIPE if it writes more afterwards (`virsh pool-info` writes line by line). Save
  the output first and grep that (`out=$(cmd); grep -q ... <<<"$out"`).
- `xargs` treats quotes as special even in comments, so an apostrophe in a package file comment broke
  the package list parsing (now `sed`/`awk`).

## Apps

- **Brave colors** come from the managed policy `/etc/brave/policies/managed/color.json` with `BrowserThemeColor` (root-only, so it's written by the installer). Brave ignores `BrowserColorScheme`. A blue seed turns the frame light; black gives a dark frame.
- **Brave settings**: anything with a policy goes in `/etc/brave/policies/managed/archype.json` (locked in Brave's settings); the rest is written into `Default/Preferences` by `archype-brave-prefs`. Brave rewrites that file on exit, so the script stops a running Brave first (SIGTERM, a clean exit) and reopens it with `--restore-last-session` (without it the tabs are lost unless "Continue where you left off" is set). `hl.dsp.exec_cmd(cmd, { workspace = "2 silent" })` rules work through `uwsm app`. Chromium drops prefs that equal the default, so a pref missing from the file isn't proof it was never changed. A `Preferences` holding only those keys, written before Brave's first start, is kept. brave://flags entries become `--disable-features=` / `--enable-features=` in `brave-flags.conf` (feature names: `strings /opt/brave-bin/brave | grep kBrave`, minus the `k`); Chromium only uses the last `--disable-features` on the command line. Containers are `brave.containers.list` in `Preferences` (`id` keys their cookies, `icon` is the `Icon` enum, `background_color` a signed ARGB int); the icon names and the color palette are in the settings page JS inside `/opt/brave-bin/resources.pak` (brotli-compressed entries).
- vicinae: config is `~/.config/vicinae/settings.json`; themes are TOML in
  `~/.local/share/vicinae/themes/` (id = file name); the first-start screen is skipped by writing
  `~/.local/state/vicinae/onboarding.json` with `{"version":1}`. Without `=`, the calculator only runs
  when nothing else matches. A running vicinae only watches extension folders that existed when it
  started (`/usr/share/vicinae/extensions/` appears with the first extension package), so the
  hyprland unit (re)starts it with `vicinae server --replace` when the installer runs inside Hyprland.
- foot keeps `TERM=foot` (its terminfo comes with ncurses) for the full feature set locally. Servers
  often lack that entry ("unknown terminal type", broken `clear`/vim/htop), so the `ssh` alias in
  `essentials.zsh` sends `xterm-256color`. To give a host foot's entry:
  `infocmp -x foot | command ssh host -- tic -x -`.
- foot themes use `[colors-dark]` / `[colors-light]` (foot 1.28); light themes set
  `initial-color-theme=light`. `foot -C -c <file>` checks a config.
- **Default apps** come from `/etc/xdg/mimeapps.list` (shipped by the hyprland unit); the user's
  `~/.config/mimeapps.list` wins over it. `XDG_UTILS_DEBUG_LEVEL=3 xdg-mime query default <type>`
  shows the lookup.
- On Hyprland, xdg-open runs in "generic" mode and **ignores `Terminal=true`**: nvim or yazi opened
  from a launcher, Brave or a script starts with no terminal and fails silently. That's why text and
  folders open through `archype-nvim.desktop`/`archype-yazi.desktop`, which call
  `xdg-terminal-exec`.
- xdg-open (generic mode) and yazi get the file type from `file`, by content only. Types `file`
  doesn't name, like e-signed PKCS#7 files (often named .pdf), get a rule in `~/.magic` (hyprland
  unit). Installing `perl-file-mimeinfo` would switch xdg-mime to extension-first detection, which
  sends signed `.pdf` files to zathura.
- When no app opens a file (no default, or it exits with an error), xdg-open's generic mode tries
  `$BROWSER`, then a hard-coded list starting `x-www-browser:firefox:...`. The hyprland unit's
  `x-www-browser` notifies with the mime type, then opens it in the default browser instead.
- xdg-mime and gio skip a default whose `Exec` program isn't installed and fall back to another app.
- foot has three `TerminalEmulator` entries (foot, footclient, foot-server). Without
  `/etc/xdg/xdg-terminals.list` naming `foot.desktop`, xdg-terminal-exec could pick one that needs a
  foot server. vicinae reads the same list for terminal apps.
- `libmupdf` needs a `tesseract-data-*` package; with `--noconfirm` pacman takes the first one
  (Afrikaans) unless `tesseract-data-eng` is in the same install.
- With only Archype's fonts there were no emoji or general-purpose fonts; `noto-fonts` and
  `noto-fonts-emoji` fix web pages.

## archinstall 4.4 (config files in `test/`)

- The sample config in archinstall's repo is outdated; the source (`archinstall/lib/args.py`,
  `models/*.py`) is the reference.
- Partition sizes need `sector_size` as an object (`{"value": 512, "unit": "B"}`), and `dev_path` must
  be present (`null`). There's no `Percent` unit.
- Encryption: `disk_config.disk_encryption = {"encryption_type": "luks", "partitions": ["<obj_id>"]}`
  plus a top-level `encryption_password`.
- archinstall uses the busybox `encrypt` hook; Plymouth must come before it (Archype puts it right
  after `base udev`).
- OVMF tries network boot before the disk unless the disk has a `bootindex`.

## Windows VM (`vm` unit)

- `virt-install` registers a libvirt storage pool for every folder holding a disk or ISO it's given,
  even with `--dry-run` (a dry run once left a pool pointing into `~/Downloads`).
- libvirt can't rename volumes or commit an overlay offline: `archype-vm golden` uses `sudo mv` and
  `sudo qemu-img commit`. Creating and deleting volumes goes through the pool, no sudo.
- `--osinfo win11` adds the Hyper-V enlightenments but not the QEMU guest agent channel; it's added
  explicitly.
- Windows Setup stops at its language screen unless the answer file's `UILanguage` is a language the
  ISO has (`sources/lang.ini`; "English International" ISOs are `en-GB`).
- In PowerShell transcripts, `Select-Object -First` shows up as `TerminatingError(): "The pipeline has
  been stopped."` (it stops the upstream pipeline). Harmless, but it looks like a failure.
- `DISM /Set-ReservedStorageState` fails right after setup (0x800f0978, servicing still running);
  a startup task retries it.
- Windows `Scancode Map` doesn't apply to RDP input. FreeRDP's `/kbd:remap:0x15b=0x0,remap:0x15c=0x0`
  keeps the Windows keys from reaching Windows; `-grab-keyboard -grab-mouse` leaves Super to Hyprland.
- RemoteApp (WinApps-style single windows, `xfreerdp3 /app:`) is fragile on Hyprland/XWayland:
  each launch takes over the session (windows blink), some apps freeze the client, and a killed client
  leaves a disconnected session that brings its apps back on the next connection. The full desktop
  over `sdl-freerdp3` (Wayland) works.
- FreeRDP's `/scale` only takes 100/140/180; Windows' DPI is `/scale-desktop:<percent>`.
- `Get-WinEvent` id 1074 names the process behind a shutdown; `wmiprvse.exe` is PowerShell's
  `Stop-Computer`.

## Laptop hardware

- The touchpad (`i2c-PIXA3854:00`, driver `i2c_hid_acpi`) sometimes stays silent after a long s2idle
  (seen 2026-11-12 and 2026-12-02): no interrupts in `/proc/interrupts`, nothing in the kernel log.
  Rebinding the driver fixes it, so the `system` unit installs a systemd-sleep hook
  (`/usr/lib/systemd/system-sleep/archype-touchpad-rebind`) that rebinds every `i2c_hid_acpi` device
  with a touchpad after each resume. Don't reload the module: the FRMW0004/FRMW0005 devices share it.
  `journalctl -b -u systemd-suspend` shows the hook's output.
