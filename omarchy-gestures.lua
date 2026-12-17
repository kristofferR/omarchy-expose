-- Omarchy's default gestures as Settings → Corners & gestures arranges them,
-- and the swipe between workspaces.
--
-- Hyprland runs the first gesture that matches, and Omarchy's come first
-- (default/hypr/gestures.lua), so anything else on the same fingers and
-- direction needs Omarchy's out of the way. That happens only where a cell has
-- something other than Omarchy's own gesture, and Omarchy's goes back, as its
-- own file defines it, when the cell has it again. Any of Omarchy's gestures
-- can also be placed on other fingers or another direction. A config reload
-- starts from the config's own gestures again.
--
-- Hyprland tells only hyprctl whether a gesture was there to remove, never
-- this file. So the trackpad-gestures helper runs it one step at a time with
-- `hyprctl eval`, at startup, after every config reload and when a setting
-- changes, and says so when a step failed:
--
--   dofile(path)("begin")              puts back what the last run took, and
--                                      removes its swipes
--   dofile(path)("take", 3, "down")    removes Omarchy's gesture there; an
--                                      error when it defines none
--   dofile(path)("untake", 3, "down")  there was none, so none goes back
--   dofile(path)("place", 4, "up", "3-up", false)
--                                      Omarchy's gesture from 3-up on four
--                                      fingers up; with true, a function
--                                      gesture idles while Exposé is open
--   dofile(path)("unplace", 4, "up")   Hyprland did not take that one
--   dofile(path)("swipe", 4, 0.5)      Hyprland's workspace swipe, which
--                                      follows the fingers, at that speed and
--                                      idle while Exposé is open
--   dofile(path)("refused", 4)         Hyprland did not take that swipe
--
-- "begin" also sends two events: which gestures Omarchy defines, as
-- "expose.window-overview:omarchy-gestures:3-up,3-down,...", and, when
-- input.lua has an older Exposé line (see workspace-gesture.lua),
-- "expose.window-overview:legacy-workspace-gesture:<1|0>", 1 where Omarchy
-- has gestures.
--
-- Exposé keeps its overview surface mapped under its own namespace, ready to
-- open, and tells this file when the overview opens or closes through the
-- __omarchy_expose_set_open hook. A shell that exits without saying so unmaps
-- that surface, which ends the open state. The older namespace is a marker the
-- overview maps for an older helper still loaded from input.lua.
local NAMESPACE = "expose-window-overview"
local SURFACE_NAMESPACE = "expose-window-overview-surface"

-- The gestures Omarchy's file defines, by "<fingers>-<direction>", read by
-- running that file with a stand-in for hl.gesture. Nothing when Omarchy did
-- not load its gestures (before 4.6, or omarchy_default_gestures = false).
local function omarchy_gestures()
  local specs = {}
  if package.loaded["default.hypr.gestures"] == nil then return specs end

  local path = package.searchpath("default.hypr.gestures", package.path)
  local stand_in = setmetatable({
    gesture = function(spec)
      if spec.action ~= "unset" then specs[spec.fingers .. "-" .. spec.direction] = spec end
    end,
  }, { __index = hl })
  local file = path and loadfile(path, "t", setmetatable({ hl = stand_in }, { __index = _G }))
  if file then pcall(file) end
  return specs
end

return function(step, fingers, second, from, paused)
  -- One per Lua state, so a run undoes the last rather than piling onto it.
  local state = _G.expose_gestures
  if not state then
    state = {
      layers = #hl.get_layers({ namespace = NAMESPACE }),
      surfaces = #hl.get_layers({ namespace = SURFACE_NAMESPACE }),
      open = false,
      omarchy = omarchy_gestures(), taken = {}, placed = {}, swipes = {},
    }
    _G.expose_gestures = state

    local function refresh()
      for _, swipe in pairs(state.swipes) do state.register(swipe) end
    end
    local function count(change)
      return function(layer)
        if layer.namespace == NAMESPACE then
          state.layers = math.max(0, state.layers + change)
        elseif layer.namespace == SURFACE_NAMESPACE then
          state.surfaces = math.max(0, state.surfaces + change)
          if state.surfaces == 0 then state.open = false end
        else
          return
        end
        refresh()
      end
    end
    hl.on("layer.opened", count(1))
    hl.on("layer.closed", count(-1))

    -- A late open after the last surface has gone is ignored.
    _G.__omarchy_expose_set_open = function(open)
      state.open = open == true and state.surfaces > 0
      refresh()
    end
  end

  local function expose_open() return state.open or state.layers > 0 end

  -- Hyprland's swipe is a built-in action, so pausing it means swapping it for
  -- a gesture that does nothing.
  function state.register(swipe)
    local enabled = not expose_open()
    if swipe.enabled == enabled then return end
    local gesture = { fingers = swipe.fingers, direction = "horizontal", scale = swipe.scale }
    if swipe.enabled ~= nil then
      gesture.action = "unset"
      hl.gesture(gesture)
    end
    swipe.enabled = enabled
    gesture.action = enabled and "workspace" or function() end
    hl.gesture(gesture)
  end

  local key = step ~= "begin" and second and fingers .. "-" .. second
  local function removal(spec)
    return { fingers = spec.fingers, direction = spec.direction, scale = spec.scale, mods = spec.mods, action = "unset" }
  end

  if step == "begin" then
    for _, swipe in pairs(state.swipes) do
      hl.gesture({ fingers = swipe.fingers, direction = "horizontal", scale = swipe.scale, action = "unset" })
    end
    for _, spec in pairs(state.placed) do hl.gesture(removal(spec)) end
    for _, spec in pairs(state.taken) do hl.gesture(spec) end
    state.taken, state.placed, state.swipes = {}, {}, {}

    local defined = {}
    for name in pairs(state.omarchy) do table.insert(defined, name) end
    table.sort(defined)
    hl.dispatch(hl.dsp.event("expose.window-overview:omarchy-gestures:" .. table.concat(defined, ",")))
    if _G.expose_legacy_workspace_gesture then
      hl.dispatch(hl.dsp.event("expose.window-overview:legacy-workspace-gesture:" .. (next(state.omarchy) and 1 or 0)))
    end
  elseif step == "take" then
    local spec = state.omarchy[key]
    if not spec then error("Omarchy defines no gesture on " .. key) end
    hl.gesture(removal(spec))
    state.taken[key] = spec
  elseif step == "untake" then
    state.taken[key] = nil
  elseif step == "place" then
    -- Omarchy's gesture as its file defines it, on other fingers or another
    -- way. Paused, a function idles while Exposé is open, and when libinput
    -- cancels the swipe: with three-finger drag on, a drag starts out as a
    -- swipe that is cancelled, and a plain function would run for it all the
    -- same.
    local spec = state.omarchy[from]
    if not spec then error("Omarchy defines no gesture on " .. tostring(from)) end
    local copy = {}
    for field, value in pairs(spec) do copy[field] = value end
    copy.fingers, copy.direction = fingers, second
    if paused and type(spec.action) == "function" then
      copy.action = {
        finish = function(event)
          if event.cancelled or expose_open() then return end
          spec.action()
        end,
      }
    end
    hl.gesture(copy)
    state.placed[key] = copy
  elseif step == "unplace" then
    state.placed[key] = nil
  elseif step == "swipe" then
    state.swipes[fingers] = { fingers = fingers, scale = second }
    state.register(state.swipes[fingers])
  elseif step == "refused" then
    state.swipes[fingers] = nil
  end
end
