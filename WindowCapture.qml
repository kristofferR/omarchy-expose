import QtQuick
import Quickshell.Wayland

// A window capture. It takes one frame when it starts and, while `liveWanted`
// is set, keeps up with the window; without it, it stays a still of that first
// frame.
//
// A live ScreencopyView redraws the overview at the display's full rate even
// when its window never changes: Hyprland answers a capture on any commit, and
// each answer draws the next one. So only a window that is moving is live. Each
// capture finds that out from its own pixels, on the shared Overview.previewBeat,
// and an idle one takes a single frame every fourth beat instead.
//
// It starts again when Hyprland ends it. That happens when the window moves to
// another workspace, or is resized while hidden. Quickshell then drops the
// frame without emitting `stopped`, and never captures again on its own. A
// hidden window can take seconds to draw at its new size, and a restart before
// then can sit without a frame, so a new capture or restart that shows nothing
// within a second is retried too. The waits grow: 0.25, 0.5, 1, 2, 4, then 8 s.
// While a still stands in, the first retries come sooner.
ScreencopyView {
    id: capture

    required property var source
    property bool restarting: false
    // What keeps a still of the window, shown while there is no capture;
    // see captureStillsBefore in Overview.qml.
    property var keeper: null
    property string stillKey: ""
    property bool stillAllowed: true
    property size stillSize: Qt.size(0, 0)
    property real stillDevicePixelRatio: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    readonly property var rawStill: capture.keeper && capture.keeper.stills && capture.stillKey
        ? capture.keeper.stills[capture.stillKey] || null : null
    property var dismissedStill: null
    onRawStillChanged: {
        lasted.stop();
        if (!capture.rawStill)
            capture.dismissedStill = null;
        else if (!capture.stillAllowed)
            capture.dismissedStill = capture.rawStill;
    }
    onStillAllowedChanged: {
        if (!capture.stillAllowed && capture.rawStill)
            capture.dismissedStill = capture.rawStill;
    }
    readonly property var still: capture.stillAllowed && capture.rawStill && capture.rawStill !== capture.dismissedStill
        ? capture.rawStill : null
    readonly property bool hasPicture: capture.hasContent || capture.still !== null

    function stillGrabSize() {
        var w = capture.stillSize.width > 0 ? capture.stillSize.width : capture.width;
        var h = capture.stillSize.height > 0 ? capture.stillSize.height : capture.height;
        if (w < 1 || h < 1)
            return Qt.size(0, 0);
        var dpr = capture.stillDevicePixelRatio > 0 ? capture.stillDevicePixelRatio : 1;
        var maxLogical = Math.floor(960 / dpr);
        if (w > maxLogical || h > maxLogical) {
            var factor = maxLogical / Math.max(w, h);
            w = Math.floor(w * factor);
            h = Math.floor(h * factor);
        }
        return Qt.size(Math.max(1, Math.round(w)), Math.max(1, Math.round(h)));
    }

    Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectFit
        visible: !capture.hasContent && capture.still !== null
        source: visible ? capture.still.result.url : ""
    }
    Connections {
        target: capture.keeper
        ignoreUnknownSignals: true
        function onPreviewBeat(beat) { capture.sample(beat); }
        function onStillsNeeded(batch) {
            var keeper = capture.keeper;
            var key = capture.stillKey;
            if (!keeper || !batch || !key || key === batch.skipKey)
                return;
            if (!capture.hasContent || !capture.visible || capture.width < 1 || capture.height < 1)
                return;
            var size = capture.stillGrabSize();
            if (size.width < 1 || size.height < 1)
                return;
            var area = size.width * size.height;
            batch.pending++;
            var started = capture.grabToImage(function (result) {
                keeper.recordStill(batch, key, result, area);
            }, size);
            if (!started)
                batch.pending--;
        }
    }

    property bool liveWanted: false
    // Starts out moving, so a video that already plays is smooth from the start.
    property bool moving: true
    property var lastGrab: null
    // Grabs in a row that differed from the one before.
    property int changes: 0
    // Grabs that did not, since the window last moved.
    property int misses: 0
    // No grab before this beat; infinite while one is under way.
    property real nextBeat: 0
    // Grabs from an earlier epoch show another window or size.
    property int epoch: 0
    live: capture.liveWanted && (capture.moving || !capture.keeper || capture.keeper.previewsAnimating)

    function wake() {
        capture.epoch++;
        capture.moving = true;
        capture.lastGrab = null;
        capture.changes = 0;
        capture.misses = 0;
        capture.nextBeat = 0;
    }
    onLiveWantedChanged: capture.wake()
    // Quickshell clears the size when a capture ends or changes window, so
    // this covers those as well as a resize.
    onSourceSizeChanged: capture.wake()

    function sample(beat) {
        if (!capture.liveWanted || !capture.hasContent || !capture.visible)
            return;
        var due = beat >= capture.nextBeat;
        // Idle windows are captured every fourth beat even when a grab is late.
        // The frame arrives after this beat's grab, so the next one shows it.
        if (!capture.moving && (due || beat % 4 === 0)) {
            capture.captureFrame();
            capture.keeper.captureAsked = true;
        }
        if (!due)
            return;
        var epoch = capture.epoch;
        capture.nextBeat = Infinity;
        var started = capture.grabToImage(function (result) {
            if (capture && capture.epoch === epoch)
                capture.compareGrab(result, beat);
        }, Qt.size(128, 72));
        if (!started)
            capture.nextBeat = beat + 4;
    }

    // Grabs block on the GPU, so a moving window gets few of them.
    function compareGrab(result, beat) {
        var first = capture.lastGrab === null;
        var changed = !first && capture.lastGrab.image !== result.image;
        capture.lastGrab = result;
        capture.changes = changed ? capture.changes + 1 : 0;
        if (capture.moving) {
            // Any slower, and two blinks of a cursor could look like motion.
            capture.nextBeat = beat + 1;
            if (capture.changes >= 2) {
                capture.rest(beat);
            } else if (!first && !changed && ++capture.misses >= 15) {
                capture.moving = false;
                capture.misses = 0;
            }
        } else if (capture.changes >= 4) {
            // Fewer would let a blinking cursor through.
            capture.moving = true;
            capture.rest(beat);
        } else {
            // Idle windows share every fourth beat, so they share one redraw.
            capture.nextBeat = changed ? beat + 1 : beat - beat % 4 + 4;
        }
    }

    // Moving for certain; looks again in two seconds.
    function rest(beat) {
        capture.lastGrab = null;
        capture.changes = 0;
        capture.misses = 0;
        capture.nextBeat = beat + 20;
    }

    // Counted by the overview, which keeps drawing while any capture is live.
    // One that has run out of retries needs no drawing.
    readonly property bool needsDrawing: capture.live
        && (capture.hasContent || restartTimer.running || contentCheck.running)
    property bool liveCounted: false
    onNeedsDrawingChanged: capture.countLive(capture.needsDrawing)
    Component.onDestruction: capture.countLive(false)
    function countLive(live) {
        if (!capture.keeper || live === capture.liveCounted)
            return;
        capture.liveCounted = live;
        capture.keeper.liveCaptures += live ? 1 : -1;
    }

    property int failures: 0
    // With a still standing in, the window was just moved or its neighbour
    // closed, so it was most likely caught mid-resize and draws at its new size
    // within a few frames.
    property int hurried: 0
    readonly property bool hurry: capture.still !== null && capture.hurried < 4
    function awaitContent() {
        contentCheck.interval = capture.hurry ? 150 + 75 * capture.hurried : 1000;
        contentCheck.restart();
    }

    captureSource: capture.restarting ? null : capture.source
    paintCursor: false

    function scheduleRestart() {
        if (capture.failures >= 6 || !capture.source)
            return;
        if (capture.hurry) {
            restartTimer.interval = 30;
            capture.hurried++;
        } else {
            restartTimer.interval = 250 * Math.pow(2, capture.failures);
            capture.failures++;
        }
        capture.restarting = true;
        contentCheck.stop();
        restartTimer.restart();
    }

    onHasContentChanged: {
        if (capture.hasContent) {
            capture.failures = 0;
            capture.hurried = 0;
            contentCheck.stop();
            lasted.restart();
        } else {
            lasted.stop();
            if (!capture.restarting)
                capture.scheduleRestart();
        }
    }
    // Starts over with every retry, for a window that can be drawn again,
    // such as one brought back onto a display.
    function retry() {
        capture.failures = 0;
        if (!capture.hasContent)
            capture.scheduleRestart();
    }

    // A capture started mid-resize can show one frame and end again, so the
    // still is let go only once the picture has lasted.
    Timer {
        id: lasted
        interval: 400
        onTriggered: {
            if (capture.hasContent && capture.rawStill)
                capture.dismissedStill = capture.rawStill;
        }
    }

    onStopped: capture.scheduleRestart()
    // A capture can start mid-resize, such as when closing a window resizes
    // its neighbour, and never get a first frame.
    Component.onCompleted: {
        capture.awaitContent();
        capture.countLive(capture.needsDrawing);
    }
    // A window taken away drops its pending retries. One handed back, after a
    // display reconnects or a window refuses to close, starts over with every
    // retry.
    onSourceChanged: {
        restartTimer.stop();
        capture.restarting = false;
        capture.failures = 0;
        capture.hurried = 0;
        if (capture.source)
            capture.awaitContent();
        else
            contentCheck.stop();
    }

    Timer {
        id: restartTimer
        onTriggered: {
            capture.restarting = false;
            capture.awaitContent();
        }
    }

    Timer {
        id: contentCheck
        interval: 1000
        onTriggered: {
            if (!capture.hasContent)
                capture.scheduleRestart();
        }
    }
}
