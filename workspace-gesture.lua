-- Exposé's swipe between workspaces is chosen under Settings → Corners &
-- gestures, and set up by omarchy-gestures.lua. This file used to do that from
-- a line in ~/.config/hypr/input.lua, and stays so that line still loads:
--
--   helper()                              Omarchy's three-finger swipe, idle
--                                         while Exposé is open
--   helper({ fingers = 4, scale = 0.5 })  Hyprland's workspace swipe
--
-- It now only notes that the line is there, and Exposé turns on the pause of
-- Omarchy's swipe once, which is what the first form did. Fingers and speed
-- are chosen in Settings, since four fingers take the place of a gesture of
-- Omarchy's. The line can be deleted.
return function()
  _G.expose_legacy_workspace_gesture = true
end
