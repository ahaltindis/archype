-- Workspaces span every screen. Workspace N is Hyprland workspace N on the first screen, 10 + N on the
-- second, and so on; switching changes every screen. When a screen goes away (lid closed, unplugged),
-- its windows move to the same workspace on the screens that are left. Design: docs/workspaces.md

local PER_SCREEN = 10
local PERSISTENT = 5 -- shown in the top bar even when empty

local function is_internal(monitor)
  local name = monitor.name
  return name:match("^eDP") ~= nil or name:match("^LVDS") ~= nil or name:match("^DSI") ~= nil
end

local function lid_closed()
  local states = io.popen("cat /proc/acpi/button/lid/*/state 2>/dev/null")
  if not states then
    return false
  end
  local closed = states:read("a"):match("closed") ~= nil
  states:close()
  return closed
end

local function is_numbered(workspace)
  return workspace and not workspace.special and workspace.id and workspace.id > 0
end

-- Workspace 13 is in group 3
local function group(id)
  return (id - 1) % PER_SCREEN + 1
end

-- Enabled monitors in slot order: the laptop panel first, then in the order they were connected
local function screens()
  local list = {}
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.enabled and not monitor.is_mirror then
      table.insert(list, monitor)
    end
  end
  table.sort(list, function(a, b)
    if is_internal(a) ~= is_internal(b) then
      return is_internal(a)
    end
    return a.id < b.id
  end)
  return list
end

local function slot_of(target, list)
  for slot, monitor in ipairs(list or screens()) do
    if target and monitor.name == target.name then
      return slot - 1
    end
  end
  return 0
end

local function focused_slot()
  return slot_of(hl.get_active_monitor())
end

local arranging = false

-- Show the focused screen's group on every screen
local function sync()
  local active = hl.get_active_workspace()
  if arranging or not is_numbered(active) then
    return
  end
  for slot, monitor in ipairs(screens()) do
    local id = (slot - 1) * PER_SCREEN + group(active.id)
    if not monitor.active_workspace or monitor.active_workspace.id ~= id then
      monitor:set_workspace(tostring(id))
    end
  end
end

local rules = {}
local rules_layout
local panel_request
local pending
local arrange

-- Arrange once things settle: monitor changes come as several events and apply asynchronously
local function schedule()
  if not pending then
    pending = hl.timer(function()
      pending = nil
      arrange()
    end, { timeout = 100, type = "oneshot" })
  end
end

-- Bring screens, workspaces and windows in line with the current monitors and lid. Safe to run any time.
arrange = function()
  -- Laptop panel: off while the lid is closed and another screen is on. Monitor changes apply
  -- asynchronously; the monitor event arranges again (the timer is a fallback).
  local panel, others = nil, 0
  for _, monitor in ipairs(hl.get_monitors({ all = true })) do
    if is_internal(monitor) then
      panel = panel or monitor
    elseif monitor.enabled then
      others = others + 1
    end
  end
  if panel then
    local want = not (others > 0 and lid_closed())
    if want ~= panel.enabled then
      if panel_request ~= want then
        panel_request = want
        hl.monitor({ output = panel.name, disabled = not want })
        hl.timer(function()
          panel_request = nil
          schedule()
        end, { timeout = 2000, type = "oneshot" })
      end
      return
    end
  end

  arranging = true
  local list = screens()
  local slots, layout = {}, {}
  for slot, monitor in ipairs(list) do
    slots[monitor.name] = slot - 1
    table.insert(layout, monitor.name)
  end

  -- Each screen's workspaces open on it; its first ones stay in the top bar
  layout = table.concat(layout, " ")
  if layout ~= rules_layout then
    for _, rule in ipairs(rules) do
      rule:set_enabled(false)
    end
    rules = {}
    for slot, monitor in ipairs(list) do
      for n = 1, PER_SCREEN do
        table.insert(rules, hl.workspace_rule({
          workspace = tostring((slot - 1) * PER_SCREEN + n),
          monitor = monitor.name,
          persistent = n <= PERSISTENT,
        }))
      end
    end
    rules_layout = layout
  end

  -- Windows join their group on the screen they're on; a window on a screen that's gone goes to the first
  for _, window in ipairs(hl.get_windows()) do
    local workspace = window.workspace
    if is_numbered(workspace) then
      local slot = (workspace.monitor and slots[workspace.monitor.name]) or 0
      local target = slot * PER_SCREEN + group(workspace.id)
      if target ~= workspace.id then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(target), window = window, follow = false }))
      end
    end
  end

  -- Then workspaces to their screen (a window moved to a new workspace opens it on the focused screen)
  for _, workspace in ipairs(hl.get_workspaces()) do
    if is_numbered(workspace) then
      local monitor = list[(workspace.id - 1) // PER_SCREEN + 1]
      if monitor and workspace.monitor and workspace.monitor.name ~= monitor.name then
        hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(workspace.id), monitor = monitor.name }))
      end
    end
  end

  arranging = false
  sync()
end

-- Next or previous group that's open on any screen
local function cycle(step)
  local active = hl.get_active_workspace()
  if not is_numbered(active) then
    return
  end
  local open = {}
  for _, workspace in ipairs(hl.get_workspaces()) do
    if is_numbered(workspace) then
      open[group(workspace.id)] = true
    end
  end
  for i = 1, PER_SCREEN - 1 do
    local target = (group(active.id) - 1 + step * i) % PER_SCREEN + 1
    if open[target] then
      hl.dispatch(hl.dsp.focus({ workspace = tostring(focused_slot() * PER_SCREEN + target) }))
      sync()
      return
    end
  end
end

-- The active window to the next screen, keeping its workspace; nothing with one screen
local function move_to_next_screen()
  local window = hl.get_active_window()
  local list = screens()
  if #list < 2 or not window or not is_numbered(window.workspace) then
    return
  end
  local slot = (slot_of(window.workspace.monitor, list) + 1) % #list
  local target = slot * PER_SCREEN + group(window.workspace.id)
  hl.dispatch(hl.dsp.window.move({ workspace = tostring(target), window = window }))
  sync()
end

for _, event in ipairs({ "hyprland.start", "config.reloaded", "monitor.added", "monitor.removed" }) do
  hl.on(event, schedule)
end
-- A switch on the focused screen, from a binding, a top bar click or anything else
hl.on("workspace.active", sync)

local function bind(keys, description, fn, options)
  local opts = options or {}
  opts.description = description
  hl.bind(keys, fn, opts)
end

bind("switch:on:Lid Switch", "Lid closed: move to the other screens", schedule, { locked = true })
bind("switch:off:Lid Switch", "Lid opened: turn the laptop screen on", schedule, { locked = true })

-- SUPER + [1-0] to switch, SUPER + SHIFT + [1-0] to move the window there
for n = 1, PER_SCREEN do
  local key = "code:" .. (n + 9)
  bind("SUPER + " .. key, "Switch to workspace " .. n, function()
    hl.dispatch(hl.dsp.focus({ workspace = tostring(focused_slot() * PER_SCREEN + n) }))
    sync()
  end)
  bind("SUPER + SHIFT + " .. key, "Move window to workspace " .. n, function()
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(focused_slot() * PER_SCREEN + n) }))
    sync()
  end)
end

bind("SUPER + SHIFT + O", "Move window to the other screen", move_to_next_screen)

bind("SUPER + TAB", "Next workspace", function() cycle(1) end)
bind("SUPER + SHIFT + TAB", "Previous workspace", function() cycle(-1) end)
bind("SUPER + mouse_up", "Scroll active workspace forward", function() cycle(1) end)
bind("SUPER + mouse_down", "Scroll active workspace backward", function() cycle(-1) end)

-- And once now, for a config loaded after those events
schedule()
