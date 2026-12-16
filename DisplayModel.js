.pragma library

function usesOwnWindows(mode) {
    return mode === "per-monitor" || mode === "all-monitors";
}

function mountedScreens(screens, selectedScreen, mode, mounted) {
    if (!mounted)
        return [];
    if (mode !== "all-monitors")
        return selectedScreen ? [selectedScreen] : [];

    var result = [];
    for (var index = 0; index < screens.length; index++)
        if (screens[index])
            result.push(screens[index]);
    return result;
}

function backdropScreens(screens, selectedScreen, mode, mounted) {
    if (!mounted || mode === "all-monitors")
        return [];

    var result = [];
    for (var index = 0; index < screens.length; index++)
        if (screens[index] && screens[index] !== selectedScreen)
            result.push(screens[index]);
    return result;
}

function keyboardTargets(instances) {
    for (var index = 0; index < instances.length; index++)
        if (instances[index] && instances[index].acceptsKeyboard)
            return instances[index].keyboardTargets;
    return [];
}

// Tracks when a frame that synced after surfaceConfigured became true has
// swapped. Two Qt.callLater hops drain Qt's posted event queue past any
// pre-configure afterSynchronizing signals even when an earlier
// QQmlDelayedCallQueue event is already pending, and frames aborted before
// sync (such as an out-of-date swapchain) leave no stale state behind.
// Phases: 0=idle, 1=drainHop1, 2=drainHop2, 3=waitSync, 4=waitSwap, 5=done.
function createFrameTracker() {
    return {
        phase: 0,
        token: 0
    };
}

function setFrameConfigured(tracker, configured) {
    tracker.token++;
    tracker.phase = configured ? 1 : 0;
    return configured ? tracker.token : 0;
}

function resetFrameTracker(tracker) {
    tracker.token++;
    if (tracker.phase > 0 && tracker.phase < 5) {
        tracker.phase = 1;
        return tracker.token;
    }
    return 0;
}

// Advances drainHop1 -> drainHop2 -> waitSync for the matching token.
// Returns 2 to schedule the second hop, 3 once pre-configure events are
// drained and the caller should request a frame update, or 0 if stale.
function advanceFrameDrain(tracker, token) {
    if (tracker.token !== token)
        return 0;
    if (tracker.phase === 1) {
        tracker.phase = 2;
        return 2;
    }
    if (tracker.phase === 2) {
        tracker.phase = 3;
        return 3;
    }
    return 0;
}

function recordFrameSynchronized(tracker) {
    if (tracker.phase === 3)
        tracker.phase = 4;
}

function recordFrameSwapped(tracker) {
    if (tracker.phase !== 4)
        return false;
    tracker.phase = 5;
    return true;
}
