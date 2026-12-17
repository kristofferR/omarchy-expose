-- Checks Overview.qml's close-time pointer repick Lua snippet against a model
-- of Hyprland 0.57's follow_mouse, float_switch_override_focus, layer-shell,
-- and hot-corner geometry rules.
--
-- Usage: lua tests/check-pointer-repick.lua

local root = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local overview_file = assert(io.open(root .. "/Overview.qml", "r"))
local overview = overview_file:read("*a")
overview_file:close()

local fn_block = assert(overview:match("    function repickCursorSurface%(grabbing%).-\n    }"),
  "could not extract repickCursorSurface from Overview.qml")

-- Extract the second Hyprland.dispatch(...) string (the grabbing == false path).
local parts = {}
local dispatches = 0
local capturing = false
for line in fn_block:gmatch("[^\n]+") do
  if line:find("Hyprland%.dispatch%(") then
    dispatches = dispatches + 1
    capturing = (dispatches == 2)
  end
  if capturing then
    for chunk in line:gmatch('"([^"]*)"') do
      table.insert(parts, chunk)
    end
    if line:find("%)%s*;%s*$") then capturing = false end
  end
end

local depth = 6
local source = table.concat(parts)
  :gsub("local d = ;", "local d = " .. tostring(depth) .. ";")
-- Notice the JS expression `"local d = " + depth + "; "` splits into two quoted
-- strings `"local d = "` and `"; "`, so substituting `local d = ;` injects `depth`.
assert(source:find("local d = " .. tostring(depth) .. ";", 1, true),
  "could not inject hotCornerDepth into extracted repick snippet:\n" .. source)

local runner = assert(load("return " .. source, "repickCursorSurface"))()
assert(type(runner) == "function", "repickCursorSurface did not compile to a Lua function")

local function run_case(opts)
  local warped = nil
  local cfg = {
    ["input:follow_mouse"] = opts.follow_mouse ~= nil and opts.follow_mouse or 1,
    ["input:float_switch_override_focus"] = opts.float_switch_override_focus ~= nil and opts.float_switch_override_focus or 1,
    ["general:border_size"] = opts.border_size ~= nil and opts.border_size or 2,
    ["general:resize_on_border"] = opts.resize_on_border ~= nil and opts.resize_on_border or false,
    ["general:extend_border_grab_area"] = opts.extend_border_grab_area ~= nil and opts.extend_border_grab_area or 8,
  }
  _G.hl = {
    dsp = {
      cursor = {
        move = function(pos) return pos end,
      },
    },
    dispatch = function(arg) warped = arg end,
    get_cursor_pos = function() return opts.cursor end,
    get_config = function(key) return cfg[key] end,
    get_monitors = function() return opts.monitors or {} end,
    get_layers = function() return opts.layers or {} end,
    get_active_window = function() return opts.active end,
    get_windows = function() return opts.windows or {} end,
  }
  runner()
  return warped ~= nil
end

local function expect(actual, expected, label)
  if actual ~= expected then
    error(label .. ": expected warped=" .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local mon1 = {
  name = "DP-1", x = 0, y = 0, width = 2560, height = 1440, scale = 1, transform = 0,
  active_workspace = { id = 1 },
}
local mon2 = {
  name = "HDMI-A-1", x = 2560, y = 0, width = 1920, height = 1080, scale = 1, transform = 0,
  active_workspace = { id = 2 },
}
local tiled1 = {
  address = "0x1", mapped = true, hidden = false, floating = false, fullscreen = 0, pinned = false,
  at = { x = 10, y = 40 }, size = { x = 1200, y = 1300 }, workspace = { id = 1 },
}
local tiled2 = {
  address = "0x2", mapped = true, hidden = false, floating = false, fullscreen = 0, pinned = false,
  at = { x = 1220, y = 40 }, size = { x = 1200, y = 1300 }, workspace = { id = 1 },
}
local float1 = {
  address = "0x3", mapped = true, hidden = false, floating = true, fullscreen = 0, pinned = false,
  at = { x = 1400, y = 200 }, size = { x = 600, y = 500 }, workspace = { id = 1 },
}
local float2 = {
  address = "0x4", mapped = true, hidden = false, floating = true, fullscreen = 0, pinned = false,
  at = { x = 300, y = 200 }, size = { x = 600, y = 500 }, workspace = { id = 1 },
}

-- follow_mouse=1: warp over active window, skip over non-active window.
expect(run_case({
  follow_mouse = 1, cursor = { x = 500, y = 500 },
  monitors = { mon1 }, active = tiled1, windows = { tiled1, tiled2 },
}), true, "follow_mouse=1 over active tiled window")

expect(run_case({
  follow_mouse = 1, cursor = { x = 500, y = 500 },
  monitors = { mon1 }, active = tiled2, windows = { tiled1, tiled2 },
}), false, "follow_mouse=1 over non-active tiled window")

-- follow_mouse=1: active floating window above tiled window allows warp on float.
expect(run_case({
  follow_mouse = 1, cursor = { x = 1500, y = 400 },
  monitors = { mon1 }, active = float1, windows = { tiled2, float1 },
}), true, "follow_mouse=1 over active float covering tiled window")

-- follow_mouse=1: non-active float covering active tiled window blocks warp.
expect(run_case({
  follow_mouse = 1, cursor = { x = 1500, y = 400 },
  monitors = { mon1 }, active = tiled2, windows = { tiled2, float1 },
}), false, "follow_mouse=1 over float covering active tiled window")

-- follow_mouse=1: empty desktop / non-interactive bar allows warp.
expect(run_case({
  follow_mouse = 1, cursor = { x = 500, y = 10 },
  monitors = { mon1 }, active = tiled2, windows = { tiled1, tiled2 },
  layers = { { namespace = "omarchy-bar", mapped = true, monitor = mon1, x = 0, y = 0, w = 2560, h = 26, layer = 2, keyboard_interactivity = 0 } },
}), true, "follow_mouse=1 over non-interactive bar")

-- follow_mouse=0 and 2 with float_switch_override_focus=1: active float + cursor over tiled must skip warp.
for _, fm in ipairs({ 0, 2 }) do
  expect(run_case({
    follow_mouse = fm, float_switch_override_focus = 1, cursor = { x = 500, y = 500 },
    monitors = { mon1 }, active = float1, windows = { tiled1, float1 },
  }), false, "follow_mouse=" .. fm .. " fsof=1 active float cursor over tiled")

  expect(run_case({
    follow_mouse = fm, float_switch_override_focus = 1, cursor = { x = 500, y = 500 },
    monitors = { mon1 }, active = tiled2, windows = { tiled1, tiled2 },
  }), true, "follow_mouse=" .. fm .. " fsof=1 active tiled cursor over tiled")

  expect(run_case({
    follow_mouse = fm, float_switch_override_focus = 0, cursor = { x = 500, y = 500 },
    monitors = { mon1 }, active = float1, windows = { tiled1, float1 },
  }), true, "follow_mouse=" .. fm .. " fsof=0 active float cursor over tiled")

  expect(run_case({
    follow_mouse = fm, float_switch_override_focus = 2, cursor = { x = 500, y = 400 },
    monitors = { mon1 }, active = float1, windows = { tiled1, float1, float2 },
  }), false, "follow_mouse=" .. fm .. " fsof=2 active float cursor over another float")

  expect(run_case({
    follow_mouse = fm, float_switch_override_focus = 1, cursor = { x = 500, y = 400 },
    monitors = { mon1 }, active = float1, windows = { tiled1, float1, float2 },
  }), true, "follow_mouse=" .. fm .. " fsof=1 active float cursor over another float")
end

-- follow_mouse=3 never changes keyboard focus: always warps outside hot corner.
expect(run_case({
  follow_mouse = 3, float_switch_override_focus = 2, cursor = { x = 500, y = 500 },
  monitors = { mon1 }, active = float1, windows = { tiled1, float1 },
}), true, "follow_mouse=3 active float cursor over tiled")

-- Hot-corner L-shaped mask: inside L-strip skips warp; inside bounding box outside L-strip allows warp.
local top_left_corner = {
  namespace = "expose-hot-corner", mapped = true, monitor = mon1,
  x = 0, y = 0, w = 48, h = 48, layer = 3, keyboard_interactivity = 0,
}
expect(run_case({
  follow_mouse = 1, cursor = { x = 3, y = 20 },
  monitors = { mon1 }, active = tiled1, windows = { tiled1 },
  layers = { top_left_corner },
}), false, "hot-corner vertical L-strip blocks warp")

expect(run_case({
  follow_mouse = 1, cursor = { x = 20, y = 20 },
  monitors = { mon1 }, active = tiled1, windows = { tiled1 },
  layers = { top_left_corner },
}), true, "inside hot-corner bounding box outside L-strip still warps")

-- resize_on_border expands floating window hitboxes by border_size + extend_border_grab_area.
-- Cursor 6 px left of float1 (x=1394, inside active tiled2) must skip warp when resize_on_border is enabled.
expect(run_case({
  follow_mouse = 1, resize_on_border = true, border_size = 2, extend_border_grab_area = 8,
  cursor = { x = 1394, y = 400 },
  monitors = { mon1 }, active = tiled2, windows = { tiled2, float1 },
}), false, "follow_mouse=1 resize_on_border skips warp 6px outside float")

expect(run_case({
  follow_mouse = 2, float_switch_override_focus = 1, resize_on_border = true, border_size = 2, extend_border_grab_area = 8,
  cursor = { x = 1394, y = 400 },
  monitors = { mon1 }, active = tiled2, windows = { tiled2, float1 },
}), false, "follow_mouse=2 fsof=1 resize_on_border skips warp 6px outside float")

expect(run_case({
  follow_mouse = 1, resize_on_border = false, border_size = 2, extend_border_grab_area = 8,
  cursor = { x = 1394, y = 400 },
  monitors = { mon1 }, active = tiled2, windows = { tiled2, float1 },
}), true, "follow_mouse=1 resize_on_border=false allows warp 6px outside float")

-- Multi-monitor hot corner: Hyprland exposes layer geometry in desktop coordinates.
local mon2_top_right = {
  namespace = "expose-hot-corner", mapped = true, monitor = mon2,
  x = 2560 + 1872, y = 0, w = 48, h = 48, layer = 3, keyboard_interactivity = 0,
}
expect(run_case({
  follow_mouse = 3, cursor = { x = 2560 + 1916, y = 20 },
  monitors = { mon1, mon2 }, active = tiled1, windows = { tiled1 },
  layers = { mon2_top_right },
}), false, "secondary monitor top-right hot-corner L-strip blocks warp")

expect(run_case({
  follow_mouse = 3, cursor = { x = 2560 + 1880, y = 20 },
  monitors = { mon1, mon2 }, active = tiled1, windows = { tiled1 },
  layers = { mon2_top_right },
}), true, "secondary monitor inside corner box outside L-strip still warps")

-- Interactive top/overlay layer (desktop coordinates, including on offset secondary monitor) blocks warp unless follow_mouse=3.
local launcher = {
  namespace = "walker", mapped = true, monitor = mon2,
  x = 2560 + 400, y = 400, w = 400, h = 400, layer = 3, keyboard_interactivity = 2,
}
expect(run_case({
  follow_mouse = 1, cursor = { x = 2560 + 500, y = 500 },
  monitors = { mon1, mon2 }, active = tiled1, windows = { tiled1 },
  layers = { launcher },
}), false, "interactive overlay layer on secondary monitor blocks warp under follow_mouse=1")

expect(run_case({
  follow_mouse = 3, cursor = { x = 2560 + 500, y = 500 },
  monitors = { mon1, mon2 }, active = tiled1, windows = { tiled1 },
  layers = { launcher },
}), true, "interactive overlay layer on secondary monitor still warps under follow_mouse=3")

print("pointer repick: all checks passed")
