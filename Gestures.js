.pragma library

// Trackpad gestures: swipe up, swipe down, pinch, and spread on three and four
// fingers, each running one of the hot corners' actions (see HotCorners.js).
// Hyprland owns gestures, so Exposé registers the ones with an action through
// the trackpad-gestures helper, and Hyprland sends back an event naming the
// gesture, which runs whatever action it has then.

// Hyprland names pinches by zoom: fingers coming together zoom out.
var kinds = [
    { name: "up", key: "Up", direction: "up" },
    { name: "down", key: "Down", direction: "down" },
    { name: "pinch", key: "Pinch", direction: "pinchout" },
    { name: "spread", key: "Spread", direction: "pinchin" }
];

var fingerCounts = [3, 4];

// The custom event a gesture sends, followed by its slot.
var eventPrefix = "expose.window-overview:gesture:";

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

// One trackpad-gestures argument: "<slot>:<fingers>:<direction>:<mode>".
function helperArgument(slot, mode) {
    var p = parts(slot);
    return [slot, p.fingers, p.kind.direction, mode].join(":");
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
