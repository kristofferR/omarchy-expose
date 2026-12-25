import QtQuick
import QtTest
import "."
import "DisplayModel.js" as DisplayModel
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
    property var workspaceSwipe: null
    function cancelWorkspaceSwipe() {}
    property bool opened: false
    property bool openingPending: false
    property bool surfaceMounted: false
    property bool settingsOpen: false
    property int settingsCategoryIndex: 0
    property string effectiveOverviewScreenName: ""
    property var openedSettingsCategories: []
    property int firstSettingsControlFocused: 0
    property real motionProgress: 0
    property real motionTarget: 0
    property int motionEpoch: 0
    readonly property bool motionSettled: root.motionProgress >= 0.999
    property string slideMotionDirection: ""
    readonly property bool glideStyle: root.animationStyle === "glide"
    readonly property bool glideMotion: root.glideStyle && !root.glideFading
    property bool glideFading: false
    property bool glideGateActive: false
    property bool surfacesConfigured: true
    onSurfacesConfiguredChanged: root.checkGlideGate()
    property int glideCapturesWaiting: 0
    onGlideCapturesWaitingChanged: root.checkGlideGate()
    property var glideLandingTop: null
    property var glideLandingWorkspaces: ({})
    property var pendingActivation: null
    property var pendingWorkspace: null
    property int activationRestoreWorkspaceId: -1
    property bool awaitingFloatingActivation: false
    property var closingWorkspaces: null
    property var closingCardToplevels: null
    property var closingScreenToplevels: null
    property var closingDeadToplevels: []
    property var draggedToplevel: null
    property var reorderTarget: null
    property var animationReplay: null
    property var addedWorkspaces: []
    property var stills: ({})
    function clearStills() { root.stills = {}; }
    property real gestureLag: 0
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
    readonly property string overviewMode: root.appKeys.length ? "app-windows" : "all-windows"
    property string multiMonitorMode: "focused-monitor"
    property string workspaceScope: "all"
    property bool overviewScreenPinned: false
    property string overviewScreenName: ""
    property string keyboardScreenName: ""
    property string focusedMonitorName: ""
    property var originToplevel: null
    property var selectedToplevel: null
    function restPointer() {}
    property var pointerSurface: null
    property int modelRevision: 0
    property var allToplevels: []
    property var sessionToplevels: []
    property var sessionIpc: ({})
    property var screenWorkspaces: ({})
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
    QtObject {
        id: stubKeyboardSurface
        function focusFirstSettingsControl() { root.firstSettingsControlFocused++; }
    }
    Timer { id: backgroundBlurUpdate }
    Timer { id: floatingActivationTimeout }
    QtObject {
        id: movedWindowRefresh
        property int stops: 0
        function stop() { stops++; }
    }
    QtObject {
        id: sessionOrderSettle
        property int stops: 0
        function stop() { stops++; }
    }
    property int applyToplevelMetadataCalls: 0
    // Keeping a hidden special workspace hidden is covered by check-special-rehide-runtime.
    property var specialRehide: null
    function clearSpecialRehide() {}
    function hiddenSpecialOf(top) { return null; }
    function glideAnythingLands() { return true; }
    function animationInDurationFor(style) { return 100; }
    function animationOutDurationFor(style) { return 100; }
    function refreshHyprlandState() {}
    function applyToplevelMetadata() { applyToplevelMetadataCalls++; }
    function resetSessionToplevels() {}
    function clearPreview() {}
    function closeSettings() {
        root.animationReplay = null;
        root.settingsOpen = false;
    }
    function openSettings(category) {
        root.animationReplay = null;
        root.settingsCategoryIndex = Number(category) || 0;
        root.settingsOpen = true;
        root.openedSettingsCategories = root.openedSettingsCategories.concat([root.settingsCategoryIndex]);
    }
    function focusKeyboardSurface() {}
    function keyboardSurface() { return stubKeyboardSurface; }
    function workspaceForScreen(name) { return root.screenWorkspaces[String(name || "")] || null; }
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
            root.multiMonitorMode = "focused-monitor";
            root.initialWorkspaceScope = "all";
            root.workspaceScope = "all";
            root.sessionToplevels = [];
            root.allToplevels = [];
            root.sessionIpc = {};
            root.screenWorkspaces = {};
            root.settingsCategoryIndex = 0;
            root.effectiveOverviewScreenName = "";
            root.openedSettingsCategories = [];
            root.firstSettingsControlFocused = 0;
            Quickshell.screens = [];
            root.dismiss();
            verifyClosed();
            compare(root.animationReplay, null);
            compare(animationReplayPause.running, false);
            compare(animationReplayReturn.running, false);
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
            verify(root.motionProgress < 0.1);
            tryVerify(function () { return root.motionProgress > 0.05 && root.motionProgress < 0.45; });
            tryCompare(gestureCatchUp, "running", false, 1000);
            compare(root.gestureLag, 0);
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
            compare(gestureCatchUp.running, true);
            verify(root.motionProgress < 0.1);
            lift("3-up", true);
            verifyClosed();
        }

        function test_reverseDuringCatchUpDoesNotOpenAndClearsAtZero() {
            root.animationStyle = "glide";
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            move("3-up", 240);
            root.surfacesConfigured = true;
            compare(root.glideGateActive, false);
            // Let catch-up advance partway before reversing so the displayed
            // progress is strictly above zero when the fingers pull back.
            tryVerify(function () { return root.motionProgress > 0.15 && root.motionProgress < 0.55; });
            var peak = root.motionProgress;
            for (var step = 1; step <= 6; step++) {
                move("3-up", 240 - step * 6);
                wait(16);
                verify(root.motionProgress <= peak + 0.0001);
                peak = root.motionProgress;
            }
            // Resting past restTime resumes catching up to the paused fingers.
            tryCompare(gestureCatchUp, "running", false, 1000);
            compare(root.gestureLag, 0);
            fuzzyCompare(root.motionProgress, 204 / 300, 0.001);

            // Reversing beyond the 300-unit progress clamp must still pause
            // catch-up instead of continuing to open while pulling back.
            lift("3-up", true);
            verifyClosed();
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            move("3-up", 360);
            root.surfacesConfigured = true;
            tryVerify(function () { return root.motionProgress > 0.15 && root.motionProgress < 0.6; });
            var overPeak = root.motionProgress;
            for (var back = 1; back <= 4; back++) {
                move("3-up", 360 - back * 6);
                wait(16);
                verify(root.motionProgress <= overPeak + 0.0001);
                overPeak = root.motionProgress;
            }

            // Returning to zero mid-catch-up drops the lag so a new upward
            // swipe responds immediately with no dead zone.
            move("3-up", 0);
            compare(root.motionProgress, 0);
            compare(root.gestureLag, 0);
            compare(gestureCatchUp.running, false);
            move("3-up", 90);
            fuzzyCompare(root.motionProgress, 0.3, 0.001);
            lift("3-up", true);
            verifyClosed();

            // Reversing before the gate opens keeps catch-up paused at startup
            // so retreating fingers do not make the overview open.
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            move("3-up", 240);
            move("3-up", 180);
            root.surfacesConfigured = true;
            compare(root.glideGateActive, false);
            compare(gestureCatchUp.running, true);
            for (var retreat = 1; retreat <= 4; retreat++) {
                wait(16);
                compare(root.motionProgress, 0);
                move("3-up", 180 - retreat * 6);
            }
            lift("3-up", true);
            verifyClosed();
        }

        function test_liftDuringCatchUpHandsOffCleanly_data() {
            return [
                { tag: "open", cancelled: false, opens: true },
                { tag: "cancel", cancelled: true, opens: false }
            ];
        }

        function test_liftDuringCatchUpHandsOffCleanly(data) {
            root.animationStyle = "glide";
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            move("3-up", 210);
            root.surfacesConfigured = true;
            compare(gestureCatchUp.running, true);
            tryVerify(function () { return root.motionProgress > 0.1 && root.motionProgress < 0.55; });
            rest();
            var beforeLift = root.motionProgress;
            verify(beforeLift > 0.1 && beforeLift < 0.68);
            lift("3-up", data.cancelled);
            compare(gestureCatchUp.running, false);
            compare(root.gestureLag, 0);
            fuzzyCompare(overviewMotionAnimation.from, beforeLift, 0.001);
            if (data.opens)
                verifyOpen();
            else
                verifyClosed();
        }

        function test_zeroInitialGapSkipsCatchUp() {
            root.animationStyle = "glide";
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "glideGateActive", true);
            root.surfacesConfigured = true;
            compare(root.glideGateActive, false);
            compare(gestureCatchUp.running, false);
            compare(root.gestureLag, 0);
            move("3-up", 150);
            fuzzyCompare(root.motionProgress, 0.5, 0.001);
            lift("3-up", true);
            verifyClosed();
        }

        function test_delayedBlurCatchesUpGradually() {
            root.animationStyle = "fade";
            root.desktopBackgroundBlur = 8;
            root.runGesture("3-up");
            move("3-up", 150);
            compare(root.surfaceMounted, false);
            root.backgroundBlurPrimed = true;
            root.prepareOpenSurface();
            tryCompare(root, "opened", true);
            verify(root.motionProgress < 0.15);
            tryCompare(gestureCatchUp, "running", false, 1000);
            compare(root.gestureLag, 0);
            fuzzyCompare(root.motionProgress, 0.5, 0.001);
            rest();
            lift("3-up", false);
            verifyOpen();
            backgroundBlurSession.running = false;
        }

        // Only Glide waits for its surface; other styles start moving at once.
        function test_nonGlideFollowsFingersBeforeSurfaceIsConfigured() {
            root.animationStyle = "fade";
            root.surfacesConfigured = false;
            root.runGesture("3-up");
            tryCompare(root, "opened", true);
            move("3-up", 150);
            fuzzyCompare(root.motionProgress, 0.5, 0.001);
            root.surfacesConfigured = true;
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

        function test_closeUsesEaseOutForImmediateResponse_data() {
            return [
                { tag: "fade", style: "fade", expected: Easing.OutCubic },
                { tag: "zoom", style: "zoom", expected: Easing.OutCubic },
                { tag: "slide", style: "slide", expected: Easing.OutCubic },
                { tag: "original", style: "original", expected: Easing.OutQuart },
                { tag: "glide", style: "glide", expected: Easing.BezierSpline }
            ];
        }

        function test_closeUsesEaseOutForImmediateResponse(data) {
            root.animationStyle = data.style;
            openSettled();
            root.dismiss();
            compare(overviewMotionAnimation.easing.type, data.expected);
            verifyClosed();
        }

        function test_dismissStopsPendingRefreshAndReopenReconcilesMetadata() {
            openSettled();
            movedWindowRefresh.stops = 0;
            sessionOrderSettle.stops = 0;
            root.applyToplevelMetadataCalls = 0;
            root.dismiss();
            compare(movedWindowRefresh.stops, 1);
            compare(sessionOrderSettle.stops, 1);
            compare(root.surfaceMounted, true);
            compare(root.opened, false);

            // Reopening mid-close must immediately reconcile skipped metadata updates.
            root.open("{}");
            compare(root.opened, true);
            compare(root.applyToplevelMetadataCalls, 1);
            verifyOpen();
        }

        function test_closeFreezesPerDisplayCardsAndSlotsAcrossWorkspaceAndMonitorMoves() {
            var ws1 = { id: 1, name: "1" };
            var ws2 = { id: 2, name: "2" };
            var monA = { name: "DP-1" };
            var monB = { name: "HDMI-A-1" };
            var topA = { address: "a1", title: "Alpha", workspace: ws1, monitor: monA, lastIpcObject: { address: "0xa1", class: "alpha", title: "Alpha", workspace: ws1 } };
            var topB = { address: "b2", title: "Beta", workspace: ws1, monitor: monA, lastIpcObject: { address: "0xb2", class: "beta", title: "Beta", workspace: ws1 } };
            var topC = { address: "c3", title: "Gamma", workspace: ws2, monitor: monB, lastIpcObject: { address: "0xc3", class: "gamma", title: "Gamma", workspace: ws2 } };
            Quickshell.screens = [{ name: "DP-1" }, { name: "HDMI-A-1" }];
            root.multiMonitorMode = "all-monitors";
            root.initialWorkspaceScope = "current";
            root.screenWorkspaces = { "DP-1": ws1, "HDMI-A-1": ws2 };
            root.allToplevels = [topA, topB, topC];
            root.sessionToplevels = [topA, topB, topC];
            root.sessionIpc = WindowModel.byWindow(root.sessionToplevels, function (top) { return WindowModel.ipcFor(top); });

            openSettled();
            compare(root.toplevelsOnScreen("DP-1"), [topA, topB]);
            compare(root.toplevelsForScreen("DP-1"), [topA, topB]);
            compare(root.toplevelsOnScreen("HDMI-A-1"), [topC]);
            compare(root.toplevelsForScreen("HDMI-A-1"), [topC]);

            root.dismiss();
            verify(root.closingCardToplevels !== null);
            verify(root.closingScreenToplevels !== null);

            // Live workspace move and live monitor move during close must not
            // alter either display's card membership or visible slot order.
            topA.workspace = ws2;
            topB.monitor = monB;
            compare(root.toplevelsForScreen("DP-1"), [topA, topB]);
            compare(root.toplevelsOnScreen("DP-1"), [topA, topB]);
            compare(root.toplevelsOnScreen("HDMI-A-1"), [topC]);
            compare(root.toplevelsForScreen("HDMI-A-1"), [topC]);

            // Reopening mid-close lifts the freeze and reflects the live moves.
            root.open("{}");
            compare(root.closingCardToplevels, null);
            compare(root.closingScreenToplevels, null);
            compare(root.toplevelsOnScreen("DP-1"), [topA]);
            compare(root.toplevelsForScreen("DP-1"), []);
            compare(root.toplevelsOnScreen("HDMI-A-1"), [topB, topC]);
            compare(root.toplevelsForScreen("HDMI-A-1"), [topC]);
            verifyOpen();

            // Completing close also clears the closing snapshots.
            root.dismiss();
            verifyClosed();
            compare(root.closingCardToplevels, null);
            compare(root.closingScreenToplevels, null);
        }

        function test_previewAnimationWaitsBeforeReturningSettings() {
            openSettled();
            root.settingsCategoryIndex = 5;
            root.settingsOpen = true;

            root.previewAnimation();
            compare(root.settingsOpen, false);
            verify(root.animationReplay !== null);
            compare(root.animationReplay.reopened, false);

            verifyClosed();
            compare(animationReplayPause.running, true);
            verifyOpen();

            compare(root.settingsOpen, false);
            compare(root.openedSettingsCategories.length, 0);
            compare(animationReplayReturn.running, true);
            compare(animationReplayReturn.interval, 1000);

            wait(200);
            compare(root.settingsOpen, false);
            compare(animationReplayReturn.running, true);

            tryCompare(root, "settingsOpen", true, 2000);
            compare(root.openedSettingsCategories, [5]);
            compare(root.animationReplay, null);
            tryCompare(root, "firstSettingsControlFocused", 1, 500);
        }

        function test_previewAnimationReturnCancelsOnActivity() {
            openSettled();
            root.settingsCategoryIndex = 5;
            root.settingsOpen = true;
            root.previewAnimation();
            verifyClosed();
            verifyOpen();
            compare(animationReplayReturn.running, true);

            root.dismiss();
            compare(root.animationReplay, null);
            compare(animationReplayReturn.running, false);
            verifyClosed();

            // A closing gesture during the return pause cancels the return
            // even when the fingers snap the overview back open.
            openSettled();
            root.settingsCategoryIndex = 5;
            root.settingsOpen = true;
            root.previewAnimation();
            verifyClosed();
            verifyOpen();
            compare(animationReplayReturn.running, true);

            root.runGesture("3-down");
            compare(root.animationReplay, null);
            compare(animationReplayReturn.running, false);
            move("3-down", 50);
            rest();
            lift("3-down", false);
            verifyOpen();
            compare(animationReplayReturn.running, false);
            compare(root.settingsOpen, false);
        }
    }
}
