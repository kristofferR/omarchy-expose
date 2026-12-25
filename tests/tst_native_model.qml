import QtQuick
import QtTest
import "../WindowModel.js" as WindowModel

TestCase {
    id: testCase
    name: "NativeWindowModel"

    Component {
        id: toplevelComponent

        QtObject {
            property string address: "abc123"
            property string title: "Window title"
            property var lastIpcObject: ({
                mapped: true,
                class: "native.class",
                initialClass: "native.initial",
                size: [1600, 1000],
                pinned: false
            })
            property var workspace: ({id: 2, name: "2"})
            property var monitor: ({id: 0, name: "DP-1"})
            property var wayland: ({appId: "wayland.app"})
        }
    }

    function createToplevel(properties) {
        var toplevel = toplevelComponent.createObject(testCase, properties || {});
        verify(toplevel !== null);
        return toplevel;
    }

    function test_formatsWorkspaceLabelBySlotOnlyWhenAsked() {
        compare(WindowModel.formatWorkspaceLabel("LG ULTRAFINE 508NTHMJJ505:3", "slot"), "3");
        compare(WindowModel.formatWorkspaceLabel("LG ULTRAFINE 508NTHMJJ505:3", "full"), "LG ULTRAFINE 508NTHMJJ505:3");
        compare(WindowModel.formatWorkspaceLabel("LG ULTRAFINE 508NTHMJJ505:3", undefined), "LG ULTRAFINE 508NTHMJJ505:3");
    }

    function test_leavesPlainAndSpecialWorkspaceLabelsAlone() {
        compare(WindowModel.formatWorkspaceLabel("2", "slot"), "2");
        compare(WindowModel.formatWorkspaceLabel("special:scratchpad", "slot"), "special:scratchpad");
        compare(WindowModel.formatWorkspaceLabel("notes", "slot"), "notes");
        compare(WindowModel.formatWorkspaceLabel(undefined, "slot"), "");
    }

    function test_minimizedWindowsAreNotOnASpecialWorkspace() {
        verify(WindowModel.isOnSpecialWorkspace({ workspace: { name: "special:scratchpad" } }));
        verify(!WindowModel.isOnSpecialWorkspace({ workspace: { name: "special:minimized" } }));
        verify(!WindowModel.isOnSpecialWorkspace({ workspace: { name: "3" } }));
        verify(!WindowModel.isOnSpecialWorkspace(null));
    }

    function test_numbersOmarchyMonitorBlocksLikeTheBar() {
        compare(WindowModel.formatWorkspaceLabel("14", "full"), "4");
        compare(WindowModel.formatWorkspaceLabel("20", "full"), "10");
        compare(WindowModel.formatWorkspaceLabel("21", "slot"), "1");
        compare(WindowModel.formatWorkspaceLabel(10, "full"), "10");
    }

    function test_labelsAndDetectsMinimizedWindows() {
        compare(WindowModel.formatWorkspaceLabel("special:minimized", "full"), "Minimized");
        compare(WindowModel.formatWorkspaceLabel("special:minimized", "slot"), "Minimized");
        var toplevel = createToplevel();
        verify(!WindowModel.isMinimized(toplevel));
        toplevel.workspace = ({id: -98, name: "special:minimized"});
        verify(WindowModel.isMinimized(toplevel));
        toplevel.workspace = null;
        verify(!WindowModel.isMinimized(toplevel));
        toplevel.destroy();
    }

    function test_usesStableNativeAddress() {
        var toplevel = createToplevel();
        compare(WindowModel.addressFor(toplevel), "0xabc123");
        toplevel.address = "not-an-address";
        compare(WindowModel.addressFor(toplevel), "");
        toplevel.destroy();
    }

    function test_looksWindowsUpByIdentity() {
        var first = createToplevel();
        var second = createToplevel();
        var other = createToplevel();
        // The same address, as a window closed and another opened can have.
        verify(WindowModel.keyFor(first) !== WindowModel.keyFor(second));
        var windows = WindowModel.byWindow([first, second]);
        verify(WindowModel.has(windows, first) && WindowModel.has(windows, second));
        verify(!WindowModel.has(windows, other));
        verify(!WindowModel.has(windows, null));
        compare(WindowModel.byWindow([first, second], function (top, index) { return index; })[WindowModel.keyFor(second)], 1);
        compare(WindowModel.keyFor({ address: "b2" }), "b2");
        // A deleted window, as the previous opening's list can still hold.
        other.destroy();
        wait(0);
        compare(WindowModel.keyFor(other), "");
        verify(!WindowModel.has(windows, other));
        first.destroy();
        second.destroy();
    }

    property var keyedWindows: []
    property var keyedRebuilds: ({ count: 0 })
    readonly property var keyedIndex: {
        testCase.keyedRebuilds.count++;
        return WindowModel.byWindow(testCase.keyedWindows);
    }

    // Quickshell announces every window's address again on each refresh; an
    // index over the windows must not be rebuilt once for each.
    function test_keysTieNoBindingToTheWindow() {
        testCase.keyedWindows = [createToplevel(), createToplevel()];
        var before = testCase.keyedRebuilds.count;
        testCase.keyedWindows.forEach(function (top) { top.addressChanged(); });
        compare(testCase.keyedRebuilds.count, before);
        compare(Object.keys(testCase.keyedIndex).length, 2);
        testCase.keyedWindows.forEach(function (top) { top.destroy(); });
        testCase.keyedWindows = [];
    }

    function test_prefersWaylandAppIdWithNativeFallback() {
        var toplevel = createToplevel();
        compare(WindowModel.appIdFor(toplevel), "wayland.app");
        toplevel.wayland.appId = "";
        compare(WindowModel.appIdFor(toplevel), "native.class");
        toplevel.lastIpcObject = ({initialClass: "native.initial"});
        compare(WindowModel.appIdFor(toplevel), "native.initial");
        toplevel.destroy();
    }

    function test_excludesUnmappedOrUncapturableWindows() {
        var toplevel = createToplevel();
        verify(WindowModel.isEligible(toplevel));
        toplevel.lastIpcObject = ({mapped: false});
        verify(!WindowModel.isEligible(toplevel));
        toplevel.lastIpcObject = ({mapped: true});
        toplevel.wayland = null;
        verify(!WindowModel.isEligible(toplevel));
        toplevel.destroy();
    }

    function test_matchesWorkspaceIdentityAndPinnedWindows() {
        var toplevel = createToplevel();
        verify(WindowModel.isOnWorkspace(toplevel, {id: 2, name: "2"}));
        verify(!WindowModel.isOnWorkspace(toplevel, {id: 3, name: "3"}));
        toplevel.lastIpcObject = ({pinned: true});
        verify(WindowModel.isOnWorkspace(toplevel, {id: 3, name: "3"}));
        toplevel.destroy();
    }

    function test_matchesScreenOnlyInPerMonitorMode() {
        var toplevel = createToplevel();
        verify(WindowModel.isOnScreen(toplevel, "DP-1", true));
        verify(!WindowModel.isOnScreen(toplevel, "HDMI-A-1", true));
        verify(WindowModel.isOnScreen(toplevel, "HDMI-A-1", false));
        toplevel.monitor = null;
        verify(!WindowModel.isOnScreen(toplevel, "DP-1", true));
        verify(WindowModel.isOnScreen(toplevel, "DP-1", false));
        toplevel.destroy();
    }

    function test_readsExactNativeAspectRatio() {
        var toplevel = createToplevel();
        compare(WindowModel.aspectRatioFor(toplevel), 1.6);
        toplevel.lastIpcObject = ({size: [1718, 130]});
        fuzzyCompare(WindowModel.aspectRatioFor(toplevel), 1718 / 130, 1e-6);
        toplevel.lastIpcObject = ({size: [297, 1102]});
        fuzzyCompare(WindowModel.aspectRatioFor(toplevel), 297 / 1102, 1e-6);
        toplevel.lastIpcObject = ({size: [10000, 100]});
        compare(WindowModel.aspectRatioFor(toplevel), 100);
        toplevel.lastIpcObject = ({size: [100, 10000]});
        compare(WindowModel.aspectRatioFor(toplevel), 0.01);
        toplevel.lastIpcObject = ({size: [0, 0]});
        compare(WindowModel.aspectRatioFor(toplevel), 1.6);
        toplevel.lastIpcObject = ({size: [NaN, 100]});
        compare(WindowModel.aspectRatioFor(toplevel), 1.6);
        toplevel.lastIpcObject = ({size: [100, Infinity]});
        compare(WindowModel.aspectRatioFor(toplevel), 1.6);
        toplevel.destroy();
    }

    // The layout from a report of windows left off screen after a wake: a wide
    // display and a turned one, with windows at their displays' own
    // coordinates instead of the desktop's.
    function test_findsWindowsOffEveryDisplay() {
        var monitors = [
            { x: 2000, y: -1015, width: 3440, height: 1440, scale: 1, transform: 0 },
            { x: 5440, y: -822, width: 2560, height: 1440, scale: 1, transform: 1 }
        ];
        function at(x, y, width, height) {
            return { lastIpcObject: { at: [x, y], size: [width, height] } };
        }
        verify(WindowModel.isOffScreen(at(43, 50, 645, 590), monitors));
        verify(WindowModel.isOffScreen(at(2339, 715, 1097, 720), monitors));
        verify(WindowModel.isOffScreen(at(9, 1650, 1412, 848), monitors));
        verify(!WindowModel.isOffScreen(at(2421, -846, 1200, 800), monitors));
        // Only on the turned display's lower half.
        verify(!WindowModel.isOffScreen(at(5500, 1500, 800, 200), monitors));
        // Partly on a display.
        verify(!WindowModel.isOffScreen(at(1900, 0, 200, 200), monitors));
        // Edges that only touch do not overlap.
        verify(WindowModel.isOffScreen(at(1800, 0, 200, 200), monitors));
    }

    function test_measuresDisplaysInLogicalPixels() {
        var scaled = [{ x: 0, y: 0, width: 3840, height: 2160, scale: 2, transform: 0 }];
        verify(WindowModel.isOffScreen({ lastIpcObject: { at: [2000, 100], size: [400, 300] } }, scaled));
        verify(!WindowModel.isOffScreen({ lastIpcObject: { at: [1800, 100], size: [400, 300] } }, scaled));
        compare(WindowModel.monitorRect({ x: 10, y: 20, width: 2560, height: 1440, scale: 1.6, transform: 3 }),
            { x: 10, y: 20, width: 900, height: 1600 });
    }

    function test_unknownPlacesAreNotOffScreen() {
        var window = { lastIpcObject: { at: [-5000, -5000], size: [400, 300] } };
        var display = { x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0 };
        verify(WindowModel.isOffScreen(window, [display]));
        verify(!WindowModel.isOffScreen(window, []));
        verify(!WindowModel.isOffScreen(window, undefined));
        verify(!WindowModel.isOffScreen(window, [display, {}]));
        verify(!WindowModel.isOffScreen({ lastIpcObject: { size: [400, 300] } }, [display]));
        verify(!WindowModel.isOffScreen({ lastIpcObject: { at: [-5000, -5000] } }, [display]));
    }

    function test_mostRecentIsTheFirstInFocusHistory() {
        compare(WindowModel.mostRecent([]), null);
        var only = createToplevel({ lastIpcObject: { focusHistoryID: 0 } });
        compare(WindowModel.mostRecent([only]), only);
        var older = createToplevel({ lastIpcObject: { focusHistoryID: 1 } });
        var newest = createToplevel({ lastIpcObject: { focusHistoryID: 0 } });
        compare(WindowModel.mostRecent([older, newest]), newest);
        compare(WindowModel.mostRecent([older, createToplevel({ lastIpcObject: {} })]), null);
    }

    function test_searchesAllNativeIdentityFields() {
        var toplevel = createToplevel();
        verify(WindowModel.searchTextFor(toplevel).includes("wayland.app"));
        verify(WindowModel.searchTextFor(toplevel).includes("native.class"));
        verify(WindowModel.searchTextFor(toplevel).includes("native.initial"));
        verify(WindowModel.searchTextFor(toplevel).includes("window title"));
        toplevel.destroy();
    }

    // App windows groups by app id only: a title naming another app, or an
    // app id that merely contains the key, never joins the group.
    function test_matchesAppByExactAppIdIgnoringCase() {
        var browser = createToplevel({ wayland: { appId: "Chromium" }, title: "foot - Chromium" });
        var terminal = createToplevel({ wayland: { appId: "foot" }, title: "chromium docs" });
        var webapp = createToplevel({ wayland: { appId: "chrome-chatgpt.com__-Default" } });
        compare(WindowModel.appKeyFor(browser), "chromium");
        verify(WindowModel.matchesApp(browser, ["chromium"]));
        verify(!WindowModel.matchesApp(terminal, ["chromium"]));
        verify(!WindowModel.matchesApp(webapp, ["chrome"]));
        verify(!WindowModel.matchesApp(browser, []));
        verify(WindowModel.matchesApp(terminal, ["chromium", "foot"]));
    }

    function test_readsAppKeysFromCommaSeparatedIds() {
        compare(WindowModel.appKeysFrom(" org.gnome.Nautilus, Thunar ,,thunar"), ["org.gnome.nautilus", "thunar"]);
        compare(WindowModel.appKeysFrom(" , "), []);
        compare(WindowModel.appKeysFrom(undefined), []);
    }

    // Omarchy tags a window it minimizes with the workspace it left.
    function test_minimizedWindowBelongsToTheWorkspaceItLeft() {
        var toplevel = createToplevel({
            workspace: { id: -98, name: "special:minimized" },
            lastIpcObject: { tags: ["omarchy-titlebar*", "omarchy-minimized-from-3"] }
        });
        compare(WindowModel.minimizedFromId(toplevel), 3);
        verify(WindowModel.isOnWorkspace(toplevel, { id: 3, name: "3" }));
        verify(!WindowModel.isOnWorkspace(toplevel, { id: 2, name: "2" }));
        toplevel.lastIpcObject = ({ tags: [] });
        compare(WindowModel.minimizedFromId(toplevel), 0);
        verify(!WindowModel.isOnWorkspace(toplevel, { id: 3, name: "3" }));
        // Only a window still on the dock's workspace counts as minimized.
        toplevel.lastIpcObject = ({ tags: ["omarchy-minimized-from-3"] });
        toplevel.workspace = ({ id: 2, name: "2" });
        compare(WindowModel.minimizedFromId(toplevel), 0);
        verify(!WindowModel.isOnWorkspace(toplevel, { id: 3, name: "3" }));
        toplevel.destroy();
    }
}
