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
}
