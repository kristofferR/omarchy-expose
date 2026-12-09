-- Checks workspace-gesture.lua and trackpad-gestures.lua against a model of
-- Hyprland's gesture table and the installed Omarchy's default gestures. The
-- model follows Hyprland 0.57 (TrackpadGestures.cpp): a swipe runs the first
-- gesture that matches it, a new gesture is refused when an earlier one on its
-- axis shadows it, and removing a gesture that is not there is an error.
--
-- Usage: lua tests/check-gestures.lua [omarchy-dir]

local root = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local omarchy_gestures = (arg[1] or "/usr/share/omarchy") .. "/default/hypr/gestures.lua"
local namespace = "expose-window-overview"
local axis_of = { left = "horizontal", right = "horizontal", up = "vertical", down = "vertical", pinchin = "pinch", pinchout = "pinch" }

local function hyprland(open_layers)
  local state = { gestures = {}, errors = {}, dispatched = {}, handlers = {}, layers = open_layers or 0 }
  local hl = { dsp = { window = {} } }

  function hl.dsp.focus(target) return "focus " .. tostring(target.workspace) end
  function hl.dsp.window.move(target) return "move " .. tostring(target.workspace) end
  function hl.dsp.global(name) return "global " .. name end
  function hl.dsp.event(name) return "event " .. name end
  function hl.dispatch(what) table.insert(state.dispatched, what) end

  function hl.get_layers()
    local layers = {}
    for index = 1, state.layers do layers[index] = { namespace = namespace } end
    return layers
  end

  function hl.on(event, handler)
    state.handlers[event] = state.handlers[event] or {}
    table.insert(state.handlers[event], handler)
  end

  function hl.gesture(spec)
    local scale = spec.scale or 1
    local name = spec.fingers .. " fingers " .. spec.direction
    if spec.action == "unset" then
      for index, gesture in ipairs(state.gestures) do
        if gesture.fingers == spec.fingers and gesture.direction == spec.direction and gesture.scale == scale then
          table.remove(state.gestures, index)
          return
        end
      end
      table.insert(state.errors, "removed a gesture that is not there: " .. name)
      return
    end

    local axis = axis_of[spec.direction] or spec.direction
    for _, gesture in ipairs(state.gestures) do
      if gesture.fingers == spec.fingers and (gesture.direction == axis or gesture.direction == spec.direction) then
        table.insert(state.errors, "shadowed by an earlier gesture: " .. name)
        return
      end
    end
    table.insert(state.gestures, { fingers = spec.fingers, direction = spec.direction, scale = scale, action = spec.action })
  end

  -- What a swipe does: a built-in action's name, what a function or a start
  -- callback dispatched, "nothing" when it dispatched nothing, or "unmatched".
  function state.swipe(fingers, direction)
    state.dispatched = {}
    for _, gesture in ipairs(state.gestures) do
      if gesture.fingers == fingers and (gesture.direction == direction or gesture.direction == axis_of[direction]) then
        local action = gesture.action
        if type(action) == "table" then action = action.start end
        if type(action) ~= "function" then return action end
        action()
        return state.dispatched[1] or "nothing"
      end
    end
    return "unmatched"
  end

  function state.expose(event)
    state.layers = state.layers + (event == "opened" and 1 or -1)
    for _, handler in ipairs(state.handlers["layer." .. event] or {}) do handler({ namespace = namespace }) end
  end

  state.hl = hl
  return state
end

local function expect(actual, expected, what)
  if actual ~= expected then
    error(what .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

-- Loads the helper as input.lua would, after Omarchy's gestures when the
-- scenario has them. `check` gets the model and what Omarchy's own three-finger
-- swipes did before the helper loaded.
local function scenario(with_omarchy, options, check, open_layers)
  local state = hyprland(open_layers)
  local omarchy = {}
  _G.hl = state.hl
  package.loaded["default.hypr.gestures"] = nil
  if with_omarchy then
    dofile(omarchy_gestures)
    package.loaded["default.hypr.gestures"] = true
    omarchy.left, omarchy.right = state.swipe(3, "left"), state.swipe(3, "right")
    omarchy.move = state.swipe(4, "left")
  end

  dofile(root .. "/workspace-gesture.lua")(options)
  check(state, omarchy)
  expect(table.concat(state.errors, "; "), "", "config errors")
end

-- Runs trackpad-gestures.lua as the trackpad-gestures helper does, through
-- hyprctl eval after the config loaded: Exposé's own gesture is removed first,
-- then registered ("on") or only checked ("probe"). Hyprland reports a refusal
-- only to hyprctl, so it is not a config error. Returns what the helper prints.
local function gesture(state, slot, fingers, direction, mode)
  local helper = dofile(root .. "/trackpad-gestures.lua")
  local before = #state.errors
  helper(slot, fingers, direction, "off")
  while #state.errors > before do table.remove(state.errors) end
  helper(slot, fingers, direction, mode)
  local refused = #state.errors > before
  while #state.errors > before do table.remove(state.errors) end
  if refused then return "taken" end
  return mode == "probe" and "free" or "on"
end

local function event(slot) return "event expose.window-overview:gesture:" .. slot end

-- A whole gesture through Exposé's callbacks, as Hyprland runs them: start
-- with the first movement, one update per movement after it, then finish.
-- Returns every event it sent.
local function follow(state, fingers, direction, moves, cancelled)
  for _, gesture in ipairs(state.gestures) do
    if gesture.fingers == fingers and gesture.direction == direction and type(gesture.action) == "table" then
      state.dispatched = {}
      for index, move in ipairs(moves) do move.time_ms = 1000 + index end
      gesture.action.start(moves[1])
      for index = 2, #moves do
        if gesture.action.update then gesture.action.update(moves[index]) end
      end
      if gesture.action.finish then gesture.action.finish({ cancelled = cancelled, time_ms = 2000 }) end
      return table.concat(state.dispatched, " | ")
    end
  end
  return "unmatched"
end

-- Exposé's gestures report how far the fingers travelled their way, so the
-- overview can follow them, when, and whether the gesture was cancelled.
scenario(false, nil, function(state)
  expect(gesture(state, "3-up", 3, "up", "follow"), "on", "swipe up registered to follow")
  expect(gesture(state, "3-spread", 3, "pinchin", "follow"), "on", "spread registered to follow")
  expect(gesture(state, "4-up", 4, "up", "on"), "on", "swipe up registered")
  local prefix = "event expose.window-overview:gesture"
  expect(follow(state, 3, "up", { { delta = { x = 0, y = -10 } }, { delta = { x = 2, y = -30 } }, { delta = { x = 0, y = 15 } } }, false),
    table.concat({ prefix .. ":3-up", prefix .. "-update:3-up:10.0:1001", prefix .. "-update:3-up:40.0:1002",
      prefix .. "-update:3-up:25.0:1003", prefix .. "-end:3-up:0:2000" }, " | "), "a swipe up and partly back")
  expect(follow(state, 3, "up", { { delta = { x = 0, y = -5 } } }, true),
    table.concat({ prefix .. ":3-up", prefix .. "-update:3-up:5.0:1001", prefix .. "-end:3-up:1:2000" }, " | "),
    "a new swipe starts from nothing, and a cancelled one says so")
  expect(follow(state, 3, "pinchin", { { scale = 1.1 }, { scale = 1.25 } }, false),
    table.concat({ prefix .. ":3-spread", prefix .. "-update:3-spread:40.0:1001", prefix .. "-update:3-spread:100.0:1002",
      prefix .. "-end:3-spread:0:2000" }, " | "), "a spread measures from where it began")
  expect(follow(state, 4, "up", { { delta = { x = 0, y = -10 } }, { delta = { x = 0, y = -30 } } }, false),
    prefix .. ":4-up", "a gesture that does not follow sends no updates")
end)

local function check_hyprland_swipe(state, fingers)
  expect(state.swipe(fingers, "left"), "workspace", "swipe with Exposé closed")
  state.expose("opened")
  expect(state.swipe(fingers, "left"), "nothing", "swipe with Exposé open")
  expect(state.swipe(fingers, "right"), "nothing", "swipe with Exposé open")
  state.expose("closed")
  expect(state.swipe(fingers, "right"), "workspace", "swipe after Exposé closed")
end

-- Without Omarchy's gestures: Hyprland's swipe, as chosen or on three fingers.
scenario(false, { fingers = 4, scale = 0.5 }, function(state) check_hyprland_swipe(state, 4) end)
scenario(false, nil, function(state) check_hyprland_swipe(state, 3) end)

-- A config reload while Exposé is open starts paused.
scenario(false, nil, function(state)
  expect(state.swipe(3, "left"), "nothing", "swipe when loaded with Exposé open")
  state.expose("closed")
  expect(state.swipe(3, "left"), "workspace", "swipe after Exposé closed")
end, 1)

-- Exposé's gestures beside Hyprland's workspace swipe on the same fingers. They
-- keep firing while Exposé is open, so the same gesture closes it.
scenario(false, { fingers = 4, scale = 0.5 }, function(state)
  expect(gesture(state, "4-up", 4, "up", "on"), "on", "swipe up registered")
  expect(gesture(state, "4-pinch", 4, "pinchout", "on"), "on", "pinch registered")
  expect(state.swipe(4, "up"), event("4-up"), "swipe up with Exposé closed")
  expect(state.swipe(4, "pinchout"), event("4-pinch"), "pinch")
  expect(state.swipe(4, "left"), "workspace", "workspace swipe beside them")
  state.expose("opened")
  expect(state.swipe(4, "up"), event("4-up"), "swipe up with Exposé open")
  expect(state.swipe(4, "left"), "nothing", "workspace swipe with Exposé open")
  state.expose("closed")
  expect(gesture(state, "4-up", 4, "up", "on"), "on", "registering again replaces Exposé's own")
  expect(gesture(state, "4-up", 4, "up", "probe"), "free", "a gesture without an action is removed")
  expect(state.swipe(4, "up"), "unmatched", "swipe up after removal")
  expect(state.swipe(4, "right"), "workspace", "workspace swipe after removal")
end)

-- A gesture of the user's own wins and is reported as taken, and Exposé's
-- removal leaves it alone.
scenario(false, nil, function(state)
  state.hl.gesture({ fingers = 4, direction = "up", action = "fullscreen" })
  state.hl.gesture({ fingers = 3, direction = "pinch", action = "fullscreen" })
  expect(gesture(state, "4-up", 4, "up", "on"), "taken", "the user's swipe up refuses Exposé's")
  expect(gesture(state, "4-up", 4, "up", "probe"), "taken", "a probe finds the user's swipe up")
  expect(gesture(state, "3-spread", 3, "pinchin", "probe"), "taken", "the user's pinch covers spread")
  expect(state.swipe(4, "up"), "fullscreen", "the user's swipe up")
  expect(gesture(state, "4-down", 4, "down", "probe"), "free", "swipe down is free")
  expect(state.swipe(4, "down"), "unmatched", "a probe leaves nothing behind")
end)

local file = io.open(omarchy_gestures)
if not file then
  print("gesture check: no " .. omarchy_gestures .. ", so only the checks without Omarchy's gestures ran")
  return
end
file:close()

-- Omarchy's own swipe keeps doing what Omarchy defined, except behind Exposé.
scenario(true, nil, function(state, omarchy)
  expect(state.swipe(3, "left"), omarchy.left, "Omarchy's swipe left")
  expect(state.swipe(3, "right"), omarchy.right, "Omarchy's swipe right")
  state.expose("opened")
  expect(state.swipe(3, "left"), "nothing", "Omarchy's swipe with Exposé open")
  expect(state.swipe(3, "right"), "nothing", "Omarchy's swipe with Exposé open")
  state.expose("closed")
  expect(state.swipe(3, "left"), omarchy.left, "Omarchy's swipe after Exposé closed")
  expect(state.swipe(4, "left"), omarchy.move, "Omarchy's four-finger swipe")
end)

-- Hyprland's swipe on four fingers takes over Omarchy's window move there, and
-- Omarchy's three-finger swipe is paused along with it.
scenario(true, { fingers = 4, scale = 0.5 }, function(state, omarchy)
  expect(state.swipe(3, "left"), omarchy.left, "Omarchy's swipe left")
  check_hyprland_swipe(state, 4)
  state.expose("opened")
  expect(state.swipe(3, "left"), "nothing", "Omarchy's swipe with Exposé open")
end)

-- Omarchy leaves four-finger swipe up and every pinch free; its own swipes are
-- taken, and keep doing what Omarchy defined.
scenario(true, nil, function(state, omarchy)
  expect(gesture(state, "4-up", 4, "up", "on"), "on", "swipe up beside Omarchy's gestures")
  expect(gesture(state, "4-pinch", 4, "pinchout", "on"), "on", "pinch beside Omarchy's gestures")
  expect(gesture(state, "4-down", 4, "down", "on"), "taken", "Omarchy's four-finger swipe down")
  expect(gesture(state, "3-up", 3, "up", "probe"), "taken", "Omarchy's three-finger swipe up")
  expect(state.swipe(4, "up"), event("4-up"), "swipe up")
  expect(state.swipe(4, "down"), "fullscreen", "Omarchy's four-finger swipe down")
  expect(state.swipe(4, "left"), omarchy.move, "Omarchy's four-finger swipe")
end)

-- On three fingers it replaces Omarchy's swipe, leaving four fingers alone.
scenario(true, { fingers = 3 }, function(state, omarchy)
  check_hyprland_swipe(state, 3)
  expect(state.swipe(4, "left"), omarchy.move, "Omarchy's four-finger swipe")
end)

print("gesture check: all checks passed")
