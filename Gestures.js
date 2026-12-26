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
function isSideSlot(slot) { return slot === "3-side" || slot === "4-side"; }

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
// ":take" for a gesture that takes the place of Omarchy's; see
// helperArgumentFor.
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

// Omarchy's default gestures as actions any cell can have, by the slot Omarchy
// puts each on. Choosing one elsewhere runs Omarchy's own gesture there; its
// home cell then has whatever is chosen for it instead.
var omarchyHomes = {
    "omarchy-console": "3-up",
    "omarchy-menu": "3-down",
    "omarchy-fullscreen": "4-down",
    "omarchy-switch-workspace": "3-side",
    "omarchy-move-window": "4-side"
};

function isOmarchyAction(action) { return Object.prototype.hasOwnProperty.call(omarchyHomes, action); }

// The Omarchy action whose home is a slot, or "".
function omarchyActionAt(slot) {
    for (var action in omarchyHomes)
        if (omarchyHomes[action] === slot)
            return action;
    return "";
}

// Whether Omarchy defines the gestures of a slot, given the list it sends.
function omarchyDefines(slot, defined) {
    var keys = omarchyKeys(slot);
    return keys.length > 0 && keys.every(function (key) { return (defined || []).indexOf(key) !== -1; });
}

// Whether an action can go on a slot: Omarchy's swipes left and right only on
// a swipe left and right, its other gestures and Exposé's actions only off it.
function fitsSlot(slot, action) {
    var side = parts(slot).kind.name === "side";
    if (isOmarchyAction(action))
        return (omarchyHomes[action].slice(2) === "side") === side;
    return side ? action === "workspaces" || action === "off" : action !== "workspaces";
}

// The action a slot has: the one stored for it, or else, where Omarchy
// defines a gesture, Omarchy's, and Exposé's own default elsewhere.
function actionFor(slot, stored, fallback, defined) {
    if (stored !== undefined)
        return stored;
    var home = omarchyActionAt(slot);
    return home && omarchyDefines(slot, defined) ? home : fallback;
}

// Whether swipes page workspaces inside the overview: as stored, or else only
// where Exposé already handles the swipe. Omarchy's own swipe at home does not
// count: wrapping it would also remove a gesture the user's config put there.
function swipesInOverview(stored, pause, actions) {
    if (stored !== undefined)
        return stored === true;
    return pause || slots.filter(isSideSlot).some(function (slot) {
        return actions[slot] === "workspaces"
            || (actions[slot] === "omarchy-switch-workspace" && omarchyHomes[actions[slot]] !== slot);
    });
}

// One trackpad-gestures argument for a slot with an action:
// "<slot>:<fingers>:<direction>:<mode>", and ":take" when Omarchy's gesture
// there has to make way, which it does for anything but its own. The mode is
// "omarchy-<slot>" for an Omarchy action placed away from home, and "probe"
// for one at home, where Omarchy's own runs, unless `pause` or `overviewSwipe`,
// both chosen by the user, moves it aside to wrap it.
function helperArgumentFor(slot, action, mode, defined, pause, overviewSwipe) {
    var home = omarchyActionAt(slot);
    var theirs = home !== "" && omarchyDefines(slot, defined);
    var wrap = (pause || overviewSwipe) && action === "omarchy-switch-workspace";
    if (isOmarchyAction(action)) {
        if (action === home && !wrap)
            return helperArgument(slot, "probe", false);
        return helperArgument(slot, "omarchy-" + omarchyHomes[action], theirs);
    }
    return helperArgument(slot, action === "off" ? "probe" : mode, theirs);
}

// What a cell of the settings grid shows for a slot: its action, and whether
// a gesture of the user's own is in the way of it.
function cell(slot, action, state) {
    var atHome = isOmarchyAction(action) && omarchyHomes[action] === slot;
    return { value: action, inUse: state === "taken" && !atHome };
}

// While Exposé opens or closes, a gesture that does it follows the fingers,
// as Mission Control does: trackpad-gestures.lua sends how far they have
// travelled, and the overview stands that far along its animation. Lifting
// them finishes the way they were going.
var updatePrefix = "expose.window-overview:gesture-update:";
var endPrefix = "expose.window-overview:gesture-end:";
// Sent when a horizontal workspace swipe begins inside the overview, followed
// by "<slot>:<0|1>" where 1 means natural/inverted mapping (swipe left -> next).
var workspaceSwipePrefix = "expose.window-overview:workspace-swipe:";

// How far the fingers travel, in Hyprland's units, for the whole animation:
// Hyprland's default workspace swipe distance.
var travelDistance = 300;

// Maximum rubber-band travel fraction at the first or last workspace boundary.
var maxBounce = 0.12;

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

// A workspace-swipe start event's data after its prefix, as { slot, invert }.
function parseWorkspaceSwipe(text) {
    var fields = String(text).split(":");
    if (fields.length !== 2 || !isSideSlot(fields[0]) || (fields[1] !== "0" && fields[1] !== "1"))
        return null;
    return { slot: fields[0], invert: fields[1] === "1" };
}

// Tracks smoothed gesture velocity in pages/animations per second from
// Hyprland's event timestamps. Movements sharing a timestamp accumulate into
// the next non-zero interval; a pause longer than restTime resets smoothing.
function newVelocityTracker(initialProgress) {
    var initial = Number(initialProgress) || 0;
    return { progress: initial, velocity: 0, samples: 0, time: -1, timedProgress: initial };
}

function recordVelocity(tracker, progress, time) {
    var elapsed = time - tracker.time;
    if (tracker.time < 0 || elapsed < 0) {
        // Nothing to measure from yet, or Hyprland's clock started over.
        tracker.velocity = 0;
        tracker.samples = 0;
    } else if (elapsed > 0) {
        var velocity = (progress - tracker.timedProgress) * 1000 / elapsed;
        // The first sample, and the first after a rest, stands alone;
        // later ones smooth out the jitter.
        tracker.velocity = tracker.samples > 0 && elapsed <= restTime
            ? 0.6 * velocity + 0.4 * tracker.velocity : velocity;
        tracker.samples++;
    }
    tracker.progress = progress;
    // Movements with one timestamp count toward the next one's speed.
    if (elapsed !== 0) {
        tracker.time = time;
        tracker.timedProgress = progress;
    }
}

// Velocity at lift, or 0 when the fingers rested longer than restTime or when
// no lift timestamp was reported.
function liftVelocity(tracker, time) {
    return tracker.time >= 0 && time - tracker.time <= restTime ? tracker.velocity : 0;
}

// How far along the opening animation the fingers stand, 0 to 1, given how
// far they travelled and whether the gesture opens the overview or closes it.
function progressFor(distance, opening) {
    var along = Math.max(0, Math.min(1, Number(distance) / travelDistance));
    return opening ? along : 1 - along;
}

// Signed raw page travel in [-1, 1] for horizontal workspace swiping
// (negative = fingers moving left, positive = fingers moving right).
function workspaceRawProgressFor(distance) {
    return Math.max(-1, Math.min(1, Number(distance) / travelDistance));
}

// Signed visual progress in [-1, 1], with soft rubber-band resistance at a
// boundary where no neighbor workspace exists in that direction.
function workspaceProgressFor(distance, canLeft, canRight) {
    var raw = Number(distance) / travelDistance;
    if ((raw < 0 && !canLeft) || (raw > 0 && !canRight)) {
        var mag = Math.abs(raw);
        var resisted = maxBounce * (1 - 1 / (1 + mag * 1.5));
        return raw < 0 ? -resisted : resisted;
    }
    return Math.max(-1, Math.min(1, raw));
}

// Decides whether a horizontal workspace swipe commits left (-1), right (+1),
// or returns to the origin workspace (0). Opposing flicks cancel back to 0.
function workspaceSwipeCommit(progress, velocity, cancelled, canLeft, canRight) {
    if (cancelled)
        return 0;
    if (progress < 0) {
        if (velocity >= flickSpeed)
            return 0;
        if (!canLeft)
            return 0;
        if (velocity <= -flickSpeed || progress <= -0.5)
            return -1;
        return 0;
    }
    if (progress > 0) {
        if (velocity <= -flickSpeed)
            return 0;
        if (!canRight)
            return 0;
        if (velocity >= flickSpeed || progress >= 0.5)
            return 1;
        return 0;
    }
    return 0;
}

// Resolves a horizontal workspace swipe on release when live finger tracking
// is off or reduced motion is enabled.
function workspaceSwipeNonInteractiveCommit(distance, cancelled, canLeft, canRight) {
    if (cancelled)
        return 0;
    if (distance <= -1 && canLeft)
        return -1;
    if (distance >= 1 && canRight)
        return 1;
    return 0;
}

// Adjacent workspace in the ordered strip list for physical slide direction
// (-1 for fingers moving left, +1 for fingers moving right). With invert true
// (Hyprland default), swiping left selects the next workspace; with invert
// false (Omarchy default), swiping left selects the previous workspace.
function workspaceSwipeNeighbor(workspaces, activeId, slideDir, invert) {
    if (!workspaces || !workspaces.length || (slideDir !== -1 && slideDir !== 1))
        return null;
    var active = Number(activeId);
    var currentIndex = -1;
    for (var index = 0; index < workspaces.length; index++) {
        if (workspaces[index] && Number(workspaces[index].id) === active) {
            currentIndex = index;
            break;
        }
    }
    if (currentIndex < 0)
        return null;
    var step = invert ? -slideDir : slideDir;
    var targetIndex = currentIndex + step;
    return targetIndex >= 0 && targetIndex < workspaces.length ? workspaces[targetIndex] : null;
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
