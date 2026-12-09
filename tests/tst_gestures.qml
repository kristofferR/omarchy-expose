import QtQuick
import QtTest
import "../Gestures.js" as Gestures
import "../SettingsSchema.js" as Schema

TestCase {
    name: "Gestures"

    function test_everySlotHasASetting() {
        compare(Gestures.slots.length, 8);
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
