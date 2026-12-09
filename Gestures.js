.pragma library

// Trackpad gestures: swipe up, swipe down, pinch, and spread on three and four
// fingers, each running one of the hot corners' actions (see HotCorners.js).
// Hyprland owns gestures, so Exposé registers the ones with an action through
// the trackpad-gestures helper, and Hyprland sends back an event naming the
// gesture, which runs whatever action it has then.

// Hyprland names pinches by zoom: fingers coming together zoom out.
var kinds = [
    { name: "up", label: "Swipe up", key: "Up", direction: "up" },
    { name: "down", label: "Swipe down", key: "Down", direction: "down" },
    { name: "pinch", label: "Pinch", key: "Pinch", direction: "pinchout" },
    { name: "spread", label: "Spread", key: "Spread", direction: "pinchin" }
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

// "Four-finger pinch", for the command field of a slot.
function title(slot) {
    var p = parts(slot);
    return (p.fingers === 3 ? "Three" : "Four") + "-finger " + p.kind.label.toLowerCase();
}
