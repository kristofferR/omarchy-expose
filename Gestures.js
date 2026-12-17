.pragma library

// Trackpad gestures: swipe up, swipe down, pinch, and spread on three and four
// fingers, each running one of the hot corners' actions (see HotCorners.js).
// Hyprland owns gestures, so Exposé registers the ones with an action through
// the trackpad-gestures helper, and Hyprland sends back an event naming the
// gesture, which runs whatever action it has then.
//
// The swipe left and right is the odd one: its only action is Hyprland's own
// swipe between workspaces, which sends nothing back.

// Hyprland names pinches by zoom: fingers coming together zoom out. "side" is
// the helper's word for left and right together.
var kinds = [
    { name: "up", key: "Up", direction: "up" },
    { name: "down", key: "Down", direction: "down" },
    { name: "side", key: "Side", direction: "side" },
    { name: "pinch", key: "Pinch", direction: "pinchout" },
    { name: "spread", key: "Spread", direction: "pinchin" }
];

var fingerCounts = [3, 4];

// The custom event a gesture sends, followed by its slot.
var eventPrefix = "expose.window-overview:gesture:";

// What omarchy-gestures.lua sends with every run of the helper: the gestures
// Omarchy defines, as "3-up,3-down,4-left,...", empty when it defines none.
var omarchyPrefix = "expose.window-overview:omarchy-gestures:";

// And when input.lua still has the line that used to set the workspace swipe
// up, followed by 1 where Omarchy has gestures, or 0.
var legacyPrefix = "expose.window-overview:legacy-workspace-gesture:";

// The settings that do what that line did, given its event's data after the
// prefix and the stored settings: it paused Omarchy's three-finger swipe, or
// set Hyprland's up where Omarchy had none. Null once the pause is stored
// either way, since then this has happened. Fingers and a speed the line
// asked for are not carried over: four fingers take a gesture of Omarchy's,
// which is for the grid to choose.
function legacyWorkspaceGesture(entry, text) {
    if (!/^[01]$/.test(String(text)) || !entry || entry.pauseWorkspaceSwipes !== undefined)
        return null;
    return text === "1" ? { pauseWorkspaceSwipes: true } : { pauseWorkspaceSwipes: false, gesture3Side: "workspaces" };
}

// A slot is one gesture on one finger count, as "4-up" or "3-pinch".
function slotFor(fingers, kind) { return fingers + "-" + kind; }

// Every slot, row by row as the settings grid shows them.
var slots = (function () {
    var list = [];
    kinds.forEach(function (kind) {
        fingerCounts.forEach(function (fingers) { list.push(slotFor(fingers, kind.name)); });
    });
    return list;
})();

function isSlot(slot) { return slots.indexOf(slot) !== -1; }

function parts(slot) {
    var dash = String(slot).indexOf("-");
    var name = String(slot).slice(dash + 1);
    return {
        fingers: Number(String(slot).slice(0, dash)),
        kind: kinds.filter(function (kind) { return kind.name === name; })[0]
    };
}

// The setting that stores a slot's action, as "gesture4Up".
function keyFor(slot) {
    var p = parts(slot);
    return "gesture" + p.fingers + p.kind.key;
}
function commandKeyFor(slot) { return keyFor(slot) + "Command"; }

// The command a slot stores for its "command" action, trimmed.
function commandFor(entry, slot) {
    var stored = entry ? entry[commandKeyFor(slot)] : undefined;
    return typeof stored === "string" ? stored.trim() : "";
}

// One trackpad-gestures argument: "<slot>:<fingers>:<direction>:<mode>", and
// ":take" for a gesture that takes the place of Omarchy's.
function helperArgument(slot, mode, take) {
    var p = parts(slot);
    return [slot, p.fingers, p.kind.direction, mode].concat(take ? ["take"] : []).join(":");
}

// The gestures of Omarchy's a slot shares its fingers and direction with, as
// omarchy-gestures.lua names them: one, the two ways of a swipe left and
// right, or none for a pinch, which Omarchy does not use.
function omarchyKeys(slot) {
    var p = parts(slot);
    if (p.kind.name === "side")
        return [p.fingers + "-left", p.fingers + "-right"];
    return p.kind.name === "up" || p.kind.name === "down" ? [p.fingers + "-" + p.kind.name] : [];
}

// What Omarchy's default gesture on a slot is called in the settings, by the
// end of its translation key, or "other" for one this list does not know.
var omarchyDefaults = {
    "3-up": "console",
    "3-down": "menu",
    "4-down": "fullscreen",
    "3-side": "switchWorkspace",
    "4-side": "moveWindow"
};

// What a cell of the settings grid shows for a slot, given the action stored
// or defaulted for it, what the helper last printed (its state, and whether
// it took Omarchy's gesture), and the gestures Omarchy defines:
//
//   value    the action to show as chosen. "off" while Omarchy's gesture runs,
//            which a default of Exposé's does not take the place of.
//   omarchy  Omarchy's default there, as omarchyDefaults names it, or "" when
//            "off" leaves nothing: choosing "off" then means that default.
//   inUse    a gesture of the user's own is in the way.
function cell(slot, action, state, took, defined) {
    var theirs = omarchyKeys(slot).some(function (key) { return (defined || []).indexOf(key) !== -1; });
    var name = theirs ? (omarchyDefaults[slot] || "other") : "";
    if (state === "taken")
        return theirs && !took ? { value: "off", omarchy: name, inUse: false } : { value: action, omarchy: "", inUse: true };
    return { value: action, omarchy: took ? name : "", inUse: false };
}

// While Exposé opens or closes, a gesture that does it follows the fingers,
// as Mission Control does: trackpad-gestures.lua sends how far they have
// travelled, and the overview stands that far along its animation. Lifting
// them finishes the way they were going.
var updatePrefix = "expose.window-overview:gesture-update:";
var endPrefix = "expose.window-overview:gesture-end:";

// How far the fingers travel, in Hyprland's units, for the whole animation:
// Hyprland's default workspace swipe distance.
var travelDistance = 300;

// A flick at least this fast, in animations per second, finishes the way it
// goes however little of the way it got.
var flickSpeed = 1.5;

// Fingers still for longer than this, in milliseconds, have stopped: how fast
// they moved before says nothing about how they lift.
var restTime = 100;

// The actions that open the overview, and so can follow the fingers.
function followsFingers(action) {
    return action === "all-windows" || action === "app-windows";
}

// "<slot>:<value>:<time>" as { slot, value, time }, or null for anything else.
function splitEvent(text) {
    var fields = String(text).split(":");
    if (fields.length !== 3 || !isSlot(fields[0]) || !/^\d+$/.test(fields[2]))
        return null;
    return { slot: fields[0], value: fields[1], time: Number(fields[2]) };
}

// An update event's data after its prefix, as { slot, distance, time }. A
// compositor in a comma locale may write the decimal point as a comma.
function parseUpdate(text) {
    var parts = splitEvent(text);
    if (!parts)
        return null;
    var distance = parts.value === "" ? NaN : Number(parts.value.replace(",", "."));
    return isFinite(distance) ? { slot: parts.slot, distance: distance, time: parts.time } : null;
}

// An end event's data after its prefix, as { slot, cancelled, time }.
function parseEnd(text) {
    var parts = splitEvent(text);
    return parts ? { slot: parts.slot, cancelled: parts.value === "1", time: parts.time } : null;
}

// How far along the opening animation the fingers stand, 0 to 1, given how
// far they travelled and whether the gesture opens the overview or closes it.
function progressFor(distance, opening) {
    var along = Math.max(0, Math.min(1, Number(distance) / travelDistance));
    return opening ? along : 1 - along;
}

// Whether the overview ends open once the fingers lift, given how far along
// the opening animation they stand and how fast they were moving it, in
// animations per second. A cancelled gesture goes back to where it began.
function endsOpen(progress, velocity, opening, cancelled) {
    if (cancelled)
        return !opening;
    if (velocity >= flickSpeed)
        return true;
    if (velocity <= -flickSpeed)
        return false;
    return progress >= 0.5;
}
