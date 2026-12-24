.pragma library
.import "WindowModel.js" as WindowModel

// Paces live ScreencopyView captures so idle previews do not drive a
// self-feeding full-refresh-rate redraw loop.
//
// Why the loop happens:
//   ScreencopyView.live asks Hyprland for the next frame inside updatePaintNode
//   before the overview window commits its own Wayland buffer. Hyprland answers
//   every pending window capture on the next output commit, including the
//   overview's own commit, which marks the ScreencopyView dirty again.
//
// How pacing breaks it:
//   - While previews are visibly moving (detected by comparing tiny snapshots
//     of the WindowCapture items themselves), keep `live: true` at full native
//     refresh rate with zero dropped frames.
//   - Once two snapshots match, drop `live: false`, wait until Hyprland has
//     presented the overview's own last swap (`settleDelayMs`), then arm one
//     passive `captureFrame()` per visible-workspace window. Because Hyprland's
//     session stays warm for 500 ms (`m_shareStopTimer`), arming within that
//     window sets `m_isFirst = false` and damages nothing until a real output
//     commit occurs.
//   - When armed captures receive consecutive quick answers, compare tiny
//     snapshots of the visible-workspace captures *before* flipping `live: true`
//     so external compositor redraws (bar widgets, notifications, software
//     cursors) never trigger a full-refresh-rate spin.
//   - Windows on inactive workspaces do not damage their monitor in Hyprland,
//     so when any are visible, poll only those off-workspace captures at a low
//     rate (`OFF_POLL_INTERVAL_MS`) and promote back to `live: true` if any of
//     their pixels changed.

var PHASE_INACTIVE = "inactive";
var PHASE_SETTLING = "settling";
var PHASE_LIVE = "live";
var PHASE_COOLING = "cooling";
var PHASE_ARMED = "armed";
var PHASE_VERIFY = "verify";
var PHASE_OFF_POLL = "off-poll";

var LIVE_INITIAL_CHECK_MS = 200;
var LIVE_STEADY_CHECK_MS = 2000;
var LIVE_SAMPLE_GAP_MS = 250;
var QUICK_ANSWER_MS = 180;
var MAX_VERIFY_HITS = 3;
// Hyprland marks a screenshare session stale after 500 ms without a copy, which
// causes the next capture request to force a monitor damage frame (`m_isFirst`).
var HYPRLAND_SHARE_TIMEOUT_MS = 450;
var PROMOTE_COOLDOWN_MS = 2000;
var POINTER_QUIET_MS = 120;
var OFF_POLL_INTERVAL_MS = 1200;
var OFF_POLL_CAPTURE_SETTLE_MS = 30;
var OFF_POLL_TIMEOUT_MS = 400;

// Wait at least ~2.5 vblanks + scheduling slack so Hyprland's async DRM
// presentation (`onPresented` -> `onOutputCommit`) has finished for the
// overview's own last frameSwapped, while staying well under Hyprland's 500 ms
// session idle timeout.
function settleDelayMs(refreshRateHz) {
    var hz = Number(refreshRateHz);
    if (!isFinite(hz) || hz <= 0)
        hz = 60;
    var delay = Math.ceil(2500 / hz) + 15;
    return Math.max(45, Math.min(250, delay));
}

// Whether a window currently sits on a visible workspace of its monitor, where
// its Wayland surface commits damage that monitor and wake armed captures.
function isVisibleOnMonitor(toplevel, monitors, shownSpecials, ipc) {
    if (!toplevel)
        return false;
    var info = WindowModel.ipcFor(toplevel, ipc);
    if (info.pinned === true)
        return true;

    var ws = toplevel.workspace || null;
    var wsName = ws && ws.name !== undefined
        ? String(ws.name || "")
        : String((info.workspace && info.workspace.name) || "");
    if (wsName === WindowModel.MINIMIZED_WORKSPACE)
        return false;

    var wsId = ws && ws.id !== undefined
        ? Number(ws.id)
        : Number(info.workspace && info.workspace.id);

    var monitor = findMonitor(toplevel, monitors, info);
    if (!monitor)
        return false;

    if (wsName.indexOf("special:") === 0) {
        var monitorName = String(monitor.name || "");
        var shown = "";
        if (shownSpecials && Object.prototype.hasOwnProperty.call(shownSpecials, monitorName)) {
            shown = String(shownSpecials[monitorName] || "");
        } else {
            var monIpc = monitor.lastIpcObject || monitor;
            var spec = monIpc && monIpc.specialWorkspace ? monIpc.specialWorkspace : null;
            shown = spec ? String(spec.name || "") : "";
        }
        return shown !== "" && shown === wsName;
    }

    var activeWs = monitor.activeWorkspace
        || (monitor.lastIpcObject && monitor.lastIpcObject.activeWorkspace)
        || null;
    var activeId = activeWs ? Number(activeWs.id) : NaN;
    if (isFinite(wsId) && wsId !== 0 && isFinite(activeId) && activeId !== 0)
        return wsId === activeId;
    var activeName = activeWs ? String(activeWs.name || "") : "";
    return Boolean(wsName) && wsName === activeName;
}

function findMonitor(toplevel, monitors, info) {
    var list = monitors || [];
    var monObj = toplevel.monitor || null;
    var wantedName = monObj && monObj.name ? String(monObj.name) : "";
    var wantedId = info && info.monitor !== undefined && info.monitor !== null ? Number(info.monitor) : NaN;

    for (var i = 0; i < list.length; i++) {
        var m = list[i];
        if (!m)
            continue;
        if (wantedName && String(m.name || "") === wantedName)
            return m;
        if (!wantedName && isFinite(wantedId) && Number(m.id) === wantedId)
            return m;
    }
    return monObj;
}

function numOrNaN(v) {
    return v === null || v === undefined || v === "" ? NaN : Number(v);
}

function sameNum(a, b) {
    var na = numOrNaN(a);
    var nb = numOrNaN(b);
    return na === nb || (isNaN(na) && isNaN(nb));
}

// Whether any window's placement, size, workspace, monitor, or state changed
// between two sessionIpc snapshots. Ignores title-only or focus-history updates
// so external plugins polling Hyprland.refreshToplevels() cannot wake live mode.
function ipcLayoutChanged(previousIpc, nextIpc) {
    if (!previousIpc || !nextIpc)
        return false;
    var prevKeys = Object.keys(previousIpc);
    var nextKeys = Object.keys(nextIpc);
    if (prevKeys.length !== nextKeys.length)
        return true;
    for (var i = 0; i < nextKeys.length; i++) {
        var key = nextKeys[i];
        if (!Object.prototype.hasOwnProperty.call(previousIpc, key))
            return true;
        var a = previousIpc[key] || {};
        var b = nextIpc[key] || {};
        var aSize = a.size || [];
        var bSize = b.size || [];
        var aAt = a.at || [];
        var bAt = b.at || [];
        var aWs = a.workspace || {};
        var bWs = b.workspace || {};
        if (!sameNum(aSize[0], bSize[0])
                || !sameNum(aSize[1], bSize[1])
                || !sameNum(aAt[0], bAt[0])
                || !sameNum(aAt[1], bAt[1])
                || !sameNum(aWs.id, bWs.id)
                || String(aWs.name || "") !== String(bWs.name || "")
                || !sameNum(a.monitor, b.monitor)
                || Boolean(a.floating) !== Boolean(b.floating)
                || Boolean(a.pinned) !== Boolean(b.pinned)
                || !sameNum(a.fullscreen || 0, b.fullscreen || 0))
            return true;
    }
    return false;
}

// Snapshots map capture id -> QQuickItemGrabResult (or a comparable value in
// unit tests). Comparing `.image` uses Qt's native C++ QImage equality.
function hasKeys(snapshot, keys) {
    if (!snapshot || !keys || keys.length === 0)
        return false;
    for (var i = 0; i < keys.length; i++) {
        if (!Object.prototype.hasOwnProperty.call(snapshot, keys[i])
                || snapshot[keys[i]] === null || snapshot[keys[i]] === undefined)
            return false;
    }
    return true;
}

function snapshotValue(entry) {
    return entry && typeof entry === "object" && entry.image !== undefined ? entry.image : entry;
}

function snapshotsEqual(left, right, keys) {
    var list = keys || (left ? Object.keys(left) : []);
    if (!left || !right || list.length === 0)
        return false;
    if (!keys && Object.keys(right).length !== list.length)
        return false;
    for (var i = 0; i < list.length; i++) {
        var key = list[i];
        if (!Object.prototype.hasOwnProperty.call(left, key)
                || !Object.prototype.hasOwnProperty.call(right, key)
                || snapshotValue(left[key]) !== snapshotValue(right[key]))
            return false;
    }
    return true;
}

function createState() {
    return {
        phase: PHASE_INACTIVE,
        live: false,
        generation: 0,
        liveSample1: null,
        probeBaseline: null,
        offBaseline: null,
        offPollStage: "",
        offPollKeys: null,
        armedAtMs: 0,
        armMayForceFrame: false,
        lastCopyMs: 0,
        lastOffPollMs: 0,
        lastPointerMoveMs: -100000,
        fastHits: 0,
        promoteCooldownUntil: 0
    };
}

function resetTimersAction() {
    return {
        stopAll: true,
        armVisible: false,
        captureOff: false,
        liveCheckMs: 0,
        liveGapMs: 0,
        settle: false,
        offPollMs: 0,
        offSettleMs: 0,
        offTimeoutMs: 0,
        grabKind: ""
    };
}

function enterLive(state, now) {
    state.generation++;
    state.phase = PHASE_LIVE;
    state.live = true;
    state.liveSample1 = null;
    state.probeBaseline = null;
    state.offBaseline = null;
    state.offPollStage = "";
    state.offPollKeys = null;
    state.fastHits = 0;
    state.promoteCooldownUntil = 0;
    state.lastCopyMs = now;
    state.lastOffPollMs = now;

    var action = resetTimersAction();
    action.liveCheckMs = LIVE_INITIAL_CHECK_MS;
    return action;
}

function startOffPoll(state, offKeys) {
    state.generation++;
    state.phase = PHASE_OFF_POLL;
    state.live = false;
    state.offPollKeys = offKeys.slice();
    state.probeBaseline = null;
    state.fastHits = 0;
    var action = resetTimersAction();
    if (hasKeys(state.offBaseline, offKeys)) {
        state.offPollStage = "waiting-capture";
        action.captureOff = true;
        action.offTimeoutMs = OFF_POLL_TIMEOUT_MS;
    } else {
        state.offPollStage = "grabbing-baseline";
        action.grabKind = "off-before";
    }
    return action;
}

function enterCooling(state, keepOffBaseline, keepProbe) {
    state.generation++;
    state.phase = PHASE_COOLING;
    state.live = false;
    state.liveSample1 = null;
    state.offPollStage = "";
    state.offPollKeys = null;
    if (!keepOffBaseline)
        state.offBaseline = null;
    if (!keepProbe) {
        state.probeBaseline = null;
        state.fastHits = 0;
    }

    var action = resetTimersAction();
    action.settle = true;
    return action;
}

// Reconcile pacer lifecycle with overview state (`active` = livePreviews &&
// opened && hasGrid; `settled` = motionSettled).
function syncActive(state, active, settled, now) {
    if (!active) {
        if (state.phase === PHASE_INACTIVE)
            return null;
        state.generation++;
        state.phase = PHASE_INACTIVE;
        state.live = false;
        state.liveSample1 = null;
        state.probeBaseline = null;
        state.offBaseline = null;
        state.offPollStage = "";
        state.offPollKeys = null;
        state.armedAtMs = 0;
        state.armMayForceFrame = false;
        state.lastOffPollMs = 0;
        state.fastHits = 0;
        state.promoteCooldownUntil = 0;
        return resetTimersAction();
    }

    if (!settled) {
        if (state.phase === PHASE_SETTLING)
            return null;
        state.generation++;
        state.phase = PHASE_SETTLING;
        state.live = true;
        state.liveSample1 = null;
        state.probeBaseline = null;
        state.offBaseline = null;
        state.offPollStage = "";
        state.offPollKeys = null;
        state.fastHits = 0;
        state.lastCopyMs = now;
        state.lastOffPollMs = now;
        return resetTimersAction();
    }

    if (state.phase === PHASE_INACTIVE || state.phase === PHASE_SETTLING)
        return enterLive(state, now);

    return null;
}

function onPointerMoved(state, now) {
    state.lastPointerMoveMs = now;
}

// Called when window workspace membership or capture set changes so stale
// off-workspace or probe baselines are refreshed cleanly.
function onTopologyChanged(state) {
    state.offBaseline = null;
    state.probeBaseline = null;
    state.fastHits = 0;
    if (state.phase === PHASE_OFF_POLL || state.phase === PHASE_VERIFY)
        return enterCooling(state, false, false);
    return null;
}

// Called when a desktop action or layout change can resize, retile, or reveal
// windows (such as moving a card to another workspace or closing a window).
// Enters PHASE_LIVE right away so resized windows capture fresh frames instead
// of waiting out overview animation cooling swaps, then settles back to idle.
function onContentRefresh(state, now) {
    if (state.phase === PHASE_INACTIVE || state.phase === PHASE_SETTLING)
        return null;
    return enterLive(state, now);
}

// Called on every overviewWindow frameSwapped.
function onFrameSwapped(state, now) {
    if (state.phase === PHASE_INACTIVE)
        return null;

    if (state.phase === PHASE_SETTLING || state.phase === PHASE_LIVE) {
        state.lastCopyMs = now;
        return null;
    }

    if (state.phase === PHASE_VERIFY)
        return null;

    if (state.phase === PHASE_COOLING) {
        // Keep offBaseline and probeBaseline across cooling swaps: off-workspace
        // captures are idle, and probeBaseline waits for the next armed answer.
        var coolAction = resetTimersAction();
        coolAction.settle = true;
        return coolAction;
    }

    if (state.phase === PHASE_OFF_POLL) {
        if (state.offPollStage === "waiting-capture") {
            state.lastCopyMs = now;
            state.offPollStage = "settling-capture";
            var settleAction = resetTimersAction();
            settleAction.offSettleMs = OFF_POLL_CAPTURE_SETTLE_MS;
            return settleAction;
        }
        if (state.offPollStage === "settling-capture")
            state.lastCopyMs = now;
        return null;
    }

    // PHASE_ARMED: a real output commit answered our armed capture, or the
    // overview itself redrew for UI interaction.
    var dt = now - state.armedAtMs;
    state.lastCopyMs = now;
    var pointerRecent = (now - state.lastPointerMoveMs) <= POINTER_QUIET_MS;
    if (!state.armMayForceFrame && !pointerRecent
            && dt <= QUICK_ANSWER_MS && now >= state.promoteCooldownUntil) {
        state.fastHits++;
        state.generation++;
        state.phase = PHASE_VERIFY;
        var verifyAction = resetTimersAction();
        verifyAction.grabKind = state.fastHits === 1 || !state.probeBaseline ? "probe-base" : "probe-check";
        return verifyAction;
    }

    return enterCooling(state, true, false);
}

// Called when a visible-window verification grab completes in PHASE_VERIFY.
function onVerifyGrabResult(state, kind, snapshot, now) {
    if (state.phase !== PHASE_VERIFY)
        return null;
    if (!snapshot)
        return enterCooling(state, true, false);
    if (kind === "probe-base") {
        state.probeBaseline = snapshot;
        return enterCooling(state, true, true);
    }
    if (kind === "probe-check") {
        var changed = state.probeBaseline && !snapshotsEqual(state.probeBaseline, snapshot);
        if (changed)
            // Start with the short initial live check so a one-off tick that
            // coincided with external compositor activity settles back quickly,
            // while continuous motion confirms and stays live without dropping frames.
            return enterLive(state, now);
        if (state.fastHits >= MAX_VERIFY_HITS) {
            // Multiple quick commits without any window pixel change: external
            // compositor activity (bar widget, notification, cursor). Stay idle
            // without ever spinning `live: true`.
            state.promoteCooldownUntil = now + PROMOTE_COOLDOWN_MS;
            return enterCooling(state, true, false);
        }
        return enterCooling(state, true, true);
    }
    return null;
}

function enterArmed(state, now, hasVisibleCaptures, hasOffCaptures) {
    state.phase = PHASE_ARMED;
    state.live = false;
    state.offPollStage = "";
    state.offPollKeys = null;
    state.armedAtMs = now;
    state.armMayForceFrame = (now - state.lastCopyMs) >= HYPRLAND_SHARE_TIMEOUT_MS;

    var action = resetTimersAction();
    action.armVisible = Boolean(hasVisibleCaptures);
    if (hasOffCaptures) {
        if (state.lastOffPollMs <= 0)
            state.lastOffPollMs = now;
        action.offPollMs = Math.max(1, OFF_POLL_INTERVAL_MS - (now - state.lastOffPollMs));
    }
    return action;
}

// Called when the post-swap settle delay elapses in PHASE_COOLING. `offKeys`
// lists ready off-workspace capture ids; if an off-workspace poll is already
// overdue, run it immediately so rapid visible replies can never starve it.
function onSettleElapsed(state, now, hasVisibleCaptures, offKeys) {
    if (state.phase !== PHASE_COOLING)
        return null;
    var hasOff = Boolean(offKeys && offKeys.length > 0);
    if (hasOff) {
        if (state.lastOffPollMs <= 0)
            state.lastOffPollMs = now;
        if ((now - state.lastOffPollMs) >= OFF_POLL_INTERVAL_MS)
            return startOffPoll(state, offKeys);
    }

    return enterArmed(state, now, hasVisibleCaptures, hasOff);
}

// Called when liveCheckTimer fires in PHASE_LIVE.
function onLiveCheckTimer(state, hasAnyCaptures) {
    if (state.phase !== PHASE_LIVE)
        return null;
    if (!hasAnyCaptures)
        return enterCooling(state, false, false);
    state.liveSample1 = null;
    var action = resetTimersAction();
    action.grabKind = "live-s1";
    return action;
}

// Called when liveSampleGapTimer fires in PHASE_LIVE.
function onLiveGapTimer(state, hasAnyCaptures) {
    if (state.phase !== PHASE_LIVE)
        return null;
    if (!hasAnyCaptures || !state.liveSample1)
        return enterCooling(state, false, false);
    var action = resetTimersAction();
    action.grabKind = "live-s2";
    return action;
}

// Called when a live-check snapshot grab completes (snapshot is null if grab
// could not run).
function onLiveGrabResult(state, kind, snapshot, now) {
    if (state.phase !== PHASE_LIVE)
        return null;
    if (!snapshot) {
        // Fail quiet rather than spinning forever if an item cannot be grabbed.
        return enterCooling(state, false, false);
    }
    if (kind === "live-s1") {
        state.liveSample1 = snapshot;
        var gapAction = resetTimersAction();
        gapAction.liveGapMs = LIVE_SAMPLE_GAP_MS;
        return gapAction;
    }
    if (kind === "live-s2") {
        var first = state.liveSample1;
        state.liveSample1 = null;
        if (!snapshotsEqual(first, snapshot)) {
            state.promoteCooldownUntil = 0;
            var keepAction = resetTimersAction();
            keepAction.liveCheckMs = LIVE_STEADY_CHECK_MS;
            return keepAction;
        }
        // Two snapshots 250 ms apart are identical: previews are still.
        state.offBaseline = snapshot;
        state.lastOffPollMs = now;
        return enterCooling(state, true, false);
    }
    return null;
}

// Called when offPollTimer fires in PHASE_ARMED. `offKeys` lists the capture
// ids of off-workspace WindowCapture items to check.
function onOffPollTimer(state, offKeys) {
    if (state.phase !== PHASE_ARMED || !offKeys || offKeys.length === 0)
        return null;
    return startOffPoll(state, offKeys);
}

// Called after off-workspace captures have settled into the overview frame.
function onOffSettleTimer(state) {
    if (state.phase !== PHASE_OFF_POLL || state.offPollStage !== "settling-capture")
        return null;
    state.offPollStage = "grabbing-after";
    var action = resetTimersAction();
    action.grabKind = "off-after";
    return action;
}

// Called when an off-workspace grab completes.
function onOffGrabResult(state, kind, snapshot, now) {
    if (state.phase !== PHASE_OFF_POLL)
        return null;
    var keys = state.offPollKeys;
    if (!snapshot || !hasKeys(snapshot, keys)) {
        state.lastOffPollMs = now;
        return enterCooling(state, false, false);
    }
    if (kind === "off-before" && state.offPollStage === "grabbing-baseline") {
        state.offBaseline = snapshot;
        state.offPollStage = "waiting-capture";
        var capAction = resetTimersAction();
        capAction.captureOff = true;
        capAction.offTimeoutMs = OFF_POLL_TIMEOUT_MS;
        return capAction;
    }
    if (kind === "off-after" && state.offPollStage === "grabbing-after") {
        var changed = hasKeys(state.offBaseline, keys)
            && !snapshotsEqual(state.offBaseline, snapshot, keys);
        if (changed)
            return enterLive(state, now);
        state.offBaseline = snapshot;
        state.lastOffPollMs = now;
        return enterCooling(state, true, false);
    }
    return null;
}

// Safety fallback if an off-workspace capture never produces a swap (e.g. DPMS
// off or a window whose capture failed). Re-enter ARMED through the normal
// visible-arming path so an overdue poll that skipped arming never leaves
// visible previews un-armed.
function onOffPollTimeout(state, now, hasVisibleCaptures, hasOffCaptures) {
    if (state.phase !== PHASE_OFF_POLL)
        return null;
    state.lastOffPollMs = now;
    return enterArmed(state, now, hasVisibleCaptures, hasOffCaptures);
}
