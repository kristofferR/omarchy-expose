-- Checks omarchy-gestures.lua and trackpad-gestures.lua against a model of
-- Hyprland's gesture table and the installed Omarchy's default gestures. The
-- model follows Hyprland 0.57 (TrackpadGestures.cpp): a swipe runs the first
-- gesture that matches it, a new gesture is refused when an earlier one on its
-- axis shadows it, and removing a gesture that is not there is an error.
--
-- Usage: lua tests/check-gestures.lua [omarchy-dir]

local root = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local omarchy_dir = arg[1] or "/usr/share/omarchy"
local omarchy_gestures = omarchy_dir .. "/default/hypr/gestures.lua"
local namespace = "expose-window-overview"
local surface_namespace = "expose-window-overview-surface"
local axis_of = { left = "horizontal", right = "horizontal", up = "vertical", down = "vertical", pinchin = "pinch", pinchout = "pinch" }
-- omarchy-gestures.lua finds Omarchy's file as Hyprland's Lua would.
package.path = omarchy_dir .. "/?.lua;" .. package.path

local function hyprland(open_layers, open_surfaces)
  local state = {
    gestures = {}, errors = {}, dispatched = {}, handlers = {},
    layers = open_layers or 0, surfaces = open_surfaces or 0,
    config = { ["gestures:workspace_swipe_invert"] = true },
  }
  local hl = { dsp = { window = {} } }

  function hl.get_config(key) return state.config[key] end

  function hl.dsp.focus(target) return "focus " .. tostring(target.workspace) end
  function hl.dsp.window.move(target) return "move " .. tostring(target.workspace) end
  function hl.dsp.global(name) return "global " .. name end
  function hl.dsp.event(name) return "event " .. name end
  function hl.dispatch(what) table.insert(state.dispatched, what) end

  function hl.get_layers(filter)
    local layers, wanted = {}, filter and filter.namespace
    if wanted == nil or wanted == namespace then
      for _ = 1, state.layers do table.insert(layers, { namespace = namespace }) end
    end
    if wanted == nil or wanted == surface_namespace then
      for _ = 1, state.surfaces do table.insert(layers, { namespace = surface_namespace }) end
    end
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
    table.insert(state.gestures, { fingers = spec.fingers, direction = spec.direction, scale = scale, action = spec.action,
      workspace_name = spec.workspace_name })
  end

  -- What a swipe does: a built-in action's name, what a function or a start
  -- callback dispatched, "nothing" when it dispatched nothing, or "unmatched".
  -- A cancelled swipe is one libinput takes back, as it does when three-finger
  -- drag turns it into a drag. Hyprland runs a plain function for it all the
  -- same, and tells a finish callback.
  function state.swipe(fingers, direction, cancelled)
    state.dispatched = {}
    for _, gesture in ipairs(state.gestures) do
      if gesture.fingers == fingers and (gesture.direction == direction or gesture.direction == axis_of[direction]) then
        local action = gesture.action
        if type(action) == "table" then
          if action.start then action.start() end
          if action.finish then action.finish({ cancelled = cancelled or false, time_ms = 0 }) end
        elseif type(action) == "function" then
          action()
        else
          return gesture.workspace_name and action .. " " .. gesture.workspace_name or action
        end
        return state.dispatched[1] or "nothing"
      end
    end
    return "unmatched"
  end

  -- Exposé opening and closing as an older helper saw it: the marker layer.
  function state.expose(event)
    state.layers = state.layers + (event == "opened" and 1 or -1)
    for _, handler in ipairs(state.handlers["layer." .. event] or {}) do handler({ namespace = namespace }) end
  end

  -- The overview's surface, mapped ahead of time, which the shell unmaps when
  -- it exits.
  function state.surface(event)
    state.surfaces = state.surfaces + (event == "opened" and 1 or -1)
    for _, handler in ipairs(state.handlers["layer." .. event] or {}) do handler({ namespace = surface_namespace }) end
  end

  state.hl = hl
  return state
end

local function expect(actual, expected, what)
  if actual ~= expected then
    error(what .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

-- One run through hyprctl eval, as the trackpad-gestures helper makes them:
-- Hyprland reports a refusal only to hyprctl, so it is not a config error.
-- Returns "ok", "taken" for a gesture shadowed by an earlier one, or "failed"
-- for anything else, as the removal of a gesture that is not there.
local function evaluated(state, run)
  local before = #state.errors
  local ran, message = pcall(run)
  if not ran then table.insert(state.errors, tostring(message)) end
  local status = "ok"
  while #state.errors > before do
    status = table.remove(state.errors):find("shadowed", 1, true) and "taken" or "failed"
  end
  return status
end

-- IPC transport for check-trackpad-recovery: keep the same compositor model
-- alive while the real shell helper launches separate hyprctl processes.
if arg[1] == "--ipc-model" then
  local directory = assert(arg[2])
  local state, reloads, fault, reload_failed
  local events
  local function emit(name, data)
    if arg[3] ~= "--events" then return end
    events = events or assert(io.open(directory .. "/events", "w"))
    events:write(name .. "|" .. (data or "") .. "\n")
    events:flush()
  end
  local function reset()
    state = hyprland()
    _G.hl = state.hl
    _G.expose_trackpad_gestures, _G.expose_gestures = nil, nil
    _G.__omarchy_expose_set_open = nil
  end
  local function reload()
    if reload_failed then return "compositor unavailable" end
    reloads = reloads + 1
    reset()
    emit("configreloaded")
    return "ok"
  end
  reset()
  reloads = 0
  while true do
    local request = assert(io.open(directory .. "/request", "r"))
    local command, argument = request:read("*l"), request:read("*l")
    request:close()
    local status, message = 0, "ok"
    if command == "test" then
      if argument == "reset" then
        reset()
        reloads, fault, reload_failed = 0, nil, false
      elseif argument == "legacy" then
        state.hl.gesture({ fingers = 4, direction = "up", scale = 0.99,
          action = function() state.hl.dispatch("event expose.window-overview:gesture:4-up") end })
        dofile(root .. "/omarchy-gestures.lua")("begin")
      elseif argument == "user" then
        state.hl.gesture({ fingers = 4, direction = "up", scale = 0.99, action = "fullscreen" })
      elseif argument == "reload-fails" then
        reload_failed = true
      elseif argument == "recover" then
        reload_failed, fault = false, nil
      elseif argument == "snapshot" then
        message = "reloads=" .. reloads .. " up=" .. state.swipe(4, "up") .. " down=" .. state.swipe(4, "down")
      else
        fault = argument
      end
    elseif command == "reload" then
      message = reload()
      if message ~= "ok" then status = 1 end
    elseif command == "--batch" then
      local replies = {}
      for raw in argument:gmatch("[^;]+") do
        local entry = raw:match("^%s*(.-)%s*$")
        if entry == "reload" then
          replies[#replies + 1] = reload()
        else
          local payload = assert(entry:match("^dispatch event (.+)$"), "unexpected batch command")
          emit("custom", payload)
          replies[#replies + 1] = "ok"
        end
      end
      -- hyprctl's batch transport succeeds even if an individual command fails.
      message = table.concat(replies, "\\n")
    elseif command == "eval" then
      local mark = argument:find("'4-down'", 1, true) and argument:find("'mark'", 1, true)
      local fail = mark and fault
      local before = fail == "before" or fail == "always"
      if fail and fail ~= "always" then fault = nil end
      if not before then
        local ok, problem = pcall(function() assert(load(argument))() end)
        if not ok then
          status, message = 1, tostring(problem)
        elseif #state.errors > 0 then
          status, message = 1, table.concat(state.errors, "; ")
          if message:find("shadowed", 1, true) then message = "overshadowed by a previous gesture" end
        end
        state.errors = {}
      end
      if fail then status, message = 1, "lost confirmation response" end
    else
      error("unexpected IPC command: " .. tostring(command))
    end
    local response = assert(io.open(directory .. "/response", "w"))
    response:write(status .. "\t" .. message .. "\n")
    response:close()
  end
end

-- A whole run of the trackpad-gestures helper, phase by phase as the script
-- has them. `slots` are { slot, fingers, direction, mode, take } with the
-- direction "side" for the swipe left and right; `options` has the swipe speed
-- and whether Omarchy's three-finger swipe pauses. Returns what it prints for
-- each slot, and the events the run sent.
local function sync(state, slots, options)
  options = options or {}
  local gestures, omarchy = dofile(root .. "/trackpad-gestures.lua"), dofile(root .. "/omarchy-gestures.lua")
  expect(evaluated(state, function() gestures("", 0, "", "prepare") end), "ok", "ownership ready")
  local function take(fingers, direction)
    if evaluated(state, function() omarchy("take", fingers, direction) end) == "ok" then return true end
    omarchy("untake", fingers, direction)
    return false
  end

  for _, slot in ipairs(slots) do
    local name, fingers, direction = table.unpack(slot)
    if direction ~= "side" then
      expect(evaluated(state, function() gestures(name, fingers, direction, "off") end), "ok", "removing only owned gestures")
    end
  end
  state.dispatched = {}
  expect(evaluated(state, function() omarchy("begin") end), "ok", "putting back what the last run took")
  local sent = table.concat(state.dispatched, " | ")

  local took, took_way = {}, {}
  for _, slot in ipairs(slots) do
    local name, fingers, direction, _, taking = table.unpack(slot)
    if taking and direction == "side" then
      took_way[fingers .. "-left"], took_way[fingers .. "-right"] = take(fingers, "left"), take(fingers, "right")
      took[name] = took_way[fingers .. "-left"] or took_way[fingers .. "-right"]
    elseif taking then
      took[name] = take(fingers, direction)
    end
  end

  local function place(fingers, direction, from, paused, paging)
    local status = evaluated(state, function() omarchy("place", fingers, direction, from, paused, paging) end)
    if status ~= "ok" then omarchy("unplace", fingers, direction) end
    return status
  end

  local printed = {}
  for _, slot in ipairs(slots) do
    local name, fingers, direction, mode = table.unpack(slot)
    local status
    local from = mode:match("^omarchy%-(.+)$")
    if from then
      local paused = options.pause and from == "3-side" or false
      local paging = options.paging and from == "3-side" or false
      status = "ok"
      if direction == "side" then
        for _, way in ipairs({ "left", "right" }) do
          if from ~= name or took_way[fingers .. "-" .. way] then
            local one = place(fingers, way, (from:gsub("side", way)), paused, paging)
            if one == "taken" then status = "taken" elseif one ~= "ok" and status == "ok" then status = one end
          end
        end
      else
        status = place(fingers, direction, from, paused, paging)
      end
      status = status == "ok" and "on" or status
    elseif direction == "side" and mode == "on" then
      status = evaluated(state, function() omarchy("swipe", fingers, options.speed or 1) end)
      if status == "taken" then omarchy("refused", fingers) end
      status = status == "ok" and "on" or status
    else
      local way = direction == "side" and "left" or direction
      status = evaluated(state, function() gestures(name, fingers, way, mode) end)
      if status == "ok" then
        gestures(name, fingers, way, "mark")
        if mode == "probe" then
          expect(evaluated(state, function() gestures(name, fingers, way, "off") end), "ok", "removing successful probe")
        end
      elseif status == "taken" then
        gestures(name, fingers, way, "forget")
      end
      status = status == "ok" and (mode == "probe" and "free" or "on") or status
    end
    printed[name] = status .. (took[name] and " omarchy" or "")
  end
  return printed, sent
end

-- Every slot of the settings grid with nothing chosen: Exposé's defaults on
-- four fingers, and a probe of the rest. `chosen` replaces rows by slot name.
local function slots(chosen)
  local list = {
    { "3-up", 3, "up", "probe" }, { "4-up", 4, "up", "follow" },
    { "3-down", 3, "down", "probe" }, { "4-down", 4, "down", "follow" },
    { "3-side", 3, "side", "probe" }, { "4-side", 4, "side", "probe" },
    { "3-pinch", 3, "pinchout", "probe" }, { "4-pinch", 4, "pinchout", "probe" },
    { "3-spread", 3, "pinchin", "probe" }, { "4-spread", 4, "pinchin", "probe" },
  }
  for index, slot in ipairs(list) do
    local change = (chosen or {})[slot[1]]
    if change then list[index] = { slot[1], slot[2], slot[3], change[1], change[2] } end
  end
  return list
end

-- A Hyprland whose config has loaded, with Omarchy's gestures when the scenario
-- has them. `check` gets the model and what each of Omarchy's swipes did
-- before Exposé touched anything.
local function scenario(with_omarchy, check, open_layers, open_surfaces)
  local state = hyprland(open_layers, open_surfaces)
  local omarchy = {}
  _G.hl = state.hl
  _G.expose_trackpad_gestures = nil
  _G.expose_gestures, _G.expose_legacy_workspace_gesture, _G.__omarchy_expose_set_open = nil, nil, nil
  package.loaded["default.hypr.gestures"] = nil
  if with_omarchy then
    dofile(omarchy_gestures)
    package.loaded["default.hypr.gestures"] = true
    for _, fingers in ipairs({ 3, 4 }) do
      for _, direction in ipairs({ "left", "right", "up", "down" }) do
        omarchy[fingers .. "-" .. direction] = state.swipe(fingers, direction)
      end
    end
  end
  check(state, omarchy)
  expect(table.concat(state.errors, "; "), "", "config errors")
end

-- Runs trackpad-gestures.lua for one gesture as the helper does: Exposé's own
-- is removed first, then registered ("on") or only checked ("probe").
local function gesture(state, slot, fingers, direction, mode)
  local helper = dofile(root .. "/trackpad-gestures.lua")
  expect(evaluated(state, function() helper(slot, fingers, direction, "off") end), "ok", "removing only owned gestures")
  local status = evaluated(state, function() helper(slot, fingers, direction, mode) end)
  if status ~= "ok" then
    if status == "taken" then helper(slot, fingers, direction, "forget") end
    return status
  end
  helper(slot, fingers, direction, "mark")
  if mode == "probe" then
    expect(evaluated(state, function() helper(slot, fingers, direction, "off") end), "ok", "removing successful probe")
  end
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
scenario(false, function(state)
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

local function printed(result)
  local names = {}
  for name in pairs(result) do table.insert(names, name) end
  table.sort(names)
  for index, name in ipairs(names) do names[index] = name .. "=" .. result[name] end
  return table.concat(names, " ")
end

-- Without Omarchy's gestures every slot is free, and Exposé's defaults and the
-- workspace swipe register with nothing to take.
scenario(false, function(state)
  local result, sent = sync(state, slots({ ["4-side"] = { "on", true }, ["3-down"] = { "on", true } }), { speed = 0.5, pause = true })
  expect(printed(result), "3-down=on 3-pinch=free 3-side=free 3-spread=free 3-up=free 4-down=on 4-pinch=free 4-side=on 4-spread=free 4-up=on",
    "what the helper prints")
  expect(sent, "event expose.window-overview:omarchy-gestures:", "Omarchy defines no gestures")
  check_hyprland_swipe(state, 4)
  expect(state.swipe(3, "left"), "unmatched", "nothing to pause on three fingers")
  expect(state.swipe(3, "down"), event("3-down"), "Exposé's swipe down")
  sync(state, slots())
  expect(#state.gestures, 2, "Exposé's two defaults once the choices are undone")
end)

-- Set up while Exposé is open, as after a config reload, the swipe starts
-- paused.
scenario(false, function(state)
  sync(state, slots({ ["3-side"] = { "on", true } }))
  expect(state.swipe(3, "left"), "nothing", "swipe when set up with Exposé open")
  state.expose("closed")
  expect(state.swipe(3, "left"), "workspace", "swipe after Exposé closed")
end, 1)

-- Exposé's gestures beside the workspace swipe on the same fingers. They keep
-- firing while Exposé is open, so the same gesture closes it.
scenario(false, function(state)
  sync(state, slots({ ["4-side"] = { "on", true }, ["4-up"] = { "on" }, ["4-pinch"] = { "on" } }), { speed = 0.5 })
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
-- removal leaves it alone: choosing the gesture in Settings takes only what
-- Omarchy defines.
scenario(false, function(state)
  state.hl.gesture({ fingers = 4, direction = "up", action = "fullscreen" })
  state.hl.gesture({ fingers = 3, direction = "pinch", action = "fullscreen" })
  state.hl.gesture({ fingers = 4, direction = "horizontal", action = "resize" })
  local result = sync(state, slots({ ["4-up"] = { "on", true }, ["4-side"] = { "on", true }, ["3-spread"] = { "on", true } }))
  expect(result["4-up"], "taken", "the user's swipe up refuses Exposé's")
  expect(result["3-spread"], "taken", "the user's pinch covers spread")
  expect(result["4-side"], "taken", "the user's four-finger swipe refuses Exposé's")
  expect(result["4-down"], "on", "swipe down is free")
  expect(state.swipe(4, "up"), "fullscreen", "the user's swipe up")
  expect(state.swipe(4, "left"), "resize", "the user's four-finger swipe")
  sync(state, slots({ ["4-down"] = { "probe" } }))
  expect(state.swipe(4, "left"), "resize", "the user's four-finger swipe after Exposé stops asking")
  expect(state.swipe(4, "down"), "unmatched", "a probe leaves nothing behind")
  expect(#state.gestures, 3, "the user's gestures, and nothing of Exposé's")
end)

-- The line older setups have in input.lua only leaves a note, which the next
-- run passes on with whether Omarchy has gestures.
local function legacy(with_omarchy, options, expected)
  scenario(with_omarchy, function(state)
    dofile(root .. "/workspace-gesture.lua")(options)
    expect(#state.gestures, with_omarchy and 7 or 0, "gestures after the old line")
    local _, sent = sync(state, slots({ ["4-up"] = { "probe" }, ["4-down"] = { "probe" } }))
    expect(sent:match("legacy%-workspace%-gesture:(.*)$"), expected, "what the old line asked for")
  end)
end
legacy(false, nil, "0")
legacy(false, { fingers = 4, scale = 0.5 }, "0")

-- These ownership checks need no Omarchy fixture, including the reload case.
local function reload(state)
  state.gestures, state.handlers = {}, {}
  _G.expose_trackpad_gestures, _G.expose_gestures = nil, nil
  _G.__omarchy_expose_set_open = nil
end

scenario(false, function(state)
  local choice = { { "4-up", 4, "up", "on" } }
  expect(sync(state, choice)["4-up"], "on", "registered before reload")
  reload(state)
  expect(sync(state, choice)["4-up"], "on", "registered after reload")
  expect(state.swipe(4, "up"), event("4-up"), "gesture after reload")
end)

scenario(false, function(state)
  local helper = dofile(root .. "/trackpad-gestures.lua")
  -- As left by the released helper: a live callback and Omarchy bookkeeping,
  -- but no ownership table.
  state.hl.gesture({ fingers = 4, direction = "up", scale = 0.99,
    action = function() state.hl.dispatch(event("4-up")) end })
  dofile(root .. "/omarchy-gestures.lua")("begin")
  expect(evaluated(state, function() helper("", 0, "", "prepare") end), "failed", "legacy state requires reload")
  expect(state.swipe(4, "up"), event("4-up"), "migration check leaves old callback intact")
  reload(state)
  local choice = { { "4-up", 4, "up", "follow" } }
  expect(sync(state, choice)["4-up"], "on", "legacy callback replaced after reset")
  choice[1][4] = "probe"
  expect(sync(state, choice)["4-up"], "free", "upgraded gesture can be disabled")
  expect(state.swipe(4, "up"), "unmatched", "disabled legacy slot is removed")
end)

for _, mode in ipairs({ "on", "probe" }) do
  for _, confirmed in ipairs({ false, true }) do
    scenario(false, function(state)
      local helper = dofile(root .. "/trackpad-gestures.lua")
      helper("", 0, "", "prepare")
      expect(evaluated(state, function() helper("4-up", 4, "up", mode) end), "ok", "registration succeeds")
      -- Confirmation can fail before execution, or after applying but before
      -- its response arrives. Both must recover, including availability probes.
      if confirmed then helper("4-up", 4, "up", "mark") end
      if not confirmed then
        expect(evaluated(state, function() helper("", 0, "", "prepare") end), "failed", "unconfirmed state requires reset")
      end
      reload(state)
      expect(sync(state, { { "4-up", 4, "up", mode } })["4-up"],
        mode == "probe" and "free" or "on", "retry after failed confirmation")
      expect(state.swipe(4, "up"), mode == "probe" and "unmatched" or event("4-up"),
        "retry leaves the requested gesture, not a stranded probe")
    end)
  end
end

local file = io.open(omarchy_gestures)
if not file then
  print("gesture check: no " .. omarchy_gestures .. ", so only the checks without Omarchy's gestures ran")
  return
end
file:close()

legacy(true, nil, "1")
legacy(true, { fingers = 4, scale = 0.5 }, "1")

local all = { "3-left", "3-right", "3-up", "3-down", "4-left", "4-right", "4-down" }
local function check_omarchy(state, omarchy, except)
  for _, name in ipairs(all) do
    if not (except or {})[name] then
      local fingers, direction = name:match("^(%d)-(.+)$")
      expect(state.swipe(tonumber(fingers), direction), omarchy[name], "Omarchy's " .. name)
    end
  end
end

-- With nothing chosen, Exposé takes nothing: Omarchy's gestures run as Omarchy
-- defined them, behind an open Exposé and for a cancelled swipe too, and
-- Exposé's default on a gesture of Omarchy's waits its turn.
scenario(true, function(state, omarchy)
  local result, sent = sync(state, slots(), { pause = false })
  expect(printed(result), "3-down=taken 3-pinch=free 3-side=taken 3-spread=free 3-up=taken 4-down=taken 4-pinch=free 4-side=taken 4-spread=free 4-up=on",
    "what the helper prints")
  expect(sent, "event expose.window-overview:omarchy-gestures:3-down,3-left,3-right,3-up,4-down,4-left,4-right", "the gestures Omarchy defines")
  expect(#state.gestures, 8, "Omarchy's gestures and Exposé's swipe up")
  check_omarchy(state, omarchy)
  state.expose("opened")
  check_omarchy(state, omarchy)
  expect(state.swipe(3, "left", true), omarchy["3-left"], "a cancelled swipe")
  expect(state.swipe(4, "up"), event("4-up"), "Exposé's swipe up")
end)

-- A gesture chosen in Settings takes the place of Omarchy's on its fingers,
-- and only that one. Undoing the choice puts back what Omarchy's file defines.
scenario(true, function(state, omarchy)
  local result = sync(state, slots({ ["3-down"] = { "on", true }, ["4-down"] = { "follow", true }, ["3-up"] = { "follow", true } }))
  expect(result["3-down"], "on omarchy", "three fingers down, in place of the menu")
  expect(result["4-down"], "on omarchy", "four fingers down, in place of fullscreen")
  expect(result["3-up"], "on omarchy", "three fingers up, in place of the console")
  expect(state.swipe(3, "down"), event("3-down"), "Exposé's three fingers down")
  expect(state.swipe(4, "down"), event("4-down"), "Exposé's four fingers down")
  expect(state.swipe(3, "up"), event("3-up"), "Exposé's three fingers up")
  check_omarchy(state, omarchy, { ["3-down"] = true, ["4-down"] = true, ["3-up"] = true })

  result = sync(state, slots({ ["3-down"] = { "on", true } }))
  expect(result["4-down"], "taken", "Omarchy's fullscreen is back, before Exposé's default")
  expect(result["3-up"], "taken", "Omarchy's console is back")
  check_omarchy(state, omarchy, { ["3-down"] = true })
  expect(state.swipe(3, "down"), event("3-down"), "Exposé's three fingers down")

  sync(state, slots())
  check_omarchy(state, omarchy)
  expect(#state.gestures, 8, "Omarchy's gestures and Exposé's swipe up")
end)

-- The workspace swipe on four fingers takes over Omarchy's window move there.
-- Omarchy's fullscreen and its three-finger swipe stay.
scenario(true, function(state, omarchy)
  local result = sync(state, slots({ ["4-side"] = { "on", true } }), { speed = 0.5 })
  expect(result["4-side"], "on omarchy", "the swipe in place of the window move")
  check_hyprland_swipe(state, 4)
  check_omarchy(state, omarchy, { ["4-left"] = true, ["4-right"] = true })
  state.expose("opened")
  expect(state.swipe(3, "left"), omarchy["3-left"], "Omarchy's three-finger swipe, not asked to pause")
  state.expose("closed")
  sync(state, slots({ ["4-side"] = { "on", true } }), { speed = 1 })
  check_hyprland_swipe(state, 4)
  expect(#state.gestures, 7, "one swipe in place of the pair, after a change of speed")
  sync(state, slots())
  check_omarchy(state, omarchy)
end)

-- On three fingers it replaces Omarchy's swipe, which switches workspaces too,
-- so the pause has nothing to pause.
scenario(true, function(state, omarchy)
  local result = sync(state, slots({ ["3-side"] = { "on", true } }), { pause = true })
  expect(result["3-side"], "on omarchy", "the swipe in place of Omarchy's")
  check_hyprland_swipe(state, 3)
  check_omarchy(state, omarchy, { ["3-left"] = true, ["3-right"] = true })
end)

-- Asked to pause, Omarchy's three-finger swipe does what Omarchy defined,
-- except behind Exposé and when the swipe is cancelled. The overview asks by
-- putting it back in its own place, paused.
local paused_home = { ["3-side"] = { "omarchy-3-side", true } }
scenario(true, function(state, omarchy)
  local result = sync(state, slots(paused_home), { pause = true })
  expect(result["3-side"], "on omarchy", "Omarchy's three-finger swipe, paused in its own place")
  check_omarchy(state, omarchy)
  state.expose("opened")
  expect(state.swipe(3, "left"), "nothing", "Omarchy's swipe with Exposé open")
  expect(state.swipe(3, "right"), "nothing", "Omarchy's swipe with Exposé open")
  check_omarchy(state, omarchy, { ["3-left"] = true, ["3-right"] = true })
  state.expose("closed")
  check_omarchy(state, omarchy)
  expect(state.swipe(3, "left", true), "nothing", "a swipe cancelled into a three-finger drag")
  expect(state.swipe(3, "right", true), "nothing", "a swipe cancelled into a three-finger drag")
  sync(state, slots(paused_home), { pause = true })
  check_omarchy(state, omarchy)
  expect(#state.gestures, 8, "the same gestures after a second run")
  sync(state, slots())
  expect(state.swipe(3, "left", true), omarchy["3-left"], "a cancelled swipe, as Omarchy has it again")
end)

-- A gesture of Omarchy's that the config has already removed is not Exposé's
-- to put back: Exposé's takes its fingers, and undoing the choice leaves them
-- empty.
scenario(true, function(state, omarchy)
  state.hl.gesture({ fingers = 3, direction = "down", action = "unset" })
  state.hl.gesture({ fingers = 4, direction = "left", action = "unset" })
  state.hl.gesture({ fingers = 3, direction = "right", action = "unset" })
  local result = sync(state, slots({ ["3-down"] = { "on", true }, ["4-side"] = { "on", true }, ["3-side"] = paused_home["3-side"] }), { pause = true })
  expect(result["3-down"], "on", "three fingers down, with nothing taken")
  expect(result["4-side"], "on omarchy", "the swipe, in place of the half of the pair that was there")
  expect(state.swipe(3, "left"), omarchy["3-left"], "Omarchy's swipe left, paused")
  expect(state.swipe(3, "right"), "unmatched", "the swipe right the config removed")
  result = sync(state, slots())
  expect(result["3-down"], "free", "three fingers down, empty as the config had it")
  expect(state.swipe(3, "down"), "unmatched", "three fingers down")
  expect(state.swipe(4, "left"), "unmatched", "four fingers left, empty as the config had it")
  expect(state.swipe(4, "right"), omarchy["4-right"], "Omarchy's four fingers right")
  expect(state.swipe(3, "right"), "unmatched", "the swipe right the config removed")
  expect(#state.gestures, 5, "the gestures the config left, and Exposé's swipe up")
end)

-- Omarchy's gestures go anywhere: the console on four fingers up, the menu on
-- a three-finger pinch, and its two swipes left and right swapped. Each home
-- takes what is chosen there, and undoing it all brings Omarchy's back home.
scenario(true, function(state, omarchy)
  local result = sync(state, slots({
    ["4-up"] = { "omarchy-3-up", false },
    ["3-up"] = { "follow", true },
    ["3-pinch"] = { "omarchy-3-down", false },
    ["3-down"] = { "probe", true },
    ["3-side"] = { "omarchy-4-side", true },
    ["4-side"] = { "omarchy-3-side", true },
  }), { pause = true })
  expect(printed(result), "3-down=free omarchy 3-pinch=on 3-side=on omarchy 3-spread=free 3-up=on omarchy 4-down=taken 4-pinch=free 4-side=on omarchy 4-spread=free 4-up=on",
    "what the helper prints")
  expect(state.swipe(4, "up"), omarchy["3-up"], "the console on four fingers up")
  expect(state.swipe(3, "up"), event("3-up"), "Exposé's gesture in the console's place")
  expect(state.swipe(3, "pinchout"), omarchy["3-down"], "the menu on a three-finger pinch")
  expect(state.swipe(3, "down"), "unmatched", "three fingers down, turned off")
  expect(state.swipe(3, "left"), omarchy["4-left"], "the window move on three fingers")
  expect(state.swipe(4, "right"), omarchy["3-right"], "the workspace switch on four fingers")
  state.expose("opened")
  expect(state.swipe(4, "right"), "nothing", "the workspace switch, paused wherever it is")
  expect(state.swipe(3, "left"), omarchy["4-left"], "the window move is not paused")
  state.expose("closed")
  expect(state.swipe(4, "left", true), "nothing", "a cancelled swipe on the moved workspace switch")

  sync(state, slots())
  check_omarchy(state, omarchy)
  expect(state.swipe(3, "pinchout"), "unmatched", "nothing left on the pinch")
  expect(#state.gestures, 8, "Omarchy's gestures and Exposé's swipe up")
end)

-- The overview says it opened or closed through the hook, with its surface
-- mapped ahead of time. The workspace swipe and Omarchy's paused swipe rest
-- while it is open, a late open with no surface left is ignored, and the shell
-- exiting without a word ends the open state.
scenario(false, function(state)
  sync(state, slots({ ["4-side"] = { "on", true } }))
  expect(type(_G.__omarchy_expose_set_open), "function", "the open hook")
  expect(state.swipe(4, "left"), "workspace", "parked surfaces do not pause the swipe")
  _G.__omarchy_expose_set_open(true)
  expect(state.swipe(4, "left"), "nothing", "the swipe while Exposé is open")
  _G.__omarchy_expose_set_open(false)
  expect(state.swipe(4, "left"), "workspace", "the swipe after Exposé closed")
  _G.__omarchy_expose_set_open(true)
  state.surface("closed")
  expect(state.swipe(4, "left"), "nothing", "one of two surfaces gone keeps it paused")
  state.surface("closed")
  expect(state.swipe(4, "left"), "workspace", "the last surface gone resumes it")
  _G.__omarchy_expose_set_open(true)
  expect(state.swipe(4, "left"), "workspace", "a late open with no surface is ignored")
  state.surface("opened")
  _G.__omarchy_expose_set_open(true)
  expect(state.swipe(4, "left"), "nothing", "open again once a surface is back")
end, 0, 2)

-- Models Hyprland's real TrackpadGestures.cpp recognition path for horizontal
-- swipes: start(moves[1]) AND update(moves[1]) both receive the recognition
-- event, followed by update(moves[2..n]) and finish.
local function follow_horizontal(state, fingers, direction, moves, cancelled)
  for _, gesture in ipairs(state.gestures) do
    if gesture.fingers == fingers and (gesture.direction == direction or gesture.direction == axis_of[direction]) then
      state.dispatched = {}
      if type(gesture.action) ~= "table" then return "not-table" end
      for index, move in ipairs(moves) do move.time_ms = 1000 + index end
      if gesture.action.start then gesture.action.start(moves[1]) end
      for index = 1, #moves do
        if gesture.action.update then gesture.action.update(moves[index]) end
      end
      if gesture.action.finish then gesture.action.finish({ cancelled = cancelled or false, time_ms = 2000 }) end
      return table.concat(state.dispatched, " | ")
    end
  end
  return "unmatched"
end

if file then
  scenario(true, function(state, omarchy)
    sync(state, slots(paused_home), { pause = true })
    _G.__omarchy_expose_set_open(true)
    expect(state.swipe(3, "left"), "nothing", "Omarchy's paused swipe while Exposé is open")
    _G.__omarchy_expose_set_open(false)
    expect(state.swipe(3, "left"), omarchy["3-left"], "Omarchy's paused swipe after Exposé closed")
    _G.__omarchy_expose_set_open(true)
    sync(state, slots(paused_home), { pause = true })
    expect(state.swipe(3, "left"), "nothing", "a run while open keeps it paused")
  end, 0, 1)

  -- Overview workspace paging with Hyprland's Workspaces action: scales delta
  -- by workspaceSwipeSpeed once, reads gestures:workspace_swipe_invert, does
  -- not double-count the recognition event, and rests when paging is off.
  scenario(false, function(state)
    sync(state, slots({ ["4-side"] = { "on", true } }), { speed = 0.5 })
    _G.__omarchy_expose_set_open(true, false)
    expect(follow_horizontal(state, 4, "left", { { delta = { x = -20, y = 0 } } }, false), "",
      "Workspaces rests while Exposé is open without paging")
    _G.__omarchy_expose_set_open(true, true)
    expect(follow_horizontal(state, 4, "left", { { delta = { x = -20, y = 0 } }, { delta = { x = -40, y = 0 } }, { delta = { x = 10, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:4-side:1",
        "event expose.window-overview:gesture-update:4-side:-10.0:1001",
        "event expose.window-overview:gesture-update:4-side:-30.0:1002",
        "event expose.window-overview:gesture-update:4-side:-25.0:1003",
        "event expose.window-overview:gesture-end:4-side:0:2000",
      }, " | "), "Workspaces emits scaled signed horizontal events without double-counting start")
    state.config["gestures:workspace_swipe_invert"] = false
    expect(follow_horizontal(state, 4, "right", { { delta = { x = 30, y = 0 } } }, true),
      table.concat({
        "event expose.window-overview:workspace-swipe:4-side:0",
        "event expose.window-overview:gesture-update:4-side:15.0:1001",
        "event expose.window-overview:gesture-end:4-side:1:2000",
      }, " | "), "Workspaces respects gestures:workspace_swipe_invert = false and cancellation")
    -- Re-sync while open preserves open+paging state and updates speed.
    sync(state, slots({ ["4-side"] = { "on", true } }), { speed = 1 })
    expect(follow_horizontal(state, 4, "left", { { delta = { x = -12, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:4-side:0",
        "event expose.window-overview:gesture-update:4-side:-12.0:1001",
        "event expose.window-overview:gesture-end:4-side:0:2000",
      }, " | "), "reload/resync while open keeps paging active with updated speed")
    -- Last surface closing ends both open and paging and restores built-in swipe.
    state.surface("closed")
    expect(state.swipe(4, "left"), "workspace", "last surface gone restores Hyprland workspace swipe")
  end, 0, 1)

  -- Overview workspace paging with Omarchy's Switch workspace (at home,
  -- remapped to 4-side, with and without pause, and with a half-removed pair).
  -- Omarchy's Move window is never turned into workspace paging.
  scenario(true, function(state, omarchy)
    local result = sync(state, slots({ ["3-side"] = { "omarchy-3-side", true } }), { pause = false, paging = true })
    expect(result["3-side"], "on omarchy", "Omarchy's 3-side wrapped for overview paging")
    -- Closed: invokes original Omarchy action; cancelled swipe is ignored.
    expect(state.swipe(3, "left"), omarchy["3-left"], "closed Omarchy swipe left runs original action")
    expect(state.swipe(3, "left", true), "nothing", "closed cancelled Omarchy swipe is ignored")
    -- Open without paging (All scope) and pause=false: runs original Omarchy action.
    _G.__omarchy_expose_set_open(true, false)
    expect(state.swipe(3, "left"), omarchy["3-left"], "All scope with pause=false preserves original action")
    -- Open with paging (Current scope): emits signed horizontal events with invert=0.
    _G.__omarchy_expose_set_open(true, true)
    expect(follow_horizontal(state, 3, "left", { { delta = { x = -25, y = 0 } }, { delta = { x = 40, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:3-side:0",
        "event expose.window-overview:gesture-update:3-side:-25.0:1001",
        "event expose.window-overview:gesture-update:3-side:15.0:1002",
        "event expose.window-overview:gesture-end:3-side:0:2000",
      }, " | "), "Omarchy 3-side emits unscaled horizontal events and supports reversal")
    expect(state.swipe(4, "left"), omarchy["4-left"], "Omarchy 4-side Move window is untouched")

    -- With pause=true and paging=true: rests in All scope, pages in Current scope.
    sync(state, slots({ ["3-side"] = { "omarchy-3-side", true } }), { pause = true, paging = true })
    _G.__omarchy_expose_set_open(true, false)
    expect(state.swipe(3, "left"), "nothing", "All scope with pause=true rests")
    _G.__omarchy_expose_set_open(true, true)
    expect(follow_horizontal(state, 3, "right", { { delta = { x = 18, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:3-side:0",
        "event expose.window-overview:gesture-update:3-side:18.0:1001",
        "event expose.window-overview:gesture-end:3-side:0:2000",
      }, " | "), "Current scope with pause=true and paging=true still pages")

    -- Remapped: Switch workspace on 4-side emits slot 4-side; Move window on 3-side stays untouched.
    sync(state, slots({
      ["3-side"] = { "omarchy-4-side", true },
      ["4-side"] = { "omarchy-3-side", true },
    }), { pause = true, paging = true })
    expect(state.swipe(3, "left"), omarchy["4-left"], "remapped Move window on 3-side stays Move window")
    expect(follow_horizontal(state, 4, "left", { { delta = { x = -15, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:4-side:0",
        "event expose.window-overview:gesture-update:4-side:-15.0:1001",
        "event expose.window-overview:gesture-end:4-side:0:2000",
      }, " | "), "remapped Switch workspace on 4-side emits destination slot 4-side")
  end, 0, 1)

  -- Half-removed pair: a direction removed by user config stays removed even with paging=true.
  scenario(true, function(state, omarchy)
    state.hl.gesture({ fingers = 3, direction = "right", action = "unset" })
    sync(state, slots({ ["3-side"] = { "omarchy-3-side", true } }), { pause = false, paging = true })
    expect(state.swipe(3, "right"), "unmatched", "user-removed 3-right stays removed")
    _G.__omarchy_expose_set_open(true, true)
    expect(follow_horizontal(state, 3, "left", { { delta = { x = -10, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:3-side:0",
        "event expose.window-overview:gesture-update:3-side:-10.0:1001",
        "event expose.window-overview:gesture-end:3-side:0:2000",
      }, " | "), "remaining 3-left still pages")
    expect(state.swipe(3, "right"), "unmatched", "user-removed 3-right stays unmatched while open")
  end, 0, 1)

  -- User horizontal gesture conflict: refused as taken and preserved.
  scenario(false, function(state)
    state.hl.gesture({ fingers = 4, direction = "horizontal", action = "resize" })
    local result = sync(state, slots({ ["4-side"] = { "on", true } }), { speed = 1, paging = true })
    expect(result["4-side"], "taken", "user horizontal gesture still refuses Exposé")
    _G.__omarchy_expose_set_open(true, true)
    expect(state.swipe(4, "left"), "resize", "user horizontal gesture stays active")
  end, 0, 1)

  -- The Omarchy helper can upgrade its own older table and 1-argument hook
  -- in place, independently of the trackpad helper's ownership migration.
  scenario(false, function(state)
    _G.expose_gestures = {
      layers = 0, surfaces = 1, open = false,
      omarchy = {}, taken = {}, placed = {}, swipes = {},
    }
    _G.__omarchy_expose_set_open = function(open) _G.expose_gestures.open = open == true end
    dofile(root .. "/omarchy-gestures.lua")("swipe", 4, 1)
    _G.__omarchy_expose_set_open(true, true)
    expect(_G.expose_gestures.paging, true, "upgraded hook sets state.paging")
    expect(follow_horizontal(state, 4, "left", { { delta = { x = -10, y = 0 } } }, false),
      table.concat({
        "event expose.window-overview:workspace-swipe:4-side:1",
        "event expose.window-overview:gesture-update:4-side:-10.0:1001",
        "event expose.window-overview:gesture-end:4-side:0:2000",
      }, " | "), "upgraded live Lua state emits paging events without reload")
  end, 0, 1)
end

print("gesture check: all checks passed")
