-- Checks that a pick waits until no display's overview holds the keyboard,
-- with the Lua from Overview.qml's afterKeyboardReleaseLua and a model of
-- Hyprland's layers and timers.
--
-- Usage: lua tests/check-keyboard-release.lua

local root = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local overview_file = assert(io.open(root .. "/Overview.qml", "r"))
local overview = overview_file:read("*a")
overview_file:close()

local fn_block = assert(overview:match("    function afterKeyboardReleaseLua%(lua%).-\n    }"),
  "could not extract afterKeyboardReleaseLua from Overview.qml")

-- The quoted parts, with the caller's Lua where the JS joins it in.
local source = fn_block:gsub("%+ lua %+", '+ "focused = focused + 1" +')
local parts = {}
for chunk in source:gmatch('"([^"]*)"') do
  table.insert(parts, chunk)
end
local run = assert(load("return " .. table.concat(parts), "afterKeyboardReleaseLua"))()

-- Runs it with the keyboard interactivity of each display's overview, calling
-- `step` with them before each timer, and returns the timers waited for, or
-- nil when the focus never ran.
local function focus_after(keyboards, step)
  local pending
  _G.focused = 0
  _G.hl = {
    get_layers = function(filter)
      assert(filter.namespace == "expose-window-overview-surface")
      local layers = {}
      for i, keyboard in ipairs(keyboards) do
        layers[i] = { mapped = true, keyboard_interactivity = keyboard }
      end
      return layers
    end,
    timer = function(fn, opts)
      assert(opts.type == "oneshot" and opts.timeout > 0)
      pending = fn
    end,
  }
  run()
  local timers = 0
  while pending do
    timers = timers + 1
    assert(timers < 1000, "never gave up waiting")
    if step then step(keyboards, timers) end
    local fn = pending
    pending = nil
    fn()
  end
  assert(focused <= 1, "focus ran " .. focused .. " times")
  return focused == 1 and timers or nil
end

assert(focus_after({ 0, 0 }) == 0, "waited with the keyboard released")
assert(focus_after({ 0, 1 }, function(keyboards, timers)
  if timers == 3 then keyboards[2] = 0 end
end) == 3, "did not wait for the slower display")
-- A display that never lets go, such as one asleep, delays the pick only briefly.
assert(focus_after({ 0, 1 }) == 40, "did not give up on a stuck display")
assert(focus_after({ 0, 1 }, function(keyboards) keyboards[1] = 1 end) == nil,
  "focused under an overview that was opened again")

print("keyboard release: all checks passed")
