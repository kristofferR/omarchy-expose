-- One of Exposé's trackpad gestures, which the trackpad-gestures helper sets
-- up at runtime with `hyprctl eval`:
--
--   dofile(path)(slot, fingers, direction, "on")     registers it
--   dofile(path)(slot, fingers, direction, "follow") registers it, reporting
--                                                    every movement as well
--   dofile(path)(slot, fingers, direction, "off")    removes an owned gesture
--   dofile(path)(slot, fingers, direction, "mark")   records a successful registration
--   dofile(path)(slot, fingers, direction, "forget") clears a refused registration
--   dofile(path)(slot, fingers, direction, "probe")  registers for an availability check
--   dofile(path)("", 0, "", "prepare")              checks ownership before a run
--
-- Hyprland refuses a gesture that one of the user's config or Omarchy's comes
-- before, and reports that only to hyprctl, so the user's always win. The odd
-- scale is how removal finds Exposé's gesture and leaves theirs alone; the
-- callbacks never read it.
--
-- A registered gesture tells Exposé it was recognized, and one registered to
-- follow also how the fingers move, as custom events:
--
--   expose.window-overview:gesture:<slot>                           recognized
--   expose.window-overview:gesture-update:<slot>:<distance>:<time>  fingers moved
--   expose.window-overview:gesture-end:<slot>:<0|1>:<time>          lifted (1: cancelled)
--
-- Updates come at the trackpad's rate to every Hyprland listener, so only
-- gestures the overview follows send them.
--
-- The distance is how far the fingers have travelled the gesture's way since
-- it started, negative once they go back past where they began, so the
-- overview can follow them as Hyprland's workspace swipe does. The time is when
-- they did it, in milliseconds by Hyprland's clock: the shell can hear of
-- several movements at once, so it cannot tell their speed by its own.

-- Hyprland's own measure for pinches (ITrackpadGesture.cpp), so a pinch
-- travels about as far as a swipe.
local PINCH_SCALE = 400
local PINCH_OUT_ADD = 1.6

-- For a swipe, how far one event moved the fingers the gesture's way; for a
-- pinch, how far they are from where they began. The second value says which.
local function travel(direction, event)
  local delta = event.delta or {}
  if direction == "up" then return -(delta.y or 0), false end
  if direction == "down" then return delta.y or 0, false end
  local scale = event.scale or 1
  -- Hyprland names pinches by zoom: pinchin is the fingers spreading.
  if direction == "pinchin" then return (scale - 1) * PINCH_SCALE, true end
  return (1 - scale) * PINCH_SCALE * PINCH_OUT_ADD, true
end

return function(slot, fingers, direction, mode)
  -- Hyprland resets Lua globals together with its gesture table on reload.
  -- It cannot list gestures or return registration errors to Lua. An older
  -- helper's registrations, or an unconfirmed registration, therefore need
  -- a reload before we can safely replace them. Never guess who owns a slot.
  if mode == "prepare" then
    local owned = expose_trackpad_gestures
    if not owned and expose_gestures then
      error("Exposé gesture ownership requires reload", 0)
    end
    for _, confirmed in pairs(owned or {}) do
      if not confirmed then error("Exposé gesture ownership requires reload", 0) end
    end
    expose_trackpad_gestures = owned or {}
    return
  end
  expose_trackpad_gestures = expose_trackpad_gestures or {}
  local owned = expose_trackpad_gestures
  if mode == "forget" then
    if owned[slot] == false then owned[slot] = nil end
    return
  end
  if mode == "mark" then
    if owned[slot] == false then owned[slot] = true end
    return
  end
  local gesture = { fingers = fingers, direction = direction, scale = 0.99 }
  if mode == "off" then
    if not owned[slot] then return end
    owned[slot] = nil
    gesture.action = "unset"
    hl.gesture(gesture)
    return
  end
  owned[slot] = false
  do
    local distance = 0
    local function send(kind, suffix)
      hl.dispatch(hl.dsp.event("expose.window-overview:gesture" .. kind .. slot .. (suffix or "")))
    end
    local function moved(event)
      local amount, absolute = travel(direction, event)
      distance = absolute and amount or distance + amount
      send("-update:", string.format(":%.1f:%d", distance, event.time_ms))
    end
    local follow = mode == "follow"
    gesture.action = {
      -- Fires once the gesture is recognized, not when the fingers lift.
      start = function(event)
        distance = 0
        send(":")
        if follow and event then moved(event) end
      end,
    }
    if follow then
      gesture.action.update = function(event)
        if event then moved(event) end
      end
      gesture.action.finish = function(event)
        send("-end:", string.format(":%d:%d", event.cancelled and 1 or 0, event.time_ms))
      end
    end
    hl.gesture(gesture)
  end
end
