import QtQuick
import "PreviewPacing.js" as PreviewPacing

// Per-display live preview pacer. Keeps previews at full refresh rate while
// any window is visually changing, and drops to passive capture arming once
// previews settle so idle windows cause zero self-feeding redraws.
Item {
    id: pacer

    required property bool active
    required property bool settled
    property real refreshRate: 60
    // Predicate `(toplevel) => bool` telling whether a window sits on a
    // visible workspace of its monitor.
    property var isVisibleWindow: null
    // Optional clock override for deterministic tests.
    property var nowFn: null

    readonly property bool liveActive: pacer._live
    readonly property string phase: pacer._phase

    property bool _live: false
    property string _phase: PreviewPacing.PHASE_INACTIVE
    property int _nextCaptureId: 1
    readonly property var _state: PreviewPacing.createState()
    // Registered WindowCapture entries: [{ id, capture, toplevel }].
    readonly property var _captures: []

    visible: false
    width: 0
    height: 0

    function nowMs() {
        return typeof pacer.nowFn === "function" ? Number(pacer.nowFn()) : Date.now();
    }

    function syncPublicState() {
        if (pacer._live !== pacer._state.live)
            pacer._live = pacer._state.live;
        if (pacer._phase !== pacer._state.phase)
            pacer._phase = pacer._state.phase;
    }

    function stopTimers() {
        liveCheckTimer.stop();
        liveGapTimer.stop();
        settleTimer.stop();
        offPollTimer.stop();
        offSettleTimer.stop();
        offTimeoutTimer.stop();
    }

    function isCaptureReady(capture) {
        return Boolean(capture && !capture.restarting && capture.source && capture.hasContent
            && capture.visible && capture.width > 0 && capture.height > 0);
    }

    function isToplevelVisible(toplevel) {
        return typeof pacer.isVisibleWindow === "function" ? Boolean(pacer.isVisibleWindow(toplevel)) : true;
    }

    function classifyCaptures() {
        var allEntries = [];
        var visibleEntries = [];
        var offEntries = [];
        var offKeys = [];

        for (var i = 0; i < pacer._captures.length; i++) {
            var entry = pacer._captures[i];
            if (!entry || !pacer.isCaptureReady(entry.capture))
                continue;
            allEntries.push(entry);
            if (pacer.isToplevelVisible(entry.toplevel)) {
                visibleEntries.push(entry);
            } else {
                offEntries.push(entry);
                offKeys.push(entry.id);
            }
        }

        return {
            all: allEntries,
            visible: visibleEntries,
            off: offEntries,
            offKeys: offKeys
        };
    }

    function grabSizeFor(item) {
        var w = Number(item.width) || 0;
        var h = Number(item.height) || 0;
        if (w <= 0 || h <= 0)
            return Qt.size(64, 36);
        var ratio = w / h;
        if (ratio >= 1)
            return Qt.size(64, Math.max(16, Math.min(64, Math.round(64 / ratio))));
        return Qt.size(Math.max(16, Math.min(64, Math.round(64 * ratio))), 64);
    }

    function startGrab(kind, entries) {
        var generation = pacer._state.generation;
        if (!entries || entries.length === 0) {
            pacer.handleGrabDone(kind, null, generation);
            return;
        }
        var results = {};
        var remaining = entries.length;
        var failed = false;

        for (var i = 0; i < entries.length; i++) {
            (function (entry) {
                var item = entry.capture;
                if (!item || typeof item.grabToImage !== "function") {
                    failed = true;
                    return;
                }
                var started = item.grabToImage(function (grabResult) {
                    if (generation !== pacer._state.generation)
                        return;
                    if (!grabResult || grabResult.image === null || grabResult.image === undefined) {
                        pacer.handleGrabDone(kind, null, generation);
                        return;
                    }
                    // Retain the QQuickItemGrabResult itself: in Qt 6 QML,
                    // `grabResult.image` stored in a plain JS object is a value-type
                    // reference that becomes invalid once `grabResult` is GC'd.
                    results[entry.id] = grabResult;
                    remaining--;
                    if (remaining === 0)
                        pacer.handleGrabDone(kind, results, generation);
                }, pacer.grabSizeFor(item));
                if (!started)
                    failed = true;
            })(entries[i]);
            if (failed) {
                pacer.handleGrabDone(kind, null, generation);
                return;
            }
        }
    }

    function handleGrabDone(kind, snapshot, generation) {
        if (generation !== pacer._state.generation)
            return;
        var action = null;
        if (kind === "live-s1" || kind === "live-s2")
            action = PreviewPacing.onLiveGrabResult(pacer._state, kind, snapshot, pacer.nowMs());
        else if (kind === "probe-base" || kind === "probe-check")
            action = PreviewPacing.onVerifyGrabResult(pacer._state, kind, snapshot, pacer.nowMs());
        else
            action = PreviewPacing.onOffGrabResult(pacer._state, kind, snapshot, pacer.nowMs());
        pacer.applyAction(action);
    }

    function entriesByKeys(keys) {
        if (!keys || keys.length === 0)
            return [];
        var result = [];
        for (var i = 0; i < keys.length; i++) {
            for (var j = 0; j < pacer._captures.length; j++) {
                var entry = pacer._captures[j];
                if (entry && entry.id === keys[i] && pacer.isCaptureReady(entry.capture)) {
                    result.push(entry);
                    break;
                }
            }
        }
        return result;
    }

    function applyAction(action) {
        pacer.syncPublicState();
        if (!action)
            return;
        if (action.stopAll)
            pacer.stopTimers();

        if (action.armVisible || action.captureOff) {
            var info = pacer.classifyCaptures();
            var list = action.armVisible ? info.visible : info.off;
            for (var i = 0; i < list.length; i++)
                list[i].capture.captureOnce();
        }

        if (action.liveCheckMs > 0) {
            liveCheckTimer.interval = action.liveCheckMs;
            liveCheckTimer.restart();
        }
        if (action.liveGapMs > 0) {
            liveGapTimer.interval = action.liveGapMs;
            liveGapTimer.restart();
        }
        if (action.settle) {
            settleTimer.interval = PreviewPacing.settleDelayMs(pacer.refreshRate);
            settleTimer.restart();
        }
        if (action.offPollMs > 0) {
            offPollTimer.interval = action.offPollMs;
            offPollTimer.restart();
        }
        if (action.offSettleMs > 0) {
            offSettleTimer.interval = action.offSettleMs;
            offSettleTimer.restart();
        }
        if (action.offTimeoutMs > 0) {
            offTimeoutTimer.interval = action.offTimeoutMs;
            offTimeoutTimer.restart();
        }
        if (action.grabKind) {
            var targets = null;
            if (action.grabKind === "live-s1" || action.grabKind === "live-s2")
                targets = pacer.classifyCaptures().all;
            else if (action.grabKind === "probe-base" || action.grabKind === "probe-check")
                targets = pacer.classifyCaptures().visible;
            else
                targets = pacer.entriesByKeys(pacer._state.offPollKeys);
            pacer.startGrab(action.grabKind, targets);
        }
    }

    function syncLifecycle() {
        pacer.applyAction(PreviewPacing.syncActive(pacer._state, pacer.active, pacer.settled, pacer.nowMs()));
    }

    function syncOffPollTimer() {
        if (pacer._state.phase !== PreviewPacing.PHASE_ARMED)
            return;
        var offKeys = pacer.classifyCaptures().offKeys;
        if (offKeys.length > 0 && !offPollTimer.running) {
            var now = pacer.nowMs();
            var remaining = pacer._state.lastOffPollMs > 0
                ? PreviewPacing.OFF_POLL_INTERVAL_MS - (now - pacer._state.lastOffPollMs)
                : PreviewPacing.OFF_POLL_INTERVAL_MS;
            if (remaining <= 0) {
                pacer.applyAction(PreviewPacing.onOffPollTimer(pacer._state, offKeys));
                return;
            }
            offPollTimer.interval = remaining;
            offPollTimer.restart();
        } else if (offKeys.length === 0 && offPollTimer.running) {
            offPollTimer.stop();
        }
    }

    function registerCapture(capture, toplevel) {
        if (!capture)
            return;
        for (var i = 0; i < pacer._captures.length; i++) {
            if (pacer._captures[i].capture === capture) {
                if (pacer._captures[i].toplevel !== toplevel) {
                    pacer._captures[i].toplevel = toplevel;
                    pacer.applyAction(PreviewPacing.onTopologyChanged(pacer._state));
                }
                pacer.syncOffPollTimer();
                return;
            }
        }
        var id = "c" + (pacer._nextCaptureId++);
        pacer._captures.push({ id: id, capture: capture, toplevel: toplevel });
        pacer.applyAction(PreviewPacing.onTopologyChanged(pacer._state));
        pacer.syncOffPollTimer();
    }

    function unregisterCapture(capture) {
        var removed = false;
        for (var i = pacer._captures.length - 1; i >= 0; i--) {
            if (pacer._captures[i].capture === capture) {
                pacer._captures.splice(i, 1);
                removed = true;
            }
        }
        if (removed)
            pacer.applyAction(PreviewPacing.onTopologyChanged(pacer._state));
        pacer.syncOffPollTimer();
    }

    function noteFrameSwapped() {
        pacer.applyAction(PreviewPacing.onFrameSwapped(pacer._state, pacer.nowMs()));
    }

    function notePointerMoved() {
        PreviewPacing.onPointerMoved(pacer._state, pacer.nowMs());
    }

    function noteContentRefresh() {
        pacer.applyAction(PreviewPacing.onContentRefresh(pacer._state, pacer.nowMs()));
    }

    function noteCaptureReady() {
        pacer.syncOffPollTimer();
    }

    onActiveChanged: pacer.syncLifecycle()
    onSettledChanged: pacer.syncLifecycle()
    Component.onCompleted: pacer.syncLifecycle()
    Component.onDestruction: {
        PreviewPacing.syncActive(pacer._state, false, false, 0);
        pacer.stopTimers();
        pacer._captures.length = 0;
    }

    Timer {
        id: liveCheckTimer
        repeat: false
        onTriggered: {
            var info = pacer.classifyCaptures();
            pacer.applyAction(PreviewPacing.onLiveCheckTimer(pacer._state, info.all.length > 0));
        }
    }

    Timer {
        id: liveGapTimer
        repeat: false
        onTriggered: {
            var info = pacer.classifyCaptures();
            pacer.applyAction(PreviewPacing.onLiveGapTimer(pacer._state, info.all.length > 0));
        }
    }

    Timer {
        id: settleTimer
        repeat: false
        onTriggered: {
            var info = pacer.classifyCaptures();
            pacer.applyAction(PreviewPacing.onSettleElapsed(pacer._state, pacer.nowMs(),
                info.visible.length > 0, info.offKeys));
        }
    }

    Timer {
        id: offPollTimer
        repeat: false
        onTriggered: {
            var info = pacer.classifyCaptures();
            pacer.applyAction(PreviewPacing.onOffPollTimer(pacer._state, info.offKeys));
        }
    }

    Timer {
        id: offSettleTimer
        repeat: false
        onTriggered: pacer.applyAction(PreviewPacing.onOffSettleTimer(pacer._state))
    }

    Timer {
        id: offTimeoutTimer
        repeat: false
        onTriggered: {
            var info = pacer.classifyCaptures();
            pacer.applyAction(PreviewPacing.onOffPollTimeout(pacer._state, pacer.nowMs(),
                info.visible.length > 0, info.offKeys.length > 0));
        }
    }
}
