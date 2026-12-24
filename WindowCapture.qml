import QtQuick
import Quickshell.Wayland

// A window capture. It takes one frame when it starts and, while `live` is
// set, another each time it is drawn; without `live` it stays a still of that
// first frame.
//
// It starts again when Hyprland ends it. That happens when the window moves to
// another workspace, or is resized while hidden. Quickshell then drops the
// frame without emitting `stopped`, and never captures again on its own. A
// hidden window can take seconds to draw at its new size, and a restart before
// then can sit without a frame, so a new capture or restart that shows nothing
// within a second is retried too. The waits grow: 0.25, 0.5, 1, 2, 4, then 8 s.
ScreencopyView {
    id: capture

    required property var source
    property bool restarting: false
    // What keeps a still of the window, shown while there is no capture;
    // see stillsNeeded in Overview.qml.
    property var keeper: null
    property string stillKey: ""
    readonly property var still: capture.keeper && capture.keeper.stills && capture.stillKey
        ? capture.keeper.stills[capture.stillKey] || null : null
    readonly property bool hasPicture: capture.hasContent || capture.still !== null

    Image {
        anchors.fill: parent
        visible: !capture.hasContent && capture.still !== null
        source: capture.still && !capture.hasContent ? capture.still.url : ""
    }
    Connections {
        target: capture.keeper
        ignoreUnknownSignals: true
        function onStillsNeeded() {
            var keeper = capture.keeper;
            var key = capture.stillKey;
            if (capture.hasContent && key && capture.width >= 1 && capture.height >= 1)
                capture.grabToImage(function (result) { keeper.keepStill(key, result); });
        }
    }
    property int failures: 0

    captureSource: capture.restarting ? null : capture.source
    paintCursor: false

    function scheduleRestart() {
        if (capture.failures >= 6 || !capture.source)
            return;
        restartTimer.interval = 250 * Math.pow(2, capture.failures);
        capture.failures++;
        capture.restarting = true;
        contentCheck.stop();
        restartTimer.restart();
    }

    onHasContentChanged: {
        if (capture.hasContent) {
            capture.failures = 0;
            contentCheck.stop();
        } else if (!capture.restarting) {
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

    onStopped: capture.scheduleRestart()
    // A capture can start mid-resize, such as when closing a window rebuilds
    // the cards while its neighbour grows, and never get a first frame.
    Component.onCompleted: contentCheck.restart()
    // A window taken away drops its pending retries. One handed back, after a
    // display reconnects or a window refuses to close, starts over with every
    // retry.
    onSourceChanged: {
        restartTimer.stop();
        capture.restarting = false;
        capture.failures = 0;
        if (capture.source)
            contentCheck.restart();
        else
            contentCheck.stop();
    }

    Timer {
        id: restartTimer
        onTriggered: {
            capture.restarting = false;
            contentCheck.restart();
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
