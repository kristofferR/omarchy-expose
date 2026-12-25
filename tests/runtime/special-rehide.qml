import QtQuick
import QtTest
import "Hyprland.js" as Hyprland
import "Quickshell.js" as Quickshell

Item {
    id: root

    // What open() and startDismiss() use besides the code under test. One that
    // starts using something else needs it here too.
    property bool opened: false
    property bool openingPending: false
    property bool surfaceMounted: true
    property bool awaitingFloatingActivation: false
    property bool dismissNotifyShell: false
    property bool desktopAfterDismiss: false
    property int backgroundBlurReleasePhase: 0
    property bool backgroundBlurActive: false
    property bool backgroundBlurReady: false
    property bool backgroundBlurStopping: false
    property int backgroundBlurSeq: 0
    property string backgroundBlurPendingCommand: ""
    property int activationRestoreWorkspaceId: -1
    property string filterText: ""
    property string workspaceScope: ""
    property string initialWorkspaceScope: "all"
    property var allToplevels: []
    property var originToplevel: null
    function restPointer() {}
    property var pointerSurface: null
    property var draggedToplevel: null
    property var reorderTarget: null
    property var pendingActivation: null
    property var pendingWorkspace: null
    property var closingWorkspaces: null
    property var closingCardToplevels: null
    property var closingScreenToplevels: null
    property var closingDeadToplevels: []
    property string keyboardScreenName: ""
    property var addedWorkspaces: []
    property var stills: ({})
    function clearStills() { root.stills = {}; }
    property var animationReplay: null
    property var glideLandingTop: null
    property var glideLandingWorkspaces: ({})
    property var appKeys: []
    // From the gestures that follow the fingers, which open() and startDismiss() release.
    property var gestureTrack: null
    function releaseGestureTrack() {}
    function stopGestureCatchUp() {}
    function cancelWorkspaceSwipe() {}
    QtObject { id: gestureTrackTimeout; function stop() {} }
    function payloadOptions() { return {}; }
    function appKeysFor() { return []; }
    function stopGlideGate() {}
    function requestBackgroundBlurOpen() {}
    function requestBackgroundBlurClose() {}
    function syncBackgroundBlurResident() {}
    function closeSettings() {}
    function clearPreview() {}
    function beginExitMotion() {}
    function animateMotionTo() {}
    function refreshHyprlandState() {}
    function applyToplevelMetadata() {}
    function focusKeyboardSurface() {}
    function workspaceForScreen(name) { return null; }
    function toplevelsOnScreen(name) { return []; }
    function toplevelsForScreen(name) { return []; }
    QtObject { id: floatingActivationTimeout; function stop() {} }
    QtObject { id: movedWindowRefresh; function stop() {} }
    QtObject { id: sessionOrderSettle; function stop() {} }
    QtObject { id: compositorBorders; function refresh() {} }
    QtObject { id: backgroundBlurSession; property bool running: false }

// OVERVIEW CODE

    TestCase {
        name: "SpecialRehide"

        readonly property string special: "special:term"

        function init() {
            root.clearSpecialRehide();
            root.shownSpecials = {};
            root.pendingActivation = null;
            root.pendingWorkspace = null;
            Hyprland.dispatched.length = 0;
        }

        // Closes an overview opened from a window on `workspace`, whose display
        // showed the special workspace `shown` at the last refresh.
        function closeFrom(workspace, shown) {
            root.originToplevel = {
                address: "aaa1",
                workspace: { name: workspace },
                monitor: { name: "DP-1", lastIpcObject: { specialWorkspace: { name: shown } } }
            };
            root.opened = true;
            root.startDismiss(false);
        }

        // Hyprland's events: the window now focused, and the special workspace
        // a display now shows.
        function focused(address) { root.handleSpecialRehideEvent({ name: "activewindowv2", data: address }); }
        function shows(data) { root.handleSpecialRehideEvent({ name: "activespecial", data: data }); }

        function handBack() {
            focused("");
            focused("aaa1");
            shows(special + ",DP-1");
        }

        function test_returningFocusHidesItAgain() {
            closeFrom(special, "");
            handBack();
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf("hl.get_monitor('DP-1')") !== -1);
            verify(Hyprland.dispatched[0].indexOf("set_special_workspace(nil)") !== -1);
            // Only once: the next time, someone asked for it.
            handBack();
            compare(Hyprland.dispatched.length, 1);
        }

        // Another one may be showing by the time Hyprland runs the command.
        function test_hyprlandChecksItIsStillShown_data() {
            return [
                { tag: "plain", name: "special:term", lua: "shown.name == 'special:term' then" },
                { tag: "quotes", name: "special:it's a \\ one", lua: "shown.name == 'special:it\\'s a \\\\ one' then" }
            ];
        }

        function test_hyprlandChecksItIsStillShown(data) {
            closeFrom(data.name, "");
            focused("aaa1");
            shows(data.name + ",DP-1");
            compare(Hyprland.dispatched.length, 1);
            verify(Hyprland.dispatched[0].indexOf(data.lua) !== -1, Hyprland.dispatched[0]);
        }

        function test_onlyAHiddenSpecialWorkspaceCounts_data() {
            return [
                { tag: "ordinary workspace", workspace: "3", shown: "" },
                { tag: "special workspace already shown", workspace: special, shown: special }
            ];
        }

        function test_onlyAHiddenSpecialWorkspaceCounts(data) {
            closeFrom(data.workspace, data.shown);
            handBack();
            compare(Hyprland.dispatched.length, 0);
        }

        // Toggled by a key while the overview is open, after the last refresh.
        function test_eventsOutrankTheLastRefresh() {
            shows(",DP-1");
            closeFrom(special, special);
            handBack();
            compare(Hyprland.dispatched.length, 1);
        }

        function test_otherFocusCallsItOff() {
            closeFrom(special, "");
            focused("bbb2");
            handBack();
            compare(Hyprland.dispatched.length, 0);
        }

        function test_shownWithoutTheFocusIsLeftAlone() {
            closeFrom(special, "");
            shows(special + ",DP-1");
            compare(Hyprland.dispatched.length, 0);
        }

        function test_otherDisplayIsLeftAlone() {
            closeFrom(special, "");
            focused("aaa1");
            shows(special + ",DP-2");
            compare(Hyprland.dispatched.length, 0);
            // The display waited for still counts.
            shows(special + ",DP-1");
            compare(Hyprland.dispatched.length, 1);
        }

        // Another one shown first was asked for, and so is whatever follows.
        function test_otherSpecialWorkspaceIsLeftAlone() {
            closeFrom(special, "");
            focused("aaa1");
            shows("special:notes,DP-1");
            shows(special + ",DP-1");
            compare(Hyprland.dispatched.length, 0);
        }

        function test_noWindowHadTheFocus() {
            root.originToplevel = null;
            root.opened = true;
            root.startDismiss(false);
            compare(root.opened, false);
            handBack();
            compare(Hyprland.dispatched.length, 0);
        }

        // Escape pressed again during the closing animation.
        function test_closingTwiceKeepsWaiting() {
            closeFrom(special, "");
            focused("aaa1");
            root.startDismiss(false);
            shows(special + ",DP-1");
            compare(Hyprland.dispatched.length, 1);
        }

        function test_slowReturnStillCounts() {
            closeFrom(special, "");
            wait(200);
            handBack();
            compare(Hyprland.dispatched.length, 1);
        }

        function test_lateReturnIsLeftAlone() {
            closeFrom(special, "");
            verify(root.specialRehide !== null);
            tryCompare(root, "specialRehide", null, 1000);
            handBack();
            compare(Hyprland.dispatched.length, 0);
        }

        function test_reopeningCallsItOff() {
            closeFrom(special, "");
            Hyprland.activeToplevel = root.originToplevel;
            root.open("{}");
            compare(root.opened, true);
            handBack();
            compare(Hyprland.dispatched.length, 0);
        }

        function test_aChoiceIsLeftAlone_data() {
            return [{ tag: "pendingActivation" }, { tag: "pendingWorkspace" }];
        }

        function test_aChoiceIsLeftAlone(data) {
            root[data.tag] = { id: 1 };
            closeFrom(special, "");
            handBack();
            compare(Hyprland.dispatched.length, 0);
        }
    }
}
