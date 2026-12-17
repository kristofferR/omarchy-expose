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

    // What a cell of the settings grid shows: Omarchy's default while it
    // runs, the chosen action once Exposé's has its place, and "In use" only
    // for a gesture of the user's own.
    function test_cellsShowOmarchysDefaults() {
        var omarchy = ["3-down", "3-left", "3-right", "3-up", "4-down", "4-left", "4-right"];
        compare(Gestures.cell("3-down", "off", "taken", false, omarchy), { value: "off", omarchy: "menu", inUse: false });
        compare(Gestures.cell("3-up", "off", "taken", false, omarchy), { value: "off", omarchy: "console", inUse: false });
        compare(Gestures.cell("3-side", "off", "taken", false, omarchy), { value: "off", omarchy: "switchWorkspace", inUse: false });
        // Exposé's default on four fingers down waits behind Omarchy's fullscreen.
        compare(Gestures.cell("4-down", "app-windows", "taken", false, omarchy), { value: "off", omarchy: "fullscreen", inUse: false });
        // Chosen, it takes its place, and Off would mean fullscreen again.
        compare(Gestures.cell("4-down", "app-windows", "on", true, omarchy), { value: "app-windows", omarchy: "fullscreen", inUse: false });
        compare(Gestures.cell("4-side", "workspaces", "on", true, omarchy), { value: "workspaces", omarchy: "moveWindow", inUse: false });
        compare(Gestures.cell("4-up", "all-windows", "on", false, omarchy), { value: "all-windows", omarchy: "", inUse: false });
        // Omarchy's gesture there, but the config had removed it: Off is off.
        compare(Gestures.cell("3-down", "off", "free", false, omarchy), { value: "off", omarchy: "", inUse: false });
        compare(Gestures.cell("3-down", "all-windows", "on", false, omarchy), { value: "all-windows", omarchy: "", inUse: false });
        // A gesture of the user's own.
        compare(Gestures.cell("4-up", "all-windows", "taken", false, omarchy), { value: "all-windows", omarchy: "", inUse: true });
        compare(Gestures.cell("3-pinch", "off", "taken", false, omarchy), { value: "off", omarchy: "", inUse: true });
        compare(Gestures.cell("3-down", "all-windows", "taken", true, omarchy), { value: "all-windows", omarchy: "", inUse: true });
        compare(Gestures.cell("3-down", "off", "taken", false, []), { value: "off", omarchy: "", inUse: true });
        // A default of Omarchy's this list has no name for.
        compare(Gestures.cell("4-up", "off", "taken", false, ["4-up"]), { value: "off", omarchy: "other", inUse: false });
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
