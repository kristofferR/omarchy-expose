-- One of Exposé's trackpad gestures, which the trackpad-gestures helper sets
-- up at runtime with `hyprctl eval`:
--
--   dofile(path)(slot, fingers, direction, "on")     registers it
--   dofile(path)(slot, fingers, direction, "off")    removes it
--   dofile(path)(slot, fingers, direction, "probe")  registers and removes it,
--                                                    to learn whether it is free
--
-- Hyprland refuses a gesture that one of the user's config or Omarchy's comes
-- before, and reports that only to hyprctl, so the user's always win. The odd
-- scale is how removal finds Exposé's gesture and leaves theirs alone; a start
-- callback never reads it.
return function(slot, fingers, direction, mode)
  local gesture = { fingers = fingers, direction = direction, scale = 0.99 }
  if mode ~= "off" then
    -- Fires once the gesture is recognized, not when the fingers lift.
    gesture.action = { start = function() hl.dispatch(hl.dsp.event("expose.window-overview:gesture:" .. slot)) end }
    hl.gesture(gesture)
    if mode == "on" then return end
  end
  gesture.action = "unset"
  hl.gesture(gesture)
end
