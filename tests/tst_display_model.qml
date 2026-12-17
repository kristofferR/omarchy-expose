import QtQuick
import QtTest
import "../DisplayModel.js" as DisplayModel
import "../GridLayout.js" as GridLayout
import "../WindowModel.js" as WindowModel

TestCase {
    name: "DisplayModel"

    function test_mountsOnlySelectedDisplayInExistingModes() {
        var screens = [{name: "DP-1"}, {name: "HDMI-A-1"}];
        compare(DisplayModel.mountedScreens(screens, screens[1], "mirrored", true).length, 1);
        compare(DisplayModel.mountedScreens(screens, screens[1], "mirrored", true)[0], screens[1]);
        compare(DisplayModel.mountedScreens(screens, screens[1], "per-monitor", true)[0], screens[1]);
        compare(DisplayModel.mountedScreens(screens, screens[1], "per-monitor", false).length, 0);
        compare(DisplayModel.backdropScreens(screens, screens[1], "mirrored", true)[0], screens[0]);
        compare(DisplayModel.backdropScreens(screens, screens[1], "per-monitor", true)[0], screens[0]);
    }

    function test_mountsEveryDisplayWithItsOwnWindows() {
        var screens = [{name: "DP-1"}, {name: "HDMI-A-1"}, {name: "DP-2"}, {name: "DP-3"}];
        var mounted = DisplayModel.mountedScreens(screens, screens[2], "all-monitors", true);
        compare(mounted.length, 4);
        for (var index = 0; index < screens.length; index++)
            compare(mounted[index], screens[index]);
        compare(DisplayModel.backdropScreens(screens, screens[2], "all-monitors", true).length, 0);

        verify(DisplayModel.usesOwnWindows("all-monitors"));
        verify(DisplayModel.usesOwnWindows("per-monitor"));
        verify(!DisplayModel.usesOwnWindows("mirrored"));
        var top = {monitor: {name: "DP-2"}};
        for (var screenIndex = 0; screenIndex < screens.length; screenIndex++)
            compare(WindowModel.isOnScreen(top, screens[screenIndex].name,
                DisplayModel.usesOwnWindows("all-monitors")), screenIndex === 2);
    }

    function test_unmountedAndMissingScreens() {
        var screens = [{name: "DP-1"}, null, {name: "DP-2"}];
        compare(DisplayModel.mountedScreens(screens, screens[0], "all-monitors", false).length, 0);
        compare(DisplayModel.mountedScreens(screens, screens[0], "all-monitors", true).length, 2);
        compare(DisplayModel.mountedScreens([], null, "all-monitors", true).length, 0);
        compare(DisplayModel.mountedScreens(screens, null, "per-monitor", true).length, 0);
        compare(DisplayModel.backdropScreens(screens, screens[0], "mirrored", false).length, 0);
    }

    function test_routesKeysToOpeningDisplay() {
        var openingTargets = ["opening grid"];
        var instances = [
            {acceptsKeyboard: false, keyboardTargets: ["other grid"]},
            {acceptsKeyboard: true, keyboardTargets: openingTargets},
            {acceptsKeyboard: false, keyboardTargets: ["another grid"]}
        ];
        compare(DisplayModel.keyboardTargets(instances), openingTargets);
        compare(DisplayModel.keyboardTargets([instances[0]]).length, 0);
    }

    function test_arrowNavigationCrossesDisplayBoundaries() {
        // Two displays' cards in desktop coordinates, left display first.
        var rects = [
            Qt.rect(-1500, 200, 300, 200),
            Qt.rect(-500, 200, 300, 200),
            Qt.rect(100, 220, 300, 200),
            Qt.rect(900, 220, 300, 200)
        ];
        compare(GridLayout.neighbourIndex(rects, 0, 1, 0), 1);
        compare(GridLayout.neighbourIndex(rects, 1, 1, 0), 2);
        compare(GridLayout.neighbourIndex(rects, 2, -1, 0), 1);
        compare(GridLayout.neighbourIndex(rects, 3, 1, 0), -1);
    }

    function test_frameTrackerIgnoresStaleParkedSwaps() {
        var tracker = DisplayModel.createFrameTracker();
        var token = DisplayModel.setFrameConfigured(tracker, true);
        verify(token > 0);

        // Even if hop 1 runs inside an earlier batched Qt.callLater event ahead
        // of queued parked sync/swap events, both parked signals are drained
        // before hop 2 advances to waitSync.
        compare(DisplayModel.advanceFrameDrain(tracker, token), 2);
        DisplayModel.recordFrameSynchronized(tracker);
        verify(!DisplayModel.recordFrameSwapped(tracker));

        // Hop 2 runs after pre-configure events are drained; an in-flight parked
        // swap without a post-drain sync is still ignored.
        compare(DisplayModel.advanceFrameDrain(tracker, token), 3);
        verify(!DisplayModel.recordFrameSwapped(tracker));

        // The first valid fullscreen sync + swap satisfies the gate at once.
        DisplayModel.recordFrameSynchronized(tracker);
        verify(DisplayModel.recordFrameSwapped(tracker));

        // An aborted frame before sync leaves no stale state; the next valid
        // fullscreen sync + swap is accepted immediately.
        compare(DisplayModel.setFrameConfigured(tracker, false), 0);
        var retryToken = DisplayModel.setFrameConfigured(tracker, true);
        compare(DisplayModel.advanceFrameDrain(tracker, retryToken), 2);
        compare(DisplayModel.advanceFrameDrain(tracker, retryToken), 3);
        DisplayModel.recordFrameSynchronized(tracker);
        verify(DisplayModel.recordFrameSwapped(tracker));

        // Rapid close + reopen invalidates earlier drain tokens.
        compare(DisplayModel.setFrameConfigured(tracker, false), 0);
        var staleToken = DisplayModel.setFrameConfigured(tracker, true);
        compare(DisplayModel.setFrameConfigured(tracker, false), 0);
        var freshToken = DisplayModel.setFrameConfigured(tracker, true);
        compare(DisplayModel.advanceFrameDrain(tracker, staleToken), 0);
        DisplayModel.recordFrameSynchronized(tracker);
        verify(!DisplayModel.recordFrameSwapped(tracker));
        compare(DisplayModel.advanceFrameDrain(tracker, freshToken), 2);
        compare(DisplayModel.advanceFrameDrain(tracker, freshToken), 3);
        DisplayModel.recordFrameSynchronized(tracker);
        verify(DisplayModel.recordFrameSwapped(tracker));

        // Reset invalidates an in-flight drain and issues a fresh token.
        compare(DisplayModel.setFrameConfigured(tracker, false), 0);
        var oldToken = DisplayModel.setFrameConfigured(tracker, true);
        var resetToken = DisplayModel.resetFrameTracker(tracker);
        verify(resetToken > oldToken);
        compare(DisplayModel.advanceFrameDrain(tracker, oldToken), 0);
        compare(DisplayModel.advanceFrameDrain(tracker, resetToken), 2);
        compare(DisplayModel.advanceFrameDrain(tracker, resetToken), 3);
        DisplayModel.recordFrameSynchronized(tracker);
        verify(DisplayModel.recordFrameSwapped(tracker));
    }
}
