.pragma library

function normalize(value) {
    var result = String(value === undefined || value === null ? "" : value).trim().toLowerCase();
    return result.slice(-8) === ".desktop" ? result.slice(0, -8) : result;
}

function identityFor(toplevel) {
    var ipc = toplevel && toplevel.lastIpcObject ? toplevel.lastIpcObject : {};
    var wayland = toplevel && toplevel.wayland ? toplevel.wayland : null;
    var appId = normalize(wayland && wayland.appId);
    var windowClass = normalize(ipc.class);
    var initialClass = normalize(ipc.initialClass);
    var candidates = [];

    function add(candidate) {
        if (candidate && candidates.indexOf(candidate) === -1)
            candidates.push(candidate);
    }

    add(appId);
    add(windowClass);
    add(initialClass);
    return {
        key: [appId, windowClass, initialClass].join("|"),
        candidates: candidates
    };
}

function buildIndex(entries) {
    var byId = Object.create(null);
    var byStartupClass = Object.create(null);
    var byName = Object.create(null);
    var list = entries || [];

    for (var index = 0; index < list.length; index++) {
        var entry = list[index];
        if (!entry || entry.noDisplay)
            continue;
        var idKey = normalize(entry.id);
        if (!(idKey in byId))
            byId[idKey] = entry;
        var startupKey = normalize(entry.startupClass);
        if (!(startupKey in byStartupClass))
            byStartupClass[startupKey] = entry;
        var nameKey = normalize(entry.name);
        if (!(nameKey in byName))
            byName[nameKey] = entry;
        else if (byName[nameKey] && String(byName[nameKey].icon || "") !== String(entry.icon || ""))
            byName[nameKey] = null;
    }

    return {
        byId: byId,
        byStartupClass: byStartupClass,
        byName: byName
    };
}

function findInIndex(index, candidates) {
    if (!index || !candidates || !candidates.length)
        return null;

    var normalized = [];
    for (var i = 0; i < candidates.length; i++)
        normalized.push(normalize(candidates[i]));

    for (var idIndex = 0; idIndex < normalized.length; idIndex++) {
        var idKey = normalized[idIndex];
        if (idKey in index.byId)
            return index.byId[idKey];
    }

    for (var startupIndex = 0; startupIndex < normalized.length; startupIndex++) {
        var startupKey = normalized[startupIndex];
        if (startupKey in index.byStartupClass)
            return index.byStartupClass[startupKey];
    }

    for (var nameIndex = 0; nameIndex < normalized.length; nameIndex++) {
        var nameKey = normalized[nameIndex];
        if (nameKey in index.byName && index.byName[nameKey])
            return index.byName[nameKey];
    }

    return null;
}

function findEntry(entries, candidates) {
    return findInIndex(buildIndex(entries), candidates);
}
