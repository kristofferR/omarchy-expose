import QtQuick
import Quickshell
import Quickshell.Io
import "Gestures.js" as Gestures

ShellRoot {
    id: root
    readonly property string pluginDir: Quickshell.env("EXPOSE_TEST_PLUGIN_DIR")
    readonly property string testDir: Quickshell.env("EXPOSE_TEST_IPC")
    property var gestureHelperArguments: []
    property var gestureStates: ({})
    property bool gestureReloadInProgress: false
    property bool surfaceMounted: false
    property bool canSwipeWorkspaces: false
    property var gestureTrack: null
    function installLayerRule() {}
    function notifyWorkspaceGesture(open, paging) {}
    function probeWorkspaceGesture() {}
    function endGestureTrack(slot, commit) {}
    function cancelWorkspaceSwipe() {}
    QtObject { id: compositorBorders; function refresh() {} }

    property int helperRuns: 0
    property int eventCount: 0
    property bool deferEvents: false
    property var pendingEvents: []
    property bool changeOnBegin: false
    property var steps: []
    property int step: 0
    property int ticks: 0
    property string controlOutput: ""
    property int controlExit: -1

// GESTURE SYNC LIFECYCLE

    Connections {
        target: gestureSync
        function onStarted() { root.helperRuns++; }
    }

    Process {
        id: events
        command: ["cat", root.testDir + "/events"]
        running: true
        stdout: SplitParser {
            onRead: function(line) {
                var fields = String(line).split("|");
                var event = {name: fields[0], data: fields[1]};
                root.eventCount++;
                if (root.deferEvents) {
                    root.pendingEvents.push(event);
                } else {
                    root.handleGestureConfigEvent(event);
                }
                if (root.changeOnBegin && event.data === "expose.window-overview:gesture-reload:begin") {
                    root.changeOnBegin = false;
                    root.gestureHelperArguments = ["4-up:4:up:probe", "4-down:4:down:probe"];
                    root.syncGestures();
                }
            }
        }
    }
    Process {
        id: control
        stdout: SplitParser { onRead: function(line) { root.controlOutput += String(line); } }
        onExited: function(exitCode, exitStatus) { root.controlExit = exitCode; }
    }

    function require(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw Error(message);
        }
    }
    function appendControl(command, argument) {
        steps.push(function() {
            root.require(!control.running, "previous control completed");
            root.controlOutput = "";
            root.controlExit = -1;
            control.command = ["hyprctl", command, argument || ""];
            control.running = true;
        });
        steps.push(function() {
            if (control.running || root.controlExit < 0)
                return false;
            root.require(root.controlExit === 0, "control succeeded: " + command + " " + argument);
        });
    }
    function setup() {
        appendControl("test", "reset");
        steps.push(function() {
            root.require(!gestureSync.running && !gestureSync.queued, "previous sync settled");
            root.require(!root.gestureReloadInProgress, "reload markers balanced");
            root.helperRuns = 0;
            root.eventCount = 0;
            root.deferEvents = false;
            root.pendingEvents = [];
            root.changeOnBegin = false;
            root.gestureStates = {};
            root.gestureHelperArguments = ["4-up:4:up:on", "4-down:4:down:probe"];
        });
    }
    function snapshot(expected) {
        appendControl("test", "snapshot");
        steps.push(function() { root.require(root.controlOutput === expected, "actual compositor state: " + root.controlOutput); });
    }
    function settled(runs, received, up, down) {
        if (gestureSync.running || root.eventCount < received)
            return false;
        root.require(root.helperRuns === runs, "bounded helper launches: " + root.helperRuns + " at step " + root.step + ", events " + root.eventCount);
        root.require(!gestureSync.queued, "no self-reload left queued");
        root.require(root.gestureStates["4-up"] === up && root.gestureStates["4-down"] === down,
            "reported gesture state reflects final registrations");
        return true;
    }

    Component.onCompleted: {
        // Persistent failure must settle after one helper, even if all socket
        // events are delivered only after the subprocess has already exited.
        setup();
        appendControl("test", "always");
        steps.push(function() { root.deferEvents = true; root.syncGestures(); });
        steps.push(function() { return root.settled(1, 6, "failed", "failed"); });
        steps.push(function() {
            root.deferEvents = false;
            for (var event of root.pendingEvents)
                root.handleGestureConfigEvent(event);
            root.pendingEvents = [];
            root.require(!gestureSync.running && !gestureSync.queued, "late recovery events do not restart the helper");
            root.require(!root.gestureReloadInProgress, "late reload markers balanced");
        });
        snapshot("reloads=2 up=unmatched down=unmatched");

        // Exercise the same feedback path with events arriving during the run.
        setup();
        appendControl("test", "always");
        steps.push(function() { root.syncGestures(); });
        steps.push(function() { return root.settled(1, 6, "failed", "failed"); });
        snapshot("reloads=2 up=unmatched down=unmatched");

        // A real settings change during recovery must still queue the latest
        // selection, rather than being cleared with the recovery-origin event.
        setup();
        appendControl("test", "before");
        steps.push(function() { root.changeOnBegin = true; root.syncGestures(); });
        steps.push(function() { return root.settled(2, 3, "free", "free"); });
        snapshot("reloads=1 up=unmatched down=unmatched");

        // An external reload must register gestures again, not be suppressed.
        setup();
        steps.push(function() { root.syncGestures(); });
        steps.push(function() { return root.settled(1, 0, "on", "free"); });
        appendControl("reload", "");
        steps.push(function() { return root.settled(2, 1, "on", "free"); });
        snapshot("reloads=1 up=event expose.window-overview:gesture:4-up down=unmatched");

        // Failed batch members still deliver the end marker. The next external
        // reload can recover; it must not be swallowed by a stale begin marker.
        setup();
        appendControl("test", "before");
        appendControl("test", "reload-fails");
        steps.push(function() { root.syncGestures(); });
        steps.push(function() { return root.settled(1, 2, "failed", "failed"); });
        steps.push(function() { root.require(!root.gestureReloadInProgress, "failed reload releases suppression"); });
        appendControl("test", "recover");
        appendControl("reload", "");
        steps.push(function() { return root.settled(2, 3, "on", "free"); });
        snapshot("reloads=1 up=event expose.window-overview:gesture:4-up down=unmatched");

        // Migration uses the same tagged path without a redundant second run.
        setup();
        appendControl("test", "legacy");
        steps.push(function() { root.syncGestures(); });
        steps.push(function() { return root.settled(1, 3, "on", "free"); });
        snapshot("reloads=1 up=event expose.window-overview:gesture:4-up down=unmatched");
        steps.push(function() {
            console.log("PASS: bounded gesture recovery across subprocesses, late events, queued settings, external reloads, failed batches and migration");
            Qt.quit();
        });
    }

    Timer {
        interval: 20
        running: true
        repeat: true
        onTriggered: {
            root.ticks++;
            root.require(root.ticks < 700, "gesture sync lifecycle completed before timeout at step " + root.step);
            root.require(root.helperRuns < 5, "recovery does not start an unlimited helper chain");
            if (root.step < root.steps.length && root.steps[root.step]() !== false)
                root.step++;
        }
    }
}
