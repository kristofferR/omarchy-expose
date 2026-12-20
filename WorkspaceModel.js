.pragma library
.import "WindowModel.js" as WindowModel

// Omarchy gives every monitor its own block of ten workspace ids (1-10, 11-20,
// ...), and Super+N goes to slot N of the focused monitor's block.
var SLOTS = 10;

function isNumbered(workspace) {
    return Boolean(workspace) && Number(workspace.id) > 0;
}

// The numbered workspaces on a monitor, in id order. Special workspaces such as
// the scratchpad and the dock's minimized windows are left out.
function stripWorkspaces(workspaces, monitorName) {
    var wanted = String(monitorName || "");
    var result = [];
    for (var index = 0; index < workspaces.length; index++) {
        var workspace = workspaces[index];
        if (isNumbered(workspace) && workspace.monitor && String(workspace.monitor.name || "") === wanted)
            result.push(workspace);
    }
    return result.sort(function (left, right) { return Number(left.id) - Number(right.id); });
}

// A workspace added with + while the overview is open. Hyprland removes an
// empty workspace that is not shown, so until a window is moved there it
// exists only in the strip.
function placeholder(id, monitorName) {
    return { id: id, name: String(id), monitor: { name: String(monitorName || "") }, placeholder: true };
}

// The first `minimum` slots of a display's block as placeholders, so the strip
// always shows them, as the bar does, whether or not Hyprland has them yet.
// Ones that exist are dropped by withPlaceholders. `cache` keeps one object per
// display and id, so the strip keeps their thumbnails across updates.
function minimumPlaceholders(minimum, block, monitorName, cache) {
    var count = Math.max(0, Math.min(SLOTS, Math.floor(Number(minimum) || 0)));
    var name = String(monitorName || "");
    var result = [];
    for (var slot = 1; slot <= count; slot++) {
        var id = slotId(block, slot);
        var key = name + ":" + id;
        if (!cache[key])
            cache[key] = placeholder(id, name);
        result.push(cache[key]);
    }
    return result;
}

// How near a dragged card's pointer is to the strip above the grid: 0 at
// `range` or more below the strip's bottom edge, rising smoothly to 1 at the
// edge and over the strip.
function stripApproach(pointerY, stripBottom, range) {
    var span = Math.max(1, Number(range) || 0);
    var t = Math.max(0, Math.min(1, 1 - (Number(pointerY) - Number(stripBottom)) / span));
    return t * t * (3 - 2 * t);
}

// The strip's workspaces with the added ones that do not exist yet, in id
// order. The same objects come back each time, so thumbnails are kept.
function withPlaceholders(workspaces, added, monitorName) {
    var result = workspaces.slice();
    var ids = workspaces.map(function (workspace) { return Number(workspace.id); });
    for (var index = 0; index < added.length; index++) {
        var extra = added[index];
        if (extra.monitor.name === String(monitorName || "") && ids.indexOf(Number(extra.id)) === -1) {
            result.push(extra);
            ids.push(Number(extra.id));
        }
    }
    return result.sort(function (left, right) { return Number(left.id) - Number(right.id); });
}

// A monitor's block from Omarchy's state file, whose lines read
// "<block>\t<connector>\t<identity>". Without an entry, the block of the
// monitor's active workspace stands in.
function blockFor(stateText, monitorName, activeId) {
    var lines = String(stateText || "").split("\n");
    for (var index = 0; index < lines.length; index++) {
        var fields = lines[index].split("\t");
        if (fields.length >= 2 && fields[1] === String(monitorName || "") && /^\d+$/.test(fields[0]))
            return Number(fields[0]);
    }
    var id = Number(activeId);
    return id >= 1 ? Math.floor((id - 1) / SLOTS) : 0;
}

// The workspace id of a slot (1-10) in a block.
function slotId(block, slot) {
    return block * SLOTS + slot;
}

// Where a new workspace goes, as Omarchy picks it: after the highest one in the
// block, else in the first gap. -1 when all ten exist.
function newWorkspaceId(existingIds, block) {
    var first = block * SLOTS + 1;
    var last = block * SLOTS + SLOTS;
    var highest = first - 1;
    for (var index = 0; index < existingIds.length; index++) {
        var id = Number(existingIds[index]);
        if (id >= first && id <= last && id > highest)
            highest = id;
    }
    if (highest < last)
        return highest + 1;
    for (var gap = first; gap <= last; gap++)
        if (existingIds.indexOf(gap) === -1)
            return gap;
    return -1;
}

// The slot a number-row key picks, 1-9 and 0 for 10, or 0 for any other key.
// Omarchy binds these by key position, so layouts that need Shift for digits
// still reach them; scan codes 10-19 are that row.
function slotForKey(key, scanCode) {
    var code = Number(scanCode);
    if (code >= 10 && code <= 19)
        return code - 9;
    if (key >= 0x30 && key <= 0x39)
        return key === 0x30 ? 10 : key - 0x30;
    return 0;
}

// The windows each workspace thumbnail draws, by workspace id, from one pass
// over the windows. Grouped windows other than the group's visible one are
// hidden. `ipcs`, when given, holds the windows' Hyprland objects by
// WindowModel.keyFor as of the overview's last update, and is read instead of
// the windows' own: a refresh reports every window on its own, and reading the
// live objects would regroup once for each. A window new since that update
// counts as shown until the next one.
function windowsByWorkspace(toplevels, ipcs) {
    var result = {};
    for (var index = 0; index < toplevels.length; index++) {
        var top = toplevels[index];
        var workspace = top && top.workspace ? top.workspace : null;
        // Only numbered workspaces have thumbnails.
        if (!isNumbered(workspace))
            continue;
        var ipc = ipcs ? ipcs[WindowModel.keyFor(top)] : top.lastIpcObject;
        if (ipc && ipc.hidden === true)
            continue;
        var id = Number(workspace.id);
        if (result[id])
            result[id].push(top);
        else
            result[id] = [top];
    }
    return result;
}

// Stacking within a thumbnail, as on screen: fullscreen over floating over
// tiled, and the most recently focused window on top within each.
function stackLevel(ipc) {
    var history = Number(ipc && ipc.focusHistoryID);
    var recency = 500 - Math.min(499, isFinite(history) && history >= 0 ? history : 499);
    if (ipc && Number(ipc.fullscreen) > 0)
        return 2000 + recency;
    return (ipc && ipc.floating ? 1000 : 0) + recency;
}

// Thumbnail height that fits the strip's available width, clamped between min
// and max. Shared between WorkspaceStrip and Overview's deferred loader so the
// reserved height matches the loaded strip to the pixel.
function stripThumbHeight(availableWidth, workspaceCount, canAdd, aspect, gap, minHeight, maxHeight) {
    var count = Math.max(0, Number(workspaceCount) || 0);
    var extra = canAdd ? 1 : 0;
    var gaps = gap * Math.max(0, count + extra - 1);
    var units = count * aspect + extra;
    var fit = units > 0 ? (availableWidth - gaps) / units : maxHeight;
    return Math.max(minHeight, Math.min(maxHeight, fit));
}

function stripHeight(availableWidth, workspaceCount, canAdd, displayWidth, displayHeight, displayCount, gap, labelHeight, minHeight, maxHeight, displayTileHeight) {
    var aspect = displayWidth > 0 && displayHeight > 0 ? displayWidth / displayHeight : 16 / 9;
    var displayRow = displayCount > 1 ? displayTileHeight + gap : 0;
    return displayRow + stripThumbHeight(availableWidth, workspaceCount, canAdd, aspect, gap, minHeight, maxHeight) + labelHeight;
}
