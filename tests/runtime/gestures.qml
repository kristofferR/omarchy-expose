import QtQuick
import QtTest
import "."
import "Gestures.js" as Gestures
import "HotCorners.js" as HotCorners
import "WindowModel.js" as WindowModel

Item {
    id: root
    width: 200
    height: 200

    // Settings.
    property var gestureActions: ({ "3-up": "all-windows", "3-down": "all-windows", "4-up": "app-windows" })
    property var gestureCommands: ({})
    property bool gestureFollowsFingers: true
    property string animationStyle: "fade"
    property var slideDirection: ({ "in": "left", "out": "down" })
    property string initialWorkspaceScope: "all"
    property int desktopBackgroundBlur: 0

    // State the lifecycle reads and writes.
    property var gestureTrack: null
    property bool opened: false
    property bool openingPending: false
    property bool surfaceMounted: false
    property bool settingsOpen: false
    property real motionProgress: 0
    property real motionTarget: 0
    property int motionEpoch: 0
    readonly property bool motionSettled: root.motionProgress >= 0.999
    property string slideMotionDirection: ""
    readonly property bool glideStyle: root.animationStyle === "glide"
    readonly property bool glideMotion: root.glideStyle && !root.glideFading
    property bool glideFading: false
    property bool glideGateActive: false
    property bool surfaceWaitActive: false
    property bool surfacesConfigured: true
    onSurfacesConfiguredChanged: {
        root.checkGlideGate();
        root.checkSurfaceWait();
    }
    property int glideCapturesWaiting: 0
    onGlideCapturesWaitingChanged: root.checkGlideGate()
    property var glideLandingTop: null
    property var glideLandingWorkspaces: ({})
    property var pendingActivation: null
    property var pendingWorkspace: null
    property int activationRestoreWorkspaceId: -1
    property bool awaitingFloatingActivation: false
    property var closingWorkspaces: null
    property var draggedToplevel: null
    property var reorderTarget: null
    property var animationReplay: null
    property var addedWorkspaces: []
    property bool backgroundBlurPrimed: false
    property bool backgroundBlurFailed: false
    property int backgroundBlurReleasePhase: 0
    property int backgroundBlurSeq: 0
    property bool backgroundBlurActive: false
    property bool backgroundBlurReady: false
    property bool backgroundBlurStopping: false
    property string backgroundBlurPendingCommand: ""
    property int lastRequestedBlur: -1
    readonly property bool backgroundBlurDesired: root.desktopBackgroundBlur > 0 && !root.backgroundBlurFailed
    property string filterText: ""
    property bool desktopAfterDismiss: false
    property bool dismissNotifyShell: false
    property var appKeys: []
    property string workspaceScope: "all"
    property bool overviewScreenPinned: false
    property string overviewScreenName: ""
    property string keyboardScreenName: ""
    property string focusedMonitorName: ""
    property var originToplevel: null
    property var selectedToplevel: null
    property var hoveredToplevel: null
    property int modelRevision: 0
    property var allToplevels: []
    property var shell: null
    property string pluginId: "expose.window-overview"

    // What surrounds it.
    QtObject { id: compositorBorders; function refresh() {} }
    QtObject {
        id: backgroundBlurSession
        property bool running: false
        property var writes: []
        function write(text) { writes.push(text); }
    }
    QtObject { id: showDesktop; function show() {} }
    Timer { id: backgroundBlurUpdate }
    Timer { id: animationReplayPause }
    Timer { id: floatingActivationTimeout }
    // Keeping a hidden special workspace hidden is covered by check-special-rehide-runtime.
    property var specialRehide: null
    function clearSpecialRehide() {}
    function hiddenSpecialOf(top) { return null; }
    function glideAnythingLands() { return true; }
    function animationInDurationFor(style) { return 100; }
    function animationOutDurationFor(style) { return 100; }
    function refreshHyprlandState() {}
    function resetSessionToplevels() {}
    function clearPreview() {}
    function closeSettings() {}
    function openSettings(category) {}
    function focusKeyboardSurface() {}
    function keyboardSurface() { return null; }
    function workspaceForScreen(name) { return null; }
    function clearOverviewScreen() {}
    function scheduleBackgroundBlurUpdate() {}
    function scheduleHotCornerRearm() {}
    function dispatchPendingActivation() {}
    function toggleDesktop() {}

// GESTURE LIFECYCLE

    TestCase {
        name: "GestureLifecycle"
        when: windowShown

        function init() {
            root.gestureFollowsFingers = true;
            root.animationStyle = "fade";
            root.desktopBackgroundBlur = 0;
            compare(root.gestureTrack, null);
            compare(root.surfaceMounted, false);
        }

        function cleanup() {
            root.backgroundBlurPrimed = true;
            root.backgroundBlurActive = false;
            root.backgroundBlurReady = false;
            root.backgroundBlurStopping = false;
            root.backgroundBlurPendingCommand = "";
            backgroundBlurSession.running = false;
            root.desktopBackgroundBlur = 0;
            root.dismiss();
            verifyClosed();
        }

        // When the fingers moved by Hyprland's clock, which runs apart from
        // when the shell hears of it: movements with no wait between them
        // arrive in one burst, as they do while the surface is prepared.
        property int clock: 1000

        function move(slot, distance, after) {
            clock += after === undefined ? 10 : after;
            root.updateGestureTrack(slot, distance, clock);
        }

        function lift(slot, cancelled) {
            clock += 5;
            root.endGestureTrack(slot, cancelled, clock);
        }

        // Long enough that what came before does not count as a flick.
        function rest() {
            clock += 300;
            wait(20);
        }

        function openSettled() {
            root.openOverview("all-windows");
            verifyOpen();
        }

        function verifyOpen() {
            tryCompare(root, "motionProgress", 1, 1000);
            compare(root.opened, true);
            compare(root.surfaceMounted, true);
            compare(root.motionTarget, 1);
            compare(root.gestureTrack, null);
            compare(gestureTrackTimeout.running, false);
        }

        function verifyClosed() {
            tryCompare(root, "surfaceMounted", false, 1000);
            compare(root.opened, false);
            compare(root.openingPending, false);
            compare(root.motionProgress, 0);
            compare(root.gestureTrack, null);
            compare(gestureTrackTimeout.running, false);
        }

        function test_openingFollowsTheFingersBothWays() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            move("3-up", 120);
            fuzzyCompare(root.motionProgress, 0.4, 0.001);
            move("3-up", 60);
            fuzzyCompare(root.motionProgress, 0.2, 0.001);
            rest();
            // Resting fingers hold it there.
            fuzzyCompare(root.motionProgress, 0.2, 0.001);
            move("3-up", 210);
            rest();
            lift("3-up", false);
            verifyOpen();
        }

        function test_shortOpeningGoesBack() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            move("3-up", 90);
            rest();
            lift("3-up", false);
            compare(root.opened, false);
            verifyClosed();
        }

        // The surface mounts at once but opens in a later callback.
        function test_liftBeforeTheSurfaceOpens_data() {
            return [
                { tag: "far enough", distance: 240, opens: true },
                { tag: "too short", distance: 60, opens: false }
            ];
        }

        function test_liftBeforeTheSurfaceOpens(data) {
            root.runGesture("3-up");
            move("3-up", data.distance);
            compare(root.opened, false);
            compare(root.motionProgress, 0);
            lift("3-up", false);
            if (data.opens)
                verifyOpen();
            else
                verifyClosed();
            // Nothing left over from the opening brings it back or away.
            wait(150);
            compare(root.opened, data.opens);
        }

        // With desktop blur, the surface also waits for the blur helper.
        function test_liftBeforeTheBlurIsReady_data() {
            return test_liftBeforeTheSurfaceOpens_data();
        }

        function test_liftBeforeTheBlurIsReady(data) {
            root.desktopBackgroundBlur = 8;
            root.runGesture("3-up");
            move("3-up", data.distance);
            rest();
            compare(root.surfaceMounted, false);
            lift("3-up", false);
            compare(root.openingPending, data.opens);
            root.backgroundBlurPrimed = true;
            root.prepareOpenSurface();
            if (data.opens) {
                verifyOpen();
            } else {
                wait(150);
                verifyClosed();
            }
            // The fixture has no helper to restore the blur on closing.
            backgroundBlurSession.running = false;
        }

        function test_glideWaitsForCapturesThenCatchesUp() {
            root.animationStyle = "glide";
            root.glideCapturesWaiting = 1;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            move("3-up", 150);
            compare(root.motionProgress, 0);
            root.glideCapturesWaiting = 0;
            tryCompare(root, "glideGateActive", false);
            fuzzyCompare(root.motionProgress, 0.5, 0.001);
            move("3-up", 240);
            rest();
            lift("3-up", false);
            verifyOpen();
        }

        function test_glideWaitsForConfiguredSurface() {
            root.animationStyle = "glide";
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            move("3-up", 150);
            wait(50);
            compare(root.glideGateActive, true);
            compare(root.motionProgress, 0);
            root.surfacesConfigured = true;
            // Reactive gate releases synchronously without waiting for another vsync.
            compare(root.glideGateActive, false);
            fuzzyCompare(root.motionProgress, 0.5, 0.001);
            move("3-up", 240);
            rest();
            lift("3-up", false);
            verifyOpen();
        }

        function test_nonGlideWaitsForConfiguredSurfaceThenCatchesUp() {
            root.animationStyle = "fade";
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "surfaceWaitActive", true);
            move("3-up", 150);
            wait(50);
            compare(root.surfaceWaitActive, true);
            compare(root.motionProgress, 0);
            root.surfacesConfigured = true;
            compare(root.surfaceWaitActive, false);
            fuzzyCompare(root.motionProgress, 0.5, 0.001);
            move("3-up", 240);
            rest();
            lift("3-up", false);
            verifyOpen();
        }

        function test_closingFollowsTheFingersAndDismisses() {
            openSettled();
            root.runGesture("3-down");
            move("3-down", 210);
            fuzzyCompare(root.motionProgress, 0.3, 0.001);
            compare(root.opened, true);
            rest();
            lift("3-down", false);
            compare(root.opened, false);
            verifyClosed();
        }

        // 30% of the way in 30 ms, well over a flick's speed.
        function moveFast(slot, from) {
            for (var step = 0; step <= 3; step++)
                move(slot, from + step * 30);
        }

        function test_flickFinishesShortOfHalfway() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            moveFast("3-up", 0);
            lift("3-up", false);
            verifyOpen();
            root.runGesture("3-down");
            moveFast("3-down", 0);
            lift("3-down", false);
            verifyClosed();
        }

        // The speed from before a pause is gone, even if the fingers stir
        // again just before they lift.
        function test_pauseEndsAFlick() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            moveFast("3-up", 0);
            rest();
            move("3-up", 91);
            lift("3-up", false);
            compare(root.opened, false);
            verifyClosed();

            openSettled();
            root.runGesture("3-down");
            moveFast("3-down", 0);
            rest();
            move("3-down", 91);
            lift("3-down", false);
            compare(root.opened, true);
            verifyOpen();
        }

        function test_flickAfterAPauseCounts() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            move("3-up", 20);
            rest();
            moveFast("3-up", 21);
            lift("3-up", false);
            verifyOpen();
        }

        // Half a flick's speed stays that however fast the shell hears of it,
        // and a flick stays one when the shell hears of it late.
        function test_speedIsTheFingersNotTheEvents_data() {
            return [
                { tag: "slow swipe in a burst", step: 2.25, stall: 0, opens: false },
                { tag: "flick with a stall", step: 15, stall: 60, opens: true },
                { tag: "flick with a stall longer than a rest", step: 15, stall: 150, opens: true }
            ];
        }

        function test_speedIsTheFingersNotTheEvents(data) {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            for (var distance = 0; distance <= 90; distance += data.step) {
                if (distance === 60)
                    wait(data.stall);
                move("3-up", distance);
            }
            wait(data.stall);
            lift("3-up", false);
            if (data.opens)
                verifyOpen();
            else
                verifyClosed();
        }

        // Movements with one timestamp count together, none of them lost.
        function test_movementsWithOneTimestampAddUp() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            [[0, 10], [1, 10], [45, 0], [46, 10], [89, 0], [90, 10]].forEach(function (step) {
                move("3-up", step[0], step[1]);
            });
            lift("3-up", false);
            verifyOpen();
        }

        // Hyprland's clock wraps every 49 days.
        function test_clockStartingOverIsNotAFlick() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            move("3-up", 60);
            clock = 0;
            move("3-up", 61);
            move("3-up", 62);
            lift("3-up", false);
            verifyClosed();
        }

        // Cancelled however far it got, a closing gesture leaves it open.
        function test_cancelledClosingReopens() {
            openSettled();
            root.runGesture("3-down");
            move("3-down", 270);
            fuzzyCompare(root.motionProgress, 0.1, 0.001);
            lift("3-down", true);
            compare(root.opened, true);
            verifyOpen();
        }

        // Lifting the fingers after something else took over changes nothing.
        function test_takeoverOutlivesALateLift_data() {
            return [
                { tag: "open", mode: "all-windows" },
                { tag: "another mode", mode: "app-windows", apps: "firefox" }
            ];
        }

        function test_takeoverOutlivesALateLift(data) {
            openSettled();
            root.runGesture("3-down");
            move("3-down", 240);
            root.openOverview(data.mode, data.apps);
            compare(root.gestureTrack, null);
            move("3-down", 270);
            lift("3-down", false);
            compare(root.opened, true);
            verifyOpen();
        }

        function test_dismissalOutlivesALateLift() {
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            move("3-up", 200);
            root.dismiss();
            move("3-up", 290);
            lift("3-up", false);
            compare(root.opened, false);
            verifyClosed();
        }

        function test_settingOffPlaysTheWholeAnimation() {
            root.gestureFollowsFingers = false;
            root.runGesture("3-up");
            compare(root.gestureTrack, null);
            verifyOpen();
            root.runGesture("3-down");
            compare(root.opened, false);
            verifyClosed();
        }
        function test_openDuringBlurShutdownQueuesInsteadOfWritingToStoppingHelper() {
            // Simulate a running resident helper being stopped when blur is disabled,
            // where Quickshell keeps running=true until the process exits.
            backgroundBlurSession.writes = [];
            backgroundBlurSession.running = true;
            root.backgroundBlurReady = true;
            root.desktopBackgroundBlur = 0;
            root.syncBackgroundBlurResident();
            compare(root.backgroundBlurStopping, true);
            compare(root.backgroundBlurReady, false);

            // Re-enable blur and open before the old process exits (running still true).
            backgroundBlurSession.running = true;
            root.desktopBackgroundBlur = 6;
            root.open("{}");
            compare(backgroundBlurSession.writes.length, 0);
            verify(root.backgroundBlurPendingCommand.indexOf("open ") === 0);
            compare(root.backgroundBlurActive, true);
            compare(root.backgroundBlurFailed, false);
        }
    }
}
