.pragma library

// The Glide animation, after Mission Control: every window on screen travels
// from where it really is to its place in the grid, all on one curve, and
// travels back on closing. Windows that are not on screen (another workspace,
// minimized) grow into place instead of flying in from nowhere.

// What tells one workspace from another in Hyprland's IPC: its address since
// Hyprland 0.57 (a numbered workspace's id, any other's name; only numbered
// ones still carry an id), and its id before that. The name comes last, as
// two workspaces can be renamed alike.
function workspaceKey(workspace) {
    if (!workspace)
        return "";
    var parts = [workspace.address, workspace.id, workspace.name];
    for (var index = 0; index < parts.length; index++)
        if (parts[index] !== undefined && parts[index] !== null && String(parts[index]) !== "")
            return String(parts[index]);
    return "";
}

// Where the window is drawn on its display, in display-local coordinates, or
// null when it is not on screen there. `ipc` is the window's Hyprland client
// object and `monitorIpc` the display's monitor object. `landingWorkspace` is
// the key of the workspace the display is about to show, when the overview
// closes onto another one than it shows now.
function startRect(ipc, monitorIpc, landingWorkspace) {
    if (!ipc || !monitorIpc || ipc.hidden === true || ipc.mapped === false)
        return null;
    var at = ipc.at;
    var size = ipc.size;
    if (!at || !size || at.length < 2 || size.length < 2)
        return null;
    var width = Number(size[0]);
    var height = Number(size[1]);
    if (!(width > 0) || !(height > 0))
        return null;
    var workspace = workspaceKey(ipc.workspace);
    var active = landingWorkspace ? String(landingWorkspace) : workspaceKey(monitorIpc.activeWorkspace);
    // No special workspace shown reads as an empty address, or as id 0 before
    // Hyprland 0.57.
    var special = workspaceKey(monitorIpc.specialWorkspace);
    // A pinned window shows on every workspace of its display.
    var shown = ipc.pinned === true || workspace === active || (special !== "" && special !== "0" && workspace === special);
    if (workspace === "" || !shown)
        return null;
    if (ipc.monitor !== undefined && monitorIpc.id !== undefined && Number(ipc.monitor) !== Number(monitorIpc.id))
        return null;
    return {
        x: Number(at[0]) - Number(monitorIpc.x || 0),
        y: Number(at[1]) - Number(monitorIpc.y || 0),
        width: width,
        height: height
    };
}

// Scale a window grows from when it has no place on screen.
var growFrom = 0.9;

// The rectangle a preview is drawn in at `progress` (0 on the desktop, 1 in
// the grid), between `start` (or growing in place without one) and `final`.
function rectAt(start, final, progress) {
    var p = Math.max(0, Math.min(1, Number(progress)));
    if (!start) {
        var k = growFrom + (1 - growFrom) * p;
        var width = final.width * k;
        var height = final.height * k;
        return {
            x: final.x + (final.width - width) / 2,
            y: final.y + (final.height - height) / 2,
            width: width,
            height: height
        };
    }
    return {
        x: start.x + (final.x - start.x) * p,
        y: start.y + (final.y - start.y) * p,
        width: start.width + (final.width - start.width) * p,
        height: start.height + (final.height - start.height) * p
    };
}

function smoothstep(edge0, edge1, value) {
    var t = Math.max(0, Math.min(1, (value - edge0) / (edge1 - edge0)));
    return t * t * (3 - 2 * t);
}

// Below this progress a closing's cover starts to leave. On the ease-out tail
// of the closing curve, 0.008 still gives ~85 ms for the cover to fade out
// while keeping landing previews within a couple of pixels of their desktop
// borders so real windows do not peek out beside them.
var coverClosingEdge = 0.008;

// The backdrop that covers the desktop behind the previews. The previews are
// opaque from the first frame and lie exactly on their windows, so the real
// windows only show where a preview has moved off them; the backdrop covers
// them quickly on opening, and stays until the previews have landed on
// closing, so a window is never seen twice in flight.
function coverOpacity(progress, opening) {
    return smoothstep(0, opening ? 0.15 : coverClosingEdge, progress);
}

// How much of the cover's blur and dim shows. They used to leave with the
// cover, in the last moments of a closing, and popped away. They fade over the
// flight instead and are gone by the time the cover starts to leave, so it
// leaves looking like the desktop's own wallpaper. Progress eases out, covering
// most of its way at the start; the root spreads the fade about evenly.
function backdropStrength(progress) {
    var p = Math.max(0, Math.min(1, Number(progress)));
    return Math.sqrt(Math.max(0, (p - coverClosingEdge) / (1 - coverClosingEdge)));
}

// Titles, borders, and buttons appear only as the previews land.
function chromeOpacity(progress) {
    return smoothstep(0.65, 1, progress);
}

// Opacity of a preview without a place on screen.
function growOpacity(progress) {
    return smoothstep(0, 0.6, progress);
}

// Stacking while the previews overlap their windows: floating and fullscreen
// windows above tiled ones, and within each, the most recently focused on top.
// A chosen floating preview stays over the other cards even if it has no
// landing rectangle. Choosing a tile keeps it below the raised windows.
function stackZ(ipc, chosen, lands) {
    if (chosen && ipc && ipc.floating === true)
        return 5;
    var raised = ipc && (ipc.floating === true || Number(ipc.fullscreen || 0) > 0) ? 1 : 0;
    var history = ipc && isFinite(Number(ipc.focusHistoryID)) ? Number(ipc.focusHistoryID) : 899;
    return (lands ? 2 : 0) + raised + (chosen ? 0.95 : 0.9 - Math.max(0, Math.min(899, history)) / 1000);
}
