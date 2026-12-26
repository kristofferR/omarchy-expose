import QtQuick
import QtTest
import "."
import "DisplayModel.js" as DisplayModel
import "Gestures.js" as Gestures
import "WindowModel.js" as WindowModel
import "WorkspaceModel.js" as WorkspaceModel

Item {
    id: root
    width: 200
    height: 200

    // Settings and overview state.
    property bool swipeWorkspacesInOverview: true
    property bool gestureFollowsFingers: true
    property bool opened: true
    property bool openingPending: false
    property bool surfaceMounted: true
    property bool motionSettled: true
    property string workspaceScope: "current"
    property bool settingsOpen: false
    property var previewToplevel: null
    property var previewExitToplevel: null
    property var draggedToplevel: null
    property var gestureTrack: null
    property bool glideGateActive: false
    property string multiMonitorMode: "all-monitors"
    property string overviewMode: "all-windows"
    property var appKeys: []
    property string filterText: ""
    property string effectiveOverviewScreenName: "DP-1"
    property string keyboardScreenName: "DP-1"
    property string focusedMonitorName: "DP-1"
    property bool overviewScreenPinned: false
    property string overviewScreenName: "DP-1"
    property var pointerSurface: null
    property var originToplevel: null
    property var selectedToplevel: null
    property var allWorkspaces: []
    property var addedWorkspaces: []
    property int workspaceStripMinimum: 0
    property var minimumWorkspaceCache: ({})
    function minimumWorkspacesForScreen(screenName) {
        return WorkspaceModel.minimumPlaceholders(
            root.workspaceStripMinimum, screenName, "", root.allWorkspaces,
            root.addedWorkspaces, root.minimumWorkspaceCache);
    }
    property var allToplevels: []
    property var sessionToplevels: []
    property var sessionIpc: ({})
    property var closingWorkspaces: null
    property var closingCardToplevels: null
    property var closingScreenToplevels: null
    property var animationReplay: null
    property int modelRevision: 0

    // Workspace swipe state (mirroring Overview.qml declarations; canSwipeWorkspaces
    // is extracted directly from Overview.qml).
    property var workspaceSwipe: null
    property real workspaceSwipeProgress: 0
    property int workspaceSwipeRevision: 0
    property bool workspaceSwipeGeometryLocked: false
    property string workspaceSwipeGridScreen: ""

    readonly property var filteredToplevels: {
        var revision = root.modelRevision;
        if (root.multiMonitorMode !== "all-monitors")
            return root.toplevelsForScreen(root.keyboardScreenName);
        var result = [];
        var monitors = Hyprland.monitors.values || [];
        for (var index = 0; index < monitors.length; index++)
            result = result.concat(root.toplevelsForScreen(String(monitors[index].name || "")));
        return result;
    }

    // Surrounding stubs.
    QtObject { id: overviewMotionAnimation; property bool running: false }
    QtObject { id: surfaceInstances; property var instances: [] }
    QtObject { id: closingRelease; function restart() {} }
    QtObject { id: floatingActivationTimeout; function restart() {} }
    property var pendingWorkspace: null
    property var pendingActivation: null
    property var glideLandingTop: null
    property int activationRestoreWorkspaceId: -1
    property bool minimizeUnselectedFloats: false
    property int floatingActivationSequence: 0
    property bool awaitingFloatingActivation: false
    property var closingToplevels: []
    property int dismissCalls: 0
    property int restPointerCalls: 0
    property int focusKeyboardCalls: 0
    property int refreshCalls: 0
    function dismiss() { dismissCalls++; }
    function setGlideLanding() {}
    function prepareActivationBeforeDismiss() {}
    function restPointer() { restPointerCalls++; }
    function clearPreview() {}
    function focusKeyboardSurface() { focusKeyboardCalls++; }
    function refreshHyprlandState() { refreshCalls++; }
    function captureStillsBefore(action) { action(); }
    function clearStill() {}

// WORKSPACE SWIPE LIFECYCLE

    TestCase {
        name: "WorkspaceSwipeLifecycle"
        when: windowShown

        property int clock: 1000
        property var ws1: null
        property var ws2: null
        property var ws3: null
        property var ws11: null
        property var ws12: null
        property var mon1: null
        property var mon2: null
        property var topA: null
        property var topB: null
        property var topPinned: null
        property var topM2: null

        function makeWindow(addr, title, app, ws, mon, pinned) {
            return {
                address: addr,
                title: title,
                workspace: ws,
                monitor: mon,
                lastIpcObject: {
                    address: "0x" + addr,
                    class: app,
                    title: title,
                    workspace: ws,
                    pinned: pinned === true
                }
            };
        }

        function init() {
            Style.reduceMotion = false;
            root.swipeWorkspacesInOverview = true;
            root.gestureFollowsFingers = true;
            root.opened = true;
            root.openingPending = false;
            root.surfaceMounted = true;
            root.motionSettled = true;
            root.workspaceScope = "current";
            root.settingsOpen = false;
            root.previewToplevel = null;
            root.previewExitToplevel = null;
            root.draggedToplevel = null;
            root.gestureTrack = null;
            root.glideGateActive = false;
            overviewMotionAnimation.running = false;
            root.multiMonitorMode = "all-monitors";
            root.overviewMode = "all-windows";
            root.appKeys = [];
            root.filterText = "";
            root.effectiveOverviewScreenName = "DP-1";
            root.keyboardScreenName = "DP-1";
            root.focusedMonitorName = "DP-1";
            root.overviewScreenName = "DP-1";
            root.pointerSurface = null;
            surfaceInstances.instances = [];
            root.addedWorkspaces = [];
            root.restPointerCalls = 0;
            root.focusKeyboardCalls = 0;
            root.refreshCalls = 0;
            root.dismissCalls = 0;
            root.closingToplevels = [];
            root.pendingActivation = null;
            root.pendingWorkspace = null;
            Hyprland.dispatched = [];
            Hyprland.monitorRefreshes = 0;
            Hyprland.workspaceRefreshes = 0;
            Hyprland.toplevelRefreshes = 0;

            mon1 = { name: "DP-1", activeWorkspace: null };
            mon2 = { name: "HDMI-A-1", activeWorkspace: null };
            ws1 = { id: 1, name: "1", monitor: mon1 };
            ws2 = { id: 2, name: "2", monitor: mon1 };
            ws3 = { id: 3, name: "3", monitor: mon1 };
            ws11 = { id: 11, name: "11", monitor: mon2 };
            ws12 = { id: 12, name: "12", monitor: mon2 };
            mon1.activeWorkspace = ws2;
            mon2.activeWorkspace = ws11;
            Hyprland.monitors.values = [mon1, mon2];
            Hyprland.focusedWorkspace = ws2;
            root.allWorkspaces = [ws1, ws2, ws3, ws11, ws12];

            topA = makeWindow("a001", "Editor", "code", ws1, mon1, false);
            topB = makeWindow("b002", "Browser", "firefox", ws2, mon1, false);
            topPinned = makeWindow("c003", "Music", "spotify", ws2, mon1, true);
            topM2 = makeWindow("d004", "Terminal", "ghostty", ws12, mon2, false);
            root.allToplevels = [topA, topB, topPinned, topM2];
            root.sessionToplevels = root.allToplevels;
            root.sessionIpc = WindowModel.byWindow(root.sessionToplevels, function (top) { return WindowModel.ipcFor(top); });
            root.originToplevel = topB;
            root.selectedToplevel = topB;
            Hyprland.activeToplevel = topB;
            clock = 1000;
            root.cancelWorkspaceSwipe();
            tryCompare(root, "workspaceSwipeGeometryLocked", false, 500);
        }

        function cleanup() {
            root.cancelWorkspaceSwipe();
            tryCompare(root, "workspaceSwipeGeometryLocked", false, 500);
        }

        function move(slot, distance, dt) {
            clock += dt === undefined ? 10 : dt;
            root.updateWorkspaceSwipe(slot, distance, clock);
        }

        function lift(slot, cancelled, dt) {
            clock += dt === undefined ? 5 : dt;
            root.endWorkspaceSwipe(slot, cancelled === true, clock);
        }

        function test_signedTravelReversalBoundaryAndCancellation() {
            // Start on ws2 with invert=true (left -> ws3, right -> ws1).
            root.beginWorkspaceSwipe("4-side", true);
            verify(root.workspaceSwipe !== null);
            compare(root.workspaceSwipe.leftNeighbor.id, 3);
            compare(root.workspaceSwipe.rightNeighbor.id, 1);
            compare(root.workspaceSwipeGeometryLocked, true);
            compare(root.workspaceSwipeGridScreen, "DP-1");

            // Swipe left, then reverse through zero to right.
            move("4-side", -120);
            fuzzyCompare(root.workspaceSwipeProgress, -0.4, 0.001);
            move("4-side", 90);
            fuzzyCompare(root.workspaceSwipeProgress, 0.3, 0.001);

            // Cancelled swipe always returns to 0 and dispatches nothing.
            lift("4-side", true);
            compare(Hyprland.dispatched.length, 0);
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
            tryCompare(root, "workspaceSwipeGeometryLocked", false, 500);

            // At boundary (ws1, invert=false -> left has no neighbor), progress
            // resists within maxBounce and springs back to 0 even after a flick.
            mon1.activeWorkspace = ws1;
            Hyprland.focusedWorkspace = ws1;
            root.beginWorkspaceSwipe("3-side", false);
            compare(root.workspaceSwipe.leftNeighbor, null);
            compare(root.workspaceSwipe.rightNeighbor.id, 2);
            move("3-side", -60, 10);
            move("3-side", -180, 10);
            verify(root.workspaceSwipeProgress < 0 && root.workspaceSwipeProgress > -Gestures.maxBounce);
            lift("3-side", false);
            compare(Hyprland.dispatched.length, 0);
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
        }

        function arrive(workspace) {
            mon1.activeWorkspace = workspace;
            Hyprland.focusedWorkspace = workspace;
            root.handleDisplayStateChanged();
        }

        function test_wheelSlidesOneWorkspacePerNotch() {
            // The wheel does not depend on the trackpad setting.
            root.swipeWorkspacesInOverview = false;
            // Half a notch does nothing yet; the second half slides down to ws3.
            root.wheelWorkspaces(-60, "DP-1");
            compare(root.workspaceSwipe, null);
            root.wheelWorkspaces(-60, "DP-1");
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("workspace = '3'") !== -1);
            compare(root.workspaceSwipe.phase, "settling");

            // Two notches back up during the slide follow it one by one.
            root.wheelWorkspaces(120, "DP-1");
            root.wheelWorkspaces(120, "DP-1");
            compare(Hyprland.dispatched.length, 1);
            arrive(ws3);
            tryVerify(function () { return Hyprland.dispatched.length === 2; }, 1000);
            verify(Hyprland.dispatched[1].indexOf("workspace = '2'") !== -1);
            arrive(ws2);
            tryVerify(function () { return Hyprland.dispatched.length === 3; }, 1000);
            verify(Hyprland.dispatched[2].indexOf("workspace = '1'") !== -1);
            arrive(ws1);
            tryCompare(root, "workspaceSwipe", null, 1000);

            // Nothing lies above the first one.
            root.wheelWorkspaces(120, "DP-1");
            compare(root.workspaceSwipe, null);
            compare(root.workspaceWheelSteps, 0);
            compare(Hyprland.dispatched.length, 3);
            root.swipeWorkspacesInOverview = true;
        }

        function test_wheelStaysWithTheDisplayItWasTurnedOver() {
            // Two notches over DP-1, then the pointer moves to the other
            // display: the ones still to slide stay on DP-1.
            mon1.activeWorkspace = ws1;
            Hyprland.focusedWorkspace = ws1;
            root.wheelWorkspaces(-240, "DP-1");
            compare(Hyprland.dispatched.length, 1);
            root.pointerSurface = { hasGrid: true, screenName: "HDMI-A-1", pointerInside: true };
            arrive(ws2);
            tryVerify(function () { return Hyprland.dispatched.length === 2; }, 1000);
            verify(Hyprland.dispatched[1].indexOf("workspace = '3'") !== -1);
            compare(root.workspaceSwipe.gridScreen, "DP-1");

            // Turned over the other one meanwhile, it follows there.
            root.wheelWorkspaces(-120, "HDMI-A-1");
            arrive(ws3);
            tryVerify(function () { return Hyprland.dispatched.length === 3; }, 1000);
            verify(Hyprland.dispatched[2].indexOf("workspace = '12'") !== -1);
            compare(root.workspaceSwipe.gridScreen, "HDMI-A-1");
        }

        function test_wheelInOneGridTurnsItsOwnDisplay() {
            // One grid for all displays, on DP-1, with the other one focused.
            root.multiMonitorMode = "mirrored";
            Hyprland.focusedWorkspace = ws11;
            root.wheelWorkspaces(-120, "DP-1");
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("workspace = '3'") !== -1);
            compare(root.workspaceSwipe.monitorScreen, "DP-1");
            // It slides away from what the grid showed.
            compare(root.workspaceSwipe.originWorkspace.id, 11);
            root.reconcileWorkspaceSwipe();
            verify(root.workspaceSwipe !== null);
            arrive(ws3);
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
        }

        function test_wheelTravelEndsWithTheSession() {
            root.wheelWorkspaces(-60, "DP-1");
            root.cancelWorkspaceSwipe();
            root.wheelWorkspaces(-60, "DP-1");
            compare(root.workspaceSwipe, null);
            compare(Hyprland.dispatched.length, 0);
        }

        function test_commitCompositorBeforeAnimationHoldsUntilSettled() {
            // Start on ws2 with invert=false (Omarchy: left -> ws1).
            root.beginWorkspaceSwipe("3-side", false);
            move("3-side", -180, 10);
            // Rest so decision is threshold-based.
            clock += 250;
            lift("3-side", false, 10);

            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("workspace = '1'") !== -1);
            verify(Hyprland.dispatched[0].indexOf("hl.get_monitor('DP-1')") !== -1);
            compare(root.workspaceSwipe.phase, "settling");
            compare(root.workspaceSwipe.targetDir, -1);

            // Compositor confirms immediately while animation is still running.
            mon1.activeWorkspace = ws1;
            Hyprland.focusedWorkspace = ws1;
            Hyprland.activeToplevel = topA;
            root.handleDisplayStateChanged();
            // Must hold origin state until animation finishes.
            verify(root.workspaceSwipe !== null);
            compare(root.workspaceSwipe.compositorDone, true);

            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
            compare(root.originToplevel, topB, "originToplevel stays the genuine opening window");
            compare(root.selectedToplevel, topA, "selectedToplevel updates to destination active window");
            verify(root.restPointerCalls >= 2);
            compare(root.focusKeyboardCalls, 1);
            tryCompare(root, "workspaceSwipeGeometryLocked", false, 500);
        }

        function test_commitAnimationBeforeCompositorWaitsThenCompletes() {
            root.beginWorkspaceSwipe("4-side", true);
            // Fast flick right (toward ws1).
            move("4-side", 30, 10);
            move("4-side", 120, 10);
            lift("4-side", false, 5);
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("workspace = '1'") !== -1);

            // Wait for animation to finish at +1 while compositor has not yet confirmed.
            tryCompare(workspaceSwipeAnimation, "running", false, 1000);
            compare(root.workspaceSwipeProgress, 1);
            verify(root.workspaceSwipe !== null);
            compare(root.workspaceSwipe.animationDone, true);
            compare(root.workspaceSwipe.compositorDone, false);
            verify(Hyprland.workspaceRefreshes >= 1);

            // Now compositor confirms.
            mon1.activeWorkspace = ws1;
            Hyprland.focusedWorkspace = ws1;
            Hyprland.activeToplevel = null;
            root.handleDisplayStateChanged();
            compare(root.workspaceSwipe, null);
            compare(root.workspaceSwipeProgress, 0);
            // Active toplevel unavailable -> selects first destination window on DP-1.
            compare(root.selectedToplevel, topA);
            compare(root.originToplevel, topB);

            // Late events after completion are ignored.
            move("4-side", 200, 10);
            lift("4-side", false, 5);
            compare(root.workspaceSwipe, null);
            compare(root.workspaceSwipeProgress, 0);
        }

        function test_commitConfirmationTimeoutRecoversCleanly() {
            workspaceSwipeConfirmTimeout.interval = 80;
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", 200, 10);
            lift("4-side", false, 5);
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
            verify(root.refreshCalls >= 1);
            tryCompare(root, "workspaceSwipeGeometryLocked", false, 500);
            workspaceSwipeConfirmTimeout.interval = 450;
        }

        function test_guardsAndExternalCancellation() {
            // Reject starts in All scope, Settings, Quick Look, dragging, or vertical track.
            root.workspaceScope = "all";
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe, null);

            root.workspaceScope = "current";
            root.settingsOpen = true;
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe, null);
            root.settingsOpen = false;

            root.previewToplevel = topB;
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe, null);
            root.previewToplevel = null;

            root.draggedToplevel = topB;
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe, null);
            root.draggedToplevel = null;

            root.gestureTrack = { slot: "4-up" };
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe, null);
            root.gestureTrack = null;

            // Unexpected external workspace jump during tracking cancels.
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", -90, 10);
            mon1.activeWorkspace = ws3;
            root.handleDisplayStateChanged();
            compare(root.workspaceSwipe, null);
            compare(root.workspaceSwipeProgress, 0);

            // Scope switch cancels active swipe.
            mon1.activeWorkspace = ws2;
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", -90, 10);
            root.setWorkspaceScope("all");
            compare(root.workspaceSwipe, null);
            compare(root.workspaceSwipeProgress, 0);
            root.workspaceScope = "current";

            // Monitor loss cancels active swipe.
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", -90, 10);
            Hyprland.monitors.values = [mon2];
            root.handleDisplayStateChanged();
            compare(root.workspaceSwipe, null);
            Hyprland.monitors.values = [mon1, mon2];
        }

        function test_multiMonitorTargetsFiltersAndEmptyPlaceholder() {
            // 1. all-monitors targets pointer display (HDMI-A-1), not keyboard display (DP-1).
            root.pointerSurface = { hasGrid: true, screenName: "HDMI-A-1" };
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe.gridScreen, "HDMI-A-1");
            compare(root.workspaceSwipe.monitorScreen, "HDMI-A-1");
            compare(root.workspaceSwipe.originWorkspaceId, 11);
            compare(root.workspaceSwipe.leftNeighbor.id, 12);
            compare(root.workspaceSwipe.rightNeighbor, null);
            root.cancelWorkspaceSwipe();

            // 2. per-monitor targets opening display even if pointer is elsewhere.
            root.multiMonitorMode = "per-monitor";
            root.effectiveOverviewScreenName = "DP-1";
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe.gridScreen, "DP-1");
            compare(root.workspaceSwipe.monitorScreen, "DP-1");
            root.cancelWorkspaceSwipe();

            // 3. mirrored targets single grid on DP-1, paging monitor owning focusedWorkspace (HDMI-A-1).
            root.multiMonitorMode = "mirrored";
            Hyprland.focusedWorkspace = ws11;
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe.gridScreen, "DP-1");
            compare(root.workspaceSwipe.monitorScreen, "HDMI-A-1");
            compare(root.workspaceSwipe.leftNeighbor.id, 12);
            root.cancelWorkspaceSwipe();

            // 4. Preserves search and app filters on explicit adjacent workspace,
            //    and includes pinned windows on both pages.
            root.multiMonitorMode = "all-monitors";
            Hyprland.focusedWorkspace = ws2;
            compare(root.toplevelsForScreen("DP-1", ws1), [topA, topPinned]);
            root.filterText = "edi";
            compare(root.toplevelsForScreen("DP-1", ws1), [topA]);
            root.filterText = "";
            root.overviewMode = "app-windows";
            root.appKeys = ["code"];
            compare(root.toplevelsForScreen("DP-1", ws1), [topA]);
            compare(root.toplevelsForScreen("DP-1", ws2), []);
            root.overviewMode = "all-windows";
            root.appKeys = [];

            // 5. Empty placeholder added via + is reachable and commits cleanly.
            root.pointerSurface = null;
            mon1.activeWorkspace = ws3;
            Hyprland.focusedWorkspace = ws3;
            var placeholder = WorkspaceModel.placeholder(4, "DP-1");
            root.addedWorkspaces = [placeholder];
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe.leftNeighbor.id, 4);
            move("4-side", -200, 10);
            lift("4-side", false, 5);
            verify(Hyprland.dispatched[0].indexOf("workspace = '4'") !== -1);
            var ws4 = { id: 4, name: "4", monitor: mon1 };
            mon1.activeWorkspace = ws4;
            Hyprland.focusedWorkspace = ws4;
            root.handleDisplayStateChanged();
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.originToplevel, topB);
        }

        function test_nonInteractiveAndReducedMotion() {
            // gestureFollowsFingers = false: no live slide, animates on release.
            root.gestureFollowsFingers = false;
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", -40, 10);
            compare(root.workspaceSwipeProgress, 0, "stays still while fingers move");
            lift("4-side", false, 5);
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("workspace = '3'") !== -1);
            mon1.activeWorkspace = ws3;
            Hyprland.focusedWorkspace = ws3;
            root.handleDisplayStateChanged();
            tryCompare(root, "workspaceSwipe", null, 1000);

            // Style.reduceMotion = true: switches immediately on release with no slide animation.
            root.gestureFollowsFingers = true;
            Style.reduceMotion = true;
            Hyprland.dispatched = [];
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", 40, 10);
            compare(root.workspaceSwipeProgress, 0);
            lift("4-side", false, 5);
            compare(workspaceSwipeAnimation.running, false);
            compare(root.workspaceSwipe.animationDone, true);
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("workspace = '2'") !== -1);
            mon1.activeWorkspace = ws2;
            Hyprland.focusedWorkspace = ws2;
            root.handleDisplayStateChanged();
            compare(root.workspaceSwipe, null);
            compare(root.workspaceSwipeProgress, 0);
        }

        function test_suppressesActivationAndCloseDuringSwipe() {
            var closed = 0;
            topB.wayland = { close: function () { closed++; } };
            root.beginWorkspaceSwipe("3-side", false);
            move("3-side", -300, 10);
            fuzzyCompare(root.workspaceSwipeProgress, -1, 0.001);

            root.activate(topB);
            root.requestClose(topB);
            compare(root.dismissCalls, 0, "activate is suppressed while paging");
            compare(root.pendingActivation, null);
            compare(root.closingToplevels.length, 0, "requestClose is suppressed while paging");
            wait(20);
            compare(closed, 0);

            root.cancelWorkspaceSwipe();
            root.requestClose(topB);
            compare(root.closingToplevels.length, 1);
            tryVerify(function () { return closed === 1; }, 500);
        }

        function test_movedTargetAndConfirmedReversionCancelCleanly() {
            // 1. Target workspace moves to another monitor while fingers are down.
            root.beginWorkspaceSwipe("3-side", false);
            compare(root.workspaceSwipe.leftNeighbor.id, 1);
            move("3-side", -200, 10);
            ws1.monitor = mon2;
            lift("3-side", false, 5);
            compare(Hyprland.dispatched.length, 0, "moved target is not dispatched");
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
            ws1.monitor = mon1;

            // 1b. Placeholder on DP-1 is rejected if another monitor creates
            //     that workspace id while fingers are down.
            mon1.activeWorkspace = ws3;
            Hyprland.focusedWorkspace = ws3;
            root.addedWorkspaces = [WorkspaceModel.placeholder(4, "DP-1")];
            root.beginWorkspaceSwipe("4-side", true);
            compare(root.workspaceSwipe.leftNeighbor.id, 4);
            move("4-side", -200, 10);
            var ws4Other = { id: 4, name: "4", monitor: mon2 };
            root.allWorkspaces = root.allWorkspaces.concat([ws4Other]);
            lift("4-side", false, 5);
            compare(Hyprland.dispatched.length, 0, "placeholder claimed by another monitor is not dispatched");
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);
            root.allWorkspaces = [ws1, ws2, ws3, ws11, ws12];
            root.addedWorkspaces = [];
            mon1.activeWorkspace = ws2;
            Hyprland.focusedWorkspace = ws2;

            // 2. Compositor confirms target before animation finishes, then externally
            //    switches back to origin before animation finishes -> must cancel.
            root.beginWorkspaceSwipe("3-side", false);
            move("3-side", -180, 10);
            clock += 250;
            lift("3-side", false, 10);
            compare(Hyprland.dispatched.length, 1);

            mon1.activeWorkspace = ws1;
            Hyprland.focusedWorkspace = ws1;
            root.handleDisplayStateChanged();
            verify(root.workspaceSwipe !== null && root.workspaceSwipe.compositorDone === true);

            // External switch back to origin before animation completes.
            mon1.activeWorkspace = ws2;
            Hyprland.focusedWorkspace = ws2;
            root.handleDisplayStateChanged();
            compare(root.workspaceSwipe, null, "reversion back to origin cancels settling swipe");
            compare(root.workspaceSwipeProgress, 0);
            compare(root.selectedToplevel, topB, "selection is not overwritten after cancelled reversion");
        }

        function test_rapidSecondSwipeChainedDuringConfirmedSettling() {
            // Start on ws1 (invert=true: left -> ws2, then left -> ws3).
            mon1.activeWorkspace = ws1;
            Hyprland.focusedWorkspace = ws1;
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", -180, 10);
            lift("4-side", false, 5);
            compare(root.workspaceSwipe.phase, "settling");
            compare(workspaceSwipeAnimation.running, true);

            // Compositor confirms ws2 while animation is still running.
            mon1.activeWorkspace = ws2;
            Hyprland.focusedWorkspace = ws2;
            root.handleDisplayStateChanged();
            verify(root.workspaceSwipe !== null && root.workspaceSwipe.compositorDone === true);

            // Second swipe starts immediately while first animation is still in flight.
            root.beginWorkspaceSwipe("4-side", true);
            verify(root.workspaceSwipe !== null);
            compare(root.workspaceSwipe.phase, "tracking");
            compare(root.workspaceSwipe.originWorkspaceId, 2);
            compare(root.workspaceSwipe.leftNeighbor.id, 3);
            compare(root.workspaceSwipeGeometryLocked, true);
            move("4-side", -210, 10);
            lift("4-side", false, 5);
            compare(Hyprland.dispatched.length, 2);
            verify(Hyprland.dispatched[1].indexOf("workspace = '3'") !== -1);

            mon1.activeWorkspace = ws3;
            Hyprland.focusedWorkspace = ws3;
            root.handleDisplayStateChanged();
            tryCompare(root, "workspaceSwipe", null, 1000);
            compare(root.workspaceSwipeProgress, 0);

            // Bounce-back settling (targetDir === 0) also yields immediately to a new swipe.
            root.beginWorkspaceSwipe("4-side", true);
            move("4-side", 60, 10);
            clock += 200;
            lift("4-side", false, 10);
            compare(root.workspaceSwipe.phase, "settling");
            compare(root.workspaceSwipe.targetDir, 0);
            root.beginWorkspaceSwipe("4-side", true);
            verify(root.workspaceSwipe !== null && root.workspaceSwipe.phase === "tracking");
            compare(root.workspaceSwipe.originWorkspaceId, 3);
        }
    }
}
