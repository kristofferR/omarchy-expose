import QtQuick
import QtTest
import "../Gestures.js" as Gestures
import "../SettingsSchema.js" as Schema

TestCase {
    name: "Gestures"

    function test_everySlotHasASetting() {
        compare(Gestures.slots.length, 10);
        Gestures.slots.forEach(function (slot) {
            verify(Schema.isEnum(Gestures.keyFor(slot)), slot);
        });
        compare(Schema.read(null, Gestures.keyFor("4-up")), "all-windows");
        compare(Schema.read(null, Gestures.keyFor("4-down")), "app-windows");
        compare(Schema.read(null, Gestures.keyFor("3-up")), "off");
    }

    // Hyprland names pinches by zoom, so fingers coming together are pinchout.
    function test_helperArgumentsUseHyprlandsDirections() {
        compare(Gestures.helperArgument("4-up", "on"), "4-up:4:up:on");
        compare(Gestures.helperArgument("4-pinch", "on"), "4-pinch:4:pinchout:on");
        compare(Gestures.helperArgument("3-spread", "probe"), "3-spread:3:pinchin:probe");
    }

    function test_commandsAreStoredPerSlotAndTrimmed() {
        compare(Gestures.commandKeyFor("3-pinch"), "gesture3PinchCommand");
        compare(Gestures.commandFor({ gesture3PinchCommand: "  notify-send hi " }, "3-pinch"), "notify-send hi");
        compare(Gestures.commandFor({ gesture3PinchCommand: 4 }, "3-pinch"), "");
        compare(Gestures.commandFor(null, "3-pinch"), "");
    }

    // The line older setups have in input.lua becomes settings once: the ones
    // that do what the plain line did.
    function test_legacyLineBecomesSettingsOnce() {
        compare(Gestures.legacyWorkspaceGesture({ id: "x" }, "1"), { pauseWorkspaceSwipes: true });
        compare(Gestures.legacyWorkspaceGesture({ id: "x" }, "0"), { pauseWorkspaceSwipes: false, gesture3Side: "workspaces" });
        compare(Gestures.legacyWorkspaceGesture({ pauseWorkspaceSwipes: true }, "1"), null);
        compare(Gestures.legacyWorkspaceGesture({ pauseWorkspaceSwipes: false }, "1"), null);
        compare(Gestures.legacyWorkspaceGesture(null, "1"), null);
        compare(Gestures.legacyWorkspaceGesture({ id: "x" }, "2"), null);
        compare(Gestures.legacyWorkspaceGesture({ id: "x" }, "1:1"), null);
    }

    function test_swipeLeftAndRightIsASlotOfItsOwn() {
        compare(Schema.read(null, "gesture4Side"), "off");
        compare(Schema.normalize("gesture4Side", "workspaces", "off"), "workspaces");
        compare(Schema.normalize("gesture4Side", "all-windows", "workspaces"), "off");
        compare(Gestures.helperArgument("4-side", "on", true), "4-side:4:side:on:take");
        compare(Gestures.helperArgument("3-side", "probe", false), "3-side:3:side:probe");
        compare(Gestures.omarchyKeys("4-side"), ["4-left", "4-right"]);
        compare(Gestures.omarchyKeys("3-down"), ["3-down"]);
        compare(Gestures.omarchyKeys("4-pinch"), []);
        compare(Schema.read(null, "workspaceSwipeSpeed"), 100);
        compare(Schema.normalize("workspaceSwipeSpeed", 500, 100), 200);
        compare(Schema.read(null, "pauseWorkspaceSwipes"), false);
    }

    // A cell has what is stored for it, or Omarchy's gesture where Omarchy
    // defines one, and Exposé's own default elsewhere.
    function test_cellsDefaultToOmarchysGestures() {
        var omarchy = ["3-down", "3-left", "3-right", "3-up", "4-down", "4-left", "4-right"];
        compare(Gestures.actionFor("3-up", undefined, "off", omarchy), "omarchy-console");
        compare(Gestures.actionFor("4-down", undefined, "app-windows", omarchy), "omarchy-fullscreen");
        compare(Gestures.actionFor("4-side", undefined, "off", omarchy), "omarchy-move-window");
        compare(Gestures.actionFor("4-up", undefined, "all-windows", omarchy), "all-windows");
        compare(Gestures.actionFor("4-down", undefined, "app-windows", []), "app-windows");
        compare(Gestures.actionFor("4-down", "off", "app-windows", omarchy), "off");
        compare(Gestures.actionFor("3-down", undefined, "off", ["3-up"]), "off");
    }

    // What the helper is asked for: nothing at Omarchy's own gesture's home,
    // a take for anything else there, and a placement for one moved away.
    function test_helperArgumentsPlaceOmarchysGestures() {
        var omarchy = ["3-down", "3-left", "3-right", "3-up", "4-down", "4-left", "4-right"];
        compare(Gestures.helperArgumentFor("3-up", "omarchy-console", "on", omarchy, false), "3-up:3:up:probe");
        compare(Gestures.helperArgumentFor("3-up", "all-windows", "follow", omarchy, false), "3-up:3:up:follow:take");
        compare(Gestures.helperArgumentFor("3-down", "off", "on", omarchy, false), "3-down:3:down:probe:take");
        compare(Gestures.helperArgumentFor("4-up", "omarchy-console", "on", omarchy, false), "4-up:4:up:omarchy-3-up");
        compare(Gestures.helperArgumentFor("3-pinch", "omarchy-menu", "on", omarchy, false), "3-pinch:3:pinchout:omarchy-3-down");
        compare(Gestures.helperArgumentFor("4-side", "omarchy-switch-workspace", "on", omarchy, false), "4-side:4:side:omarchy-3-side:take");
        compare(Gestures.helperArgumentFor("3-side", "omarchy-switch-workspace", "on", omarchy, false), "3-side:3:side:probe");
        compare(Gestures.helperArgumentFor("3-side", "omarchy-switch-workspace", "on", omarchy, true), "3-side:3:side:omarchy-3-side:take");
        compare(Gestures.helperArgumentFor("4-side", "workspaces", "on", omarchy, true), "4-side:4:side:on:take");
        compare(Gestures.helperArgumentFor("4-up", "all-windows", "follow", [], false), "4-up:4:up:follow");
        compare(Gestures.helperArgumentFor("4-pinch", "off", "on", omarchy, false), "4-pinch:4:pinchout:probe");
    }

    function test_actionsFitTheirRow() {
        verify(Gestures.fitsSlot("4-up", "omarchy-console"));
        verify(Gestures.fitsSlot("3-pinch", "omarchy-fullscreen"));
        verify(!Gestures.fitsSlot("4-up", "omarchy-move-window"));
        verify(Gestures.fitsSlot("4-side", "omarchy-switch-workspace"));
        verify(!Gestures.fitsSlot("4-side", "omarchy-menu"));
        verify(!Gestures.fitsSlot("4-side", "all-windows"));
        verify(Gestures.fitsSlot("3-side", "workspaces"));
        verify(!Gestures.fitsSlot("3-up", "workspaces"));
        compare(Schema.normalize("gesture4Up", "omarchy-console", "all-windows"), "omarchy-console");
        compare(Schema.normalize("gesture4Side", "omarchy-switch-workspace", "off"), "omarchy-switch-workspace");
    }

    // "In use" is for a gesture of the user's own, never for Omarchy's own
    // gesture at its home.
    function test_cellsShowInUseOnlyForTheUsersGestures() {
        compare(Gestures.cell("3-up", "omarchy-console", "taken"), { value: "omarchy-console", inUse: false });
        compare(Gestures.cell("3-up", "all-windows", "on"), { value: "all-windows", inUse: false });
        compare(Gestures.cell("4-up", "all-windows", "taken"), { value: "all-windows", inUse: true });
        compare(Gestures.cell("4-up", "omarchy-console", "taken"), { value: "omarchy-console", inUse: true });
    }

    function test_updateAndEndEventsParse() {
        compare(Gestures.parseUpdate("3-up:120.5:9000"), { slot: "3-up", distance: 120.5, time: 9000 });
        compare(Gestures.parseUpdate("4-pinch:-12,5:0"), { slot: "4-pinch", distance: -12.5, time: 0 });
        compare(Gestures.parseUpdate("9-up:1:9000"), null);
        compare(Gestures.parseUpdate("3-up:x:9000"), null);
        compare(Gestures.parseUpdate("3-up::9000"), null);
        compare(Gestures.parseUpdate("3-up:1"), null);
        compare(Gestures.parseUpdate("3-up:1:x"), null);
        compare(Gestures.parseEnd("3-down:1:9000"), { slot: "3-down", cancelled: true, time: 9000 });
        compare(Gestures.parseEnd("3-down:0:9000"), { slot: "3-down", cancelled: false, time: 9000 });
        compare(Gestures.parseEnd("nonsense"), null);
    }

    function test_progressFollowsTheFingers() {
        compare(Gestures.progressFor(0, true), 0);
        compare(Gestures.progressFor(Gestures.travelDistance / 2, true), 0.5);
        compare(Gestures.progressFor(Gestures.travelDistance * 3, true), 1);
        compare(Gestures.progressFor(-40, true), 0);
        compare(Gestures.progressFor(Gestures.travelDistance / 4, false), 0.75);
    }

    function test_liftingFinishesTheWayTheFingersWent() {
        verify(Gestures.endsOpen(0.6, 0, true, false));
        verify(!Gestures.endsOpen(0.4, 0, true, false));
        verify(Gestures.endsOpen(0.2, 3, true, false), "a flick open");
        verify(!Gestures.endsOpen(0.8, -3, true, false), "a flick back");
        verify(!Gestures.endsOpen(0.9, 0, true, true), "a cancelled opening");
        verify(Gestures.endsOpen(0.1, 0, false, true), "a cancelled closing");
        verify(Gestures.followsFingers("all-windows"));
        verify(Gestures.followsFingers("app-windows"));
        verify(!Gestures.followsFingers("desktop"));
    }
}
