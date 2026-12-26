.pragma library

// Hot corner actions in the order the corner menu lists them: Exposé's own,
// then Omarchy's, then a command of the user's own, then off. They follow the
// macOS Hot Corners menu: All windows is Mission Control, App windows is
// Application Windows, Notifications is Notification Center, Apps is Launchpad.
function cornerActionOptions() {
    return [
        { label: "All windows", value: "all-windows", group: "Exposé" },
        { label: "App windows", value: "app-windows", group: "Exposé" },
        { label: "Desktop", value: "desktop", group: "Exposé", hint: "Floating only" },
        { label: "Notifications", value: "notifications", group: "Omarchy" },
        { label: "Apps", value: "apps", group: "Omarchy" },
        { label: "Screensaver", value: "screensaver", group: "Omarchy" },
        { label: "Lock screen", value: "lock-screen", group: "Omarchy" },
        { label: "Command", value: "command", group: "command" },
        { label: "Off", value: "off", group: "off" }
    ];
}

// What a trackpad gesture can do: a corner's actions, and Omarchy's own
// default gestures, which any gesture can have (see Gestures.omarchyHomes).
function gestureActionOptions() {
    var options = cornerActionOptions();
    var omarchy = options.map(function (option) { return option.group; }).indexOf("Omarchy");
    options.splice.apply(options, [omarchy, 0].concat([
        { label: "Agent console", value: "omarchy-console", group: "Omarchy" },
        { label: "Omarchy menu", value: "omarchy-menu", group: "Omarchy" },
        { label: "Fullscreen", value: "omarchy-fullscreen", group: "Omarchy" }
    ]));
    return options;
}

// What a swipe left and right can do.
function sideActionOptions() {
    return [
        { label: "Workspaces", value: "workspaces", group: "Exposé" },
        { label: "Switch workspace", value: "omarchy-switch-workspace", group: "Omarchy" },
        { label: "Move window", value: "omarchy-move-window", group: "Omarchy" },
        { label: "Off", value: "off", group: "off" }
    ];
}

// One entry per simple setting stored in the plugin's shell.json entry. Reading,
// setting, IPC validation, and the settings pages all derive from this table.
// A spec with `options` is an enum, one with `min`/`max` an integer, and one
// with only `fallback` a boolean. Composite settings (animation timing, slide
// direction) keep their own handling in the overview.
var specs = {
    previewPlacement: {
        fallback: "in-place",
        options: [
            { label: "In place", value: "in-place" },
            { label: "Centered", value: "centered" }
        ]
    },
    windowFooterStyle: {
        fallback: "floating",
        options: [
            { label: "Floating", value: "floating" },
            { label: "Rail", value: "integrated" },
            { label: "Overlay", value: "overlay" },
            { label: "Centered", value: "centered" }
        ]
    },
    selectionStyle: {
        fallback: "outline",
        options: [
            { label: "Outline", value: "outline" },
            { label: "Lift", value: "lift" }
        ]
    },
    animationStyle: {
        fallback: "glide",
        options: [
            { label: "Glide", value: "glide" },
            { label: "Original", value: "original" },
            { label: "Fade", value: "fade" },
            { label: "Zoom", value: "zoom" },
            { label: "Slide", value: "slide" }
        ]
    },
    // Single-corner setting from before per-corner actions. Still read when no
    // corner has an action of its own, and kept in step for older versions;
    // see HotCorners.js.
    hotCornerPosition: {
        fallback: "top-left",
        options: [
            { label: "Top left", value: "top-left" },
            { label: "Top right", value: "top-right" },
            { label: "Bottom left", value: "bottom-left" },
            { label: "Bottom right", value: "bottom-right" }
        ]
    },
    // What each corner does. Read them through HotCorners.read(), which
    // applies the hotCornerPosition fallback; a plain read() ignores it.
    hotCornerTopLeft: { fallback: "off", options: cornerActionOptions() },
    hotCornerTopRight: { fallback: "off", options: cornerActionOptions() },
    hotCornerBottomLeft: { fallback: "off", options: cornerActionOptions() },
    hotCornerBottomRight: { fallback: "off", options: cornerActionOptions() },
    initialWorkspaceScope: {
        fallback: "all",
        options: [
            { label: "All workspaces", value: "all" },
            { label: "Current", value: "current" }
        ]
    },
    workspaceLabelStyle: {
        fallback: "full",
        options: [
            { label: "Full", value: "full" },
            { label: "Slot only", value: "slot" }
        ]
    },
    multiMonitorMode: {
        fallback: "mirrored",
        options: [
            { label: "All displays", description: "Windows from every display", value: "mirrored" },
            { label: "This display", description: "Only windows on this display", value: "per-monitor" },
            { label: "Each display", description: "Each display shows its own windows", value: "all-monitors" }
        ]
    },
    backgroundMode: {
        fallback: "desktop",
        options: [
            { label: "Desktop", value: "desktop" },
            { label: "Wallpaper", value: "wallpaper" }
        ]
    },
    backgroundBlur: { fallback: 4, min: 0, max: 20 },
    backgroundDim: { fallback: 6, min: 0, max: 90 },
    hotCornerDelay: { fallback: 0, min: 0, max: 1000 },
    hotCornerEnabled: { fallback: true },
    hotCornerAllDisplays: { fallback: false },
    hotCornerIgnoreFullscreen: { fallback: false },
    // What each trackpad gesture does, from the corners' actions; see
    // Gestures.js. Four fingers open Exposé as Mission Control and App Exposé
    // do on a Mac.
    gesture3Up: { fallback: "off", options: gestureActionOptions() },
    gesture4Up: { fallback: "all-windows", options: gestureActionOptions() },
    gesture3Down: { fallback: "off", options: gestureActionOptions() },
    gesture4Down: { fallback: "app-windows", options: gestureActionOptions() },
    gesture3Pinch: { fallback: "off", options: gestureActionOptions() },
    gesture4Pinch: { fallback: "off", options: gestureActionOptions() },
    gesture3Spread: { fallback: "off", options: gestureActionOptions() },
    gesture4Spread: { fallback: "off", options: gestureActionOptions() },
    // The swipe left and right, whose one action is Hyprland's swipe between
    // workspaces, at a percentage of Hyprland's speed.
    gesture3Side: { fallback: "off", options: sideActionOptions() },
    gesture4Side: { fallback: "off", options: sideActionOptions() },
    workspaceSwipeSpeed: { fallback: 100, min: 25, max: 200 },
    // Whether Omarchy's three-finger swipe between workspaces rests while
    // Exposé is open.
    pauseWorkspaceSwipes: { fallback: false },
    // Whether horizontal workspace swipes page between workspaces inside
    // Exposé while showing the current workspace.
    // Without a stored value, see Gestures.swipesInOverview.
    swipeWorkspacesInOverview: { fallback: false },
    livePreviews: { fallback: true },
    moveCursorToWindow: { fallback: true },
    // Whether a gesture that opens or closes the overview follows the fingers.
    gestureFollowsFingers: { fallback: true },
    minimizeFloatingOnTiledActivation: { fallback: false },
    showFooter: { fallback: true },
    closeButton: { fallback: false },
    closeButtonSide: {
        fallback: "right",
        options: [
            { label: "Left", value: "left" },
            { label: "Right", value: "right" }
        ]
    },
    specialWorkspaces: { fallback: true },
    workspaceStrip: { fallback: true },
    // Only applies while the workspace strip is shown.
    workspaceDrag: { fallback: true },
    workspaceStripIcons: { fallback: false },
    // Slots 1 to this many always show in the strip, existing or not; 0 shows
    // only the workspaces Hyprland has.
    workspaceStripMinimum: { fallback: 0, min: 0, max: 10 },
    reorderWindows: { fallback: true }
};

function spec(name) {
    var found = specs[name];
    if (!found)
        throw new Error("unknown setting " + name);
    return found;
}

function isEnum(name) { return Array.isArray(spec(name).options); }
function isInteger(name) { return spec(name).min !== undefined; }

function options(name) { return spec(name).options; }

function values(name) {
    return options(name).map(function (option) { return option.value; });
}

function clamp(name, numeric) {
    var s = spec(name);
    return Math.max(s.min, Math.min(s.max, Math.round(numeric)));
}

// The stored value as the overview uses it: anything missing or invalid reads
// as the fallback. A boolean whose fallback is true is only off when stored as
// false; one whose fallback is false is only on when stored as true.
function read(entry, name) {
    var s = spec(name);
    var raw = entry ? entry[name] : undefined;
    if (isEnum(name)) {
        var text = String(raw);
        return values(name).indexOf(text) !== -1 ? text : s.fallback;
    }
    if (isInteger(name)) {
        var numeric = raw === null || raw === undefined ? NaN : Number(raw);
        return isFinite(numeric) ? clamp(name, numeric) : s.fallback;
    }
    return s.fallback ? raw !== false : raw === true;
}

// The value a setter stores. An unusable number keeps the current value
// rather than resetting to the fallback.
function normalize(name, value, current) {
    if (isEnum(name)) {
        var text = String(value);
        return values(name).indexOf(text) !== -1 ? text : spec(name).fallback;
    }
    if (isInteger(name)) {
        var numeric = Number(value);
        return isFinite(numeric) ? clamp(name, numeric) : current;
    }
    return value === true;
}

// IPC rejection text derived from the option list it validates against.
function expectedOneOf(list) {
    if (list.length === 1)
        return "expected " + list[0];
    var head = list.slice(0, -1).join(", ");
    return "expected " + head + (list.length > 2 ? ", or " : " or ") + list[list.length - 1];
}

// IPC arguments: enums must name an option and booleans are "on"/"off".
// Integers pass through; normalize() clamps them or keeps the current value.
// Returns { value } or { error }.
function parseIpc(name, text) {
    if (isEnum(name))
        return values(name).indexOf(text) !== -1 ? { value: text } : { error: expectedOneOf(values(name)) };
    if (isInteger(name))
        return { value: text };
    if (text === "on" || text === "off")
        return { value: text === "on" };
    return { error: "expected on or off" };
}
