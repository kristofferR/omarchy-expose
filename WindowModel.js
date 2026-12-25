.pragma library

// The window's Hyprland object. Where a function takes `ipc`, it reads that
// object instead when given, such as a copy taken at the last update.
function ipcFor(toplevel, ipc) {
    var value = ipc || (toplevel && toplevel.lastIpcObject);
    return value && typeof value === "object" ? value : {};
}

function waylandFor(toplevel) {
    return toplevel && toplevel.wayland ? toplevel.wayland : null;
}

function appIdFor(toplevel, ipc) {
    var wayland = waylandFor(toplevel);
    if (wayland && wayland.appId)
        return String(wayland.appId);
    var info = ipcFor(toplevel, ipc);
    return String(info.class || info.initialClass || "");
}

// The identity App windows compares: the app id, ignoring case. Titles never
// take part, so a window titled after another app cannot join its group.
function appKeyFor(toplevel, ipc) {
    return appIdFor(toplevel, ipc).toLowerCase();
}

// App keys from app ids separated by commas, such as "org.gnome.Nautilus,
// thunar", in order and without repeats.
function appKeysFrom(appIds) {
    var keys = [];
    String(appIds || "").split(",").forEach(function (appId) {
        var key = appId.trim().toLowerCase();
        if (key && keys.indexOf(key) === -1)
            keys.push(key);
    });
    return keys;
}

function matchesApp(toplevel, appKeys, ipc) {
    return appKeys.indexOf(appKeyFor(toplevel, ipc)) !== -1;
}

function addressFor(toplevel) {
    var address = String((toplevel && toplevel.address) || "");
    return /^[0-9a-fA-F]+$/.test(address) ? "0x" + address : "";
}

// A window's key in lookups: the object itself, by the pointer its string form
// names, such as "HyprlandToplevel(0x5563…)". Reading it ties no binding to
// the window, as reading its address would: Quickshell announces every
// window's address again on each refresh. A plain object has no pointer and
// goes by its address. Qt's JS Map and Set compare keys one by one, so a
// lookup through them costs as much as indexOf; an object's keys are hashed.
function keyFor(toplevel) {
    // A window Quickshell has deleted, still held in an older list, has no
    // string form left and matches no window.
    if (!toplevel || typeof toplevel.toString !== "function")
        return "";
    var pointer = /\(0x[0-9a-fA-F]+/.exec(String(toplevel));
    return pointer ? pointer[0] : String(toplevel.address || "");
}

// Each window's value by key; the window itself without `valueFor`, for has().
function byWindow(toplevels, valueFor) {
    var result = {};
    for (var index = 0; index < toplevels.length; index++) {
        var top = toplevels[index];
        result[keyFor(top)] = valueFor ? valueFor(top, index) : top;
    }
    return result;
}

function has(windows, toplevel) {
    return Boolean(toplevel) && windows[keyFor(toplevel)] === toplevel;
}

function isEligible(toplevel) {
    return Boolean(waylandFor(toplevel)) && ipcFor(toplevel).mapped !== false;
}

function workspaceName(toplevel) {
    var workspace = toplevel && toplevel.workspace ? toplevel.workspace : null;
    return workspace ? String(workspace.name || workspace.id || "—") : "—";
}

// Omarchy parks windows minimized to the dock here.
var MINIMIZED_WORKSPACE = "special:minimized";

// Mirror the live Hyprland check in prepareActivationBeforeDismiss for Glide,
// which prepares its exit before the move is reflected in the IPC model.
function willMinimizeForTiledActivation(candidate, chosen, restoreWorkspaceId) {
    if (!chosen.workspace || chosen.floating !== false || !candidate.workspace)
        return false;
    var workspaceId = chosen.workspace.name === MINIMIZED_WORKSPACE
        ? restoreWorkspaceId : Number(chosen.workspace.id);
    return workspaceId >= 1 && Number(candidate.workspace.id) === workspaceId
        && candidate.floating === true && candidate.pinned !== true
        && candidate.pid !== chosen.pid && !/^[Xx]dg-desktop-portal/.test(candidate.class || "");
}

function isMinimized(toplevel) {
    var workspace = toplevel && toplevel.workspace ? toplevel.workspace : null;
    return Boolean(workspace) && String(workspace.name || "") === MINIMIZED_WORKSPACE;
}

// The id of the workspace a window minimized to the dock left, from the tag
// Omarchy's minimize command gives it, or 0 when that is not known.
function minimizedFromId(toplevel, ipc) {
    if (!isMinimized(toplevel))
        return 0;
    var tags = ipcFor(toplevel, ipc).tags || [];
    for (var index = 0; index < tags.length; index++) {
        var match = /^omarchy-minimized-from-([1-9]\d*)$/.exec(String(tags[index]));
        if (match)
            return Number(match[1]);
    }
    return 0;
}

// The scratchpad or another special workspace, other than the dock's.
function isOnSpecialWorkspace(toplevel) {
    return workspaceName(toplevel).indexOf("special:") === 0 && !isMinimized(toplevel);
}

// Omarchy gives every monitor its own block of ten workspaces (1-10, 11-20, ...)
// and the bar numbers each block 1-10, so numeric names print their slot.
// Workspace names are otherwise free-form. Plugins that give every monitor its
// own set name them "<monitor description>:<slot>", which is far too wide for a
// card footer, so "slot" keeps the trailing slot number. Anything else, including
// "special:scratchpad", is returned unchanged.
function formatWorkspaceLabel(name, style) {
    var text = String(name === null || name === undefined ? "" : name);
    if (text === MINIMIZED_WORKSPACE)
        return "Minimized";
    if (/^[1-9]\d*$/.test(text))
        return String((Number(text) - 1) % 10 + 1);
    if (style !== "slot" || text.indexOf("special:") === 0)
        return text;
    var match = text.match(/^.+:(\d+)$/);
    return match ? match[1] : text;
}

function isOnScreen(toplevel, screenName, perMonitor) {
    if (!perMonitor)
        return true;
    var monitor = toplevel && toplevel.monitor ? toplevel.monitor : null;
    return Boolean(monitor) && String(monitor.name || "") === String(screenName || "");
}

// A display's place on the desktop in logical pixels, from Hyprland's monitor
// object, or null while Hyprland has not reported it. Its size is in physical
// pixels before rotation and scaling.
function monitorRect(monitor) {
    var x = Number(monitor && monitor.x);
    var y = Number(monitor && monitor.y);
    var width = Number(monitor && monitor.width);
    var height = Number(monitor && monitor.height);
    var scale = Number(monitor && monitor.scale) || 1;
    if (!isFinite(x) || !isFinite(y) || !(width > 0) || !(height > 0))
        return null;
    // Odd transforms turn the display a quarter.
    var turned = Number(monitor.transform) % 2 === 1;
    return {
        x: x,
        y: y,
        width: (turned ? height : width) / scale,
        height: (turned ? width : height) / scale
    };
}

// Whether a window lies wholly outside every display, where Hyprland draws it
// nowhere, so it can be neither captured nor seen. Hyprland can leave floating
// windows there when displays are unplugged and plugged back in. `monitors` are
// Hyprland's monitor objects; while any display's place is unknown, or the
// window's, no window counts as off screen.
function isOffScreen(toplevel, monitors) {
    var ipc = ipcFor(toplevel);
    var at = ipc.at || [];
    var size = ipc.size || [];
    var x = Number(at[0]);
    var y = Number(at[1]);
    var width = Number(size[0]);
    var height = Number(size[1]);
    if (!isFinite(x) || !isFinite(y) || !(width > 0) || !(height > 0) || !monitors || monitors.length === 0)
        return false;
    for (var index = 0; index < monitors.length; index++) {
        var rect = monitorRect(monitors[index]);
        if (!rect)
            return false;
        if (x < rect.x + rect.width && rect.x < x + width && y < rect.y + rect.height && rect.y < y + height)
            return false;
    }
    return true;
}

// A pinned window shows on every workspace and belongs to none.
function isPinned(toplevel, ipc) {
    return ipcFor(toplevel, ipc).pinned === true;
}

// A window minimized to the dock still belongs to the workspace it left.
function isOnWorkspace(toplevel, workspace, ipc) {
    var toplevelWorkspace = toplevel && toplevel.workspace ? toplevel.workspace : null;
    if (!toplevelWorkspace || !workspace)
        return false;
    if (isPinned(toplevel, ipc) || toplevelWorkspace === workspace)
        return true;
    var minimizedFrom = minimizedFromId(toplevel, ipc);
    if (minimizedFrom)
        return minimizedFrom === Number(workspace.id);

    var toplevelId = Number(toplevelWorkspace.id);
    var workspaceId = Number(workspace.id);
    if (isFinite(toplevelId) && isFinite(workspaceId) && toplevelId !== 0 && workspaceId !== 0)
        return toplevelId === workspaceId;

    var workspaceName = String(workspace.name || "");
    return Boolean(workspaceName) && String(toplevelWorkspace.name || "") === workspaceName;
}

function aspectRatioFor(toplevel) {
    var size = ipcFor(toplevel).size || [];
    var width = Number(size[0]);
    var height = Number(size[1]);
    if (size.length < 2 || !isFinite(width) || !isFinite(height) || width <= 0 || height <= 0)
        return 1.6;
    var ratio = width / height;
    return isFinite(ratio) && ratio > 0 ? ratio : 1.6;
}

function searchTextFor(toplevel, ipc) {
    var info = ipcFor(toplevel, ipc);
    return (appIdFor(toplevel, info) + " " + String(info.class || "") + " "
        + String(info.initialClass || "") + " " + String((toplevel && toplevel.title) || "")).toLowerCase();
}

// The window Hyprland focused last, by focus history; null when none is known.
function mostRecent(toplevels) {
    for (var index = 0; index < toplevels.length; index++)
        if (ipcFor(toplevels[index]).focusHistoryID === 0)
            return toplevels[index];
    return null;
}

// What Enter opens: the chosen window while it is listed, else the window the
// overview was opened from, else the first listed window.
function selectionFor(listed, selected, origin) {
    if (selected && listed.indexOf(selected) !== -1)
        return selected;
    if (origin && listed.indexOf(origin) !== -1)
        return origin;
    return listed.length ? listed[0] : null;
}

// The window to select after windows close: the selection while it is still
// listed, else the window that took its place, so Shift+Q can close several
// windows in a row.
function successorFor(previous, listed, selected) {
    if (!selected || listed.indexOf(selected) !== -1)
        return selected;
    var index = previous.indexOf(selected);
    if (index < 0 || !listed.length)
        return null;
    return listed[Math.min(index, listed.length - 1)];
}
