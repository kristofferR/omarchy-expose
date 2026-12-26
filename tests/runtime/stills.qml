import QtQuick
import QtTest
import "Hyprland.js" as Hyprland
import "WindowModel.js" as WindowModel

Item {
    id: root
    width: 640
    height: 480

    property bool opened: true
    property bool surfaceMounted: true
    property var animationReplay: null
    property var closingToplevels: []
    property var allWorkspaces: []
    property int newWorkspaceIdValue: 4
    property int stillsChangedCount: 0

    onStillsChanged: stillsChangedCount++
    onSurfaceMountedChanged: {
        if (!root.surfaceMounted)
            root.clearStills();
    }

    function newWorkspaceIdForScreen(name) { return root.newWorkspaceIdValue; }

    QtObject {
        id: closingRelease
        function restart() {}
    }
    QtObject {
        id: movedWindowRefresh
        function restart() {}
    }

// OVERVIEW CODE

    Component {
        id: captureComponent
        MockCapture {
            keeper: root
            source: ({})
        }
    }

    TestCase {
        name: "PreviewStills"
        when: windowShown

        property var created: []

        function makeCapture(props) {
            var item = captureComponent.createObject(root, props);
            verify(item !== null);
            created.push(item);
            return item;
        }

        function makeWindow(address, workspaceId, pinned, onClose) {
            return {
                address: address,
                workspace: { id: workspaceId },
                monitor: { name: "DP-1" },
                lastIpcObject: { address: "0x" + address, pinned: pinned === true },
                wayland: { close: onClose || function () {} }
            };
        }

        function init() {
            root.opened = true;
            root.surfaceMounted = true;
            root.closingToplevels = [];
            root.allWorkspaces = [{ id: 1 }, { id: 2 }];
            root.clearStills();
            root.stillsChangedCount = 0;
            Hyprland.dispatched.length = 0;
            stillsExpiry.lifetime = 5000;
        }

        function cleanup() {
            for (var index = 0; index < created.length; index++)
                created[index].destroy();
            created = [];
            root.clearStills();
        }

        function test_requestCloseWaitsForNeighborGrabsAndSkipsClosingWindow() {
            var closed = 0;
            var closingTop = makeWindow("aaa1", 1, false, function () { closed++; });
            var neighborTop = makeWindow("bbb2", 1, false);
            var closingGrabbed = false;
            var neighborCallback = null;
            var capturedSize = Qt.size(0, 0);

            makeCapture({
                stillKey: WindowModel.keyFor(closingTop),
                width: 1200,
                height: 800,
                stillSize: Qt.size(600, 400),
                customGrab: function (cb) { closingGrabbed = true; return false; }
            });
            var neighborCapture = makeCapture({
                stillKey: WindowModel.keyFor(neighborTop),
                width: 1400,
                height: 1000,
                stillSize: Qt.size(1200, 800),
                stillDevicePixelRatio: 2,
                customGrab: function (cb, size) {
                    capturedSize = size;
                    neighborCallback = cb;
                    return true;
                }
            });

            root.requestClose(closingTop);
            compare(closingGrabbed, false);
            verify(neighborCallback !== null);
            // Physical cap of 960 px at DPR 2 requests 480x320 logical pixels;
            // fractional DPR floors so physical pixels never exceed 960.
            compare(capturedSize.width, 480);
            compare(capturedSize.height, 320);
            neighborCapture.stillDevicePixelRatio = 1.75;
            var fractionalSize = neighborCapture.stillGrabSize();
            verify(Math.round(fractionalSize.width * 1.75) <= 960);
            verify(Math.round(fractionalSize.height * 1.75) <= 960);
            neighborCapture.stillDevicePixelRatio = 2;
            // Close waits until the neighbor grab finishes.
            compare(root.closingToplevels.length, 0);
            compare(closed, 0);

            neighborCallback({ url: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" });
            compare(root.closingToplevels.length, 1);
            compare(root.stillsChangedCount, 1);
            verify(root.stills[WindowModel.keyFor(neighborTop)] !== undefined);
            compare(root.stills[WindowModel.keyFor(closingTop)], undefined);
            tryVerify(function () { return closed === 1; });
            // Neighbor drops content, keeps picture via still, then dismisses it on recovery.
            neighborCapture.hasContent = false;
            compare(neighborCapture.hasPicture, true);
            neighborCapture.hasContent = true;
            // A capture that ends again at once still has its still.
            neighborCapture.hasContent = false;
            compare(neighborCapture.hasPicture, true);
            neighborCapture.hasContent = true;
            wait(500);
            // A later unrelated capture loss does not bring the stale still back.
            neighborCapture.hasContent = false;
            compare(neighborCapture.hasPicture, false);
        }

        function test_retriesHurryOnlyWhileAStillStandsIn() {
            // Without a still, the wait is the usual one from the start.
            var plain = makeCapture({ width: 120, height: 80 });
            plain.hasContent = true;
            plain.hasContent = false;
            compare(plain.restarting, true);
            compare(plain.hurried, 0);
            compare(plain.failures, 1);

            var top = makeWindow("fa57", 1, false);
            var grabbed = null;
            var cap = makeCapture({
                stillKey: WindowModel.keyFor(top),
                width: 400,
                height: 300,
                stillSize: Qt.size(400, 300),
                customGrab: function (cb) { grabbed = cb; return true; }
            });
            cap.hasContent = true;
            root.moveToWorkspace(top, 2, "DP-1");
            grabbed({ url: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" });
            var restarts = [];
            var began = Date.now();
            cap.restartingChanged.connect(function () {
                if (cap.restarting)
                    restarts.push({ at: Date.now() - began, failures: cap.failures });
            });
            cap.hasContent = false;
            verify(cap.still !== null);

            // Four quick ones, about 1.1 s in all; the usual waits take 1.25 s
            // for the second alone. They do not use up the usual retries.
            tryVerify(function () { return restarts.length === 4; }, 2000);
            verify(restarts[1].at < 600, "second retry after " + restarts[1].at + " ms");
            verify(restarts[3].at < 1200, "fourth retry after " + restarts[3].at + " ms");
            compare(restarts[3].failures, 0);
            compare(cap.hurried, 4);

            // Then the usual second without a frame, and the usual waits.
            compare(cap.hurry, false);
            tryVerify(function () { return restarts.length === 5; }, 2000);
            verify(restarts[4].at - restarts[3].at >= 1000, "fifth retry " + (restarts[4].at - restarts[3].at) + " ms later");
            compare(cap.hurried, 4);
            compare(cap.failures, 1);

            // A frame gives the quick ones back.
            cap.hasContent = true;
            compare(cap.hurried, 0);
            compare(cap.failures, 0);
        }

        function test_siblingRecoveryKeepsStillForOtherCapture() {
            var top = makeWindow("51b1", 1, false);
            var key = WindowModel.keyFor(top);
            var cbs = [];
            var thumbCap = makeCapture({
                stillKey: key,
                width: 120,
                height: 80,
                stillSize: Qt.size(120, 80),
                customGrab: function (cb) { cbs.push(cb); return true; }
            });
            var cardCap = makeCapture({
                stillKey: key,
                width: 600,
                height: 400,
                stillSize: Qt.size(600, 400),
                customGrab: function (cb) { cbs.push(cb); return true; }
            });

            root.moveToWorkspace(top, 2, "DP-1");
            compare(cbs.length, 2);
            var pixel = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==";
            cbs[0]({ url: pixel });
            cbs[1]({ url: pixel });

            thumbCap.hasContent = false;
            cardCap.hasContent = false;
            compare(thumbCap.hasPicture, true);
            compare(cardCap.hasPicture, true);

            // Thumbnail recovering must not blank the card still waiting for its frame.
            thumbCap.hasContent = true;
            compare(cardCap.hasPicture, true);
            wait(500);
            // Thumbnail itself will not reuse the old still if it drops again.
            thumbCap.hasContent = false;
            compare(thumbCap.hasPicture, false);
            compare(cardCap.hasPicture, true);
        }

        function test_overlappingStalledBatchesBothRunAndExpiryClearsDuringPendingBatch() {
            var top = makeWindow("0f11", 1, false);
            var key = WindowModel.keyFor(top);
            var grabs = 0;
            makeCapture({
                stillKey: key,
                width: 400,
                height: 300,
                stillSize: Qt.size(400, 300),
                customGrab: function () { grabs++; return true; }
            });

            var firstRuns = 0;
            var secondRuns = 0;
            root.captureStillsBefore(function () { firstRuns++; });
            root.captureStillsBefore(function () { secondRuns++; });
            compare(grabs, 2);
            tryVerify(function () { return firstRuns === 1 && secondRuns === 1; }, 400);

            // Expiry drops older entries based on their own publication time,
            // even if another batch is pending and times out empty.
            root.stills = { staleKey: { result: { url: "" }, area: 1, expiresAt: Date.now() + 20 } };
            stillsExpiry.schedule(Date.now());
            var thirdRuns = 0;
            root.captureStillsBefore(function () { thirdRuns++; });
            tryVerify(function () { return root.stills.staleKey === undefined && thirdRuns === 1; }, 400);
        }

        function test_moveToWorkspaceBatchesGrabsPrefersLargerAndBoundsStalls() {
            var top = makeWindow("ccc3", 1, false);
            var key = WindowModel.keyFor(top);
            var callbacks = [];

            // Smaller thumbnail capture vs larger card capture for the same key.
            makeCapture({
                stillKey: key,
                width: 120,
                height: 80,
                stillSize: Qt.size(120, 80),
                customGrab: function (cb) {
                    callbacks.push(function () { cb({ url: "image://grab/small" }); });
                    return true;
                }
            });
            makeCapture({
                stillKey: key,
                width: 600,
                height: 400,
                stillSize: Qt.size(600, 400),
                customGrab: function (cb) {
                    callbacks.push(function () { cb({ url: "image://grab/large" }); });
                    return true;
                }
            });
            // Hidden capture is ignored.
            var hiddenGrabbed = false;
            makeCapture({
                stillKey: "hidden",
                visible: false,
                width: 400,
                height: 300,
                customGrab: function () { hiddenGrabbed = true; return true; }
            });

            // Invalid moves (same workspace / pinned) do not trigger grabs.
            root.moveToWorkspace(top, 1, "DP-1");
            compare(callbacks.length, 0);
            root.moveToWorkspace(makeWindow("pin1", 1, true), 2, "DP-1");
            compare(callbacks.length, 0);

            root.moveToWorkspace(top, 2, "DP-1");
            compare(hiddenGrabbed, false);
            compare(callbacks.length, 2);
            compare(Hyprland.dispatched.length, 0);

            // Finish large first, then small: larger still must win, single batch publish.
            callbacks[1]();
            compare(Hyprland.dispatched.length, 0);
            callbacks[0]();
            compare(Hyprland.dispatched.length, 1);
            compare(root.stillsChangedCount, 1);
            compare(root.stills[key].result.url, "image://grab/large");

            // A stalled grab dispatches after the bounded timeout without hanging.
            Hyprland.dispatched.length = 0;
            callbacks = [];
            root.moveToWorkspace(top, 2, "DP-1");
            compare(Hyprland.dispatched.length, 0);
            tryVerify(function () { return Hyprland.dispatched.length === 1; }, 400);
        }

        function test_offScreenSuppressesStillAndLateCallbacksAfterResetAreDropped() {
            var top = makeWindow("ddd4", 1, false);
            var key = WindowModel.keyFor(top);
            var pendingCb = null;
            var cap = makeCapture({
                stillKey: key,
                width: 400,
                height: 300,
                stillSize: Qt.size(400, 300),
                customGrab: function (cb) { pendingCb = cb; return true; }
            });

            root.moveToWorkspace(top, 2, "DP-1");
            verify(pendingCb !== null);
            // Unmounting clears the session; a late callback must not repopulate stills.
            root.surfaceMounted = false;
            root.surfaceMounted = true;
            pendingCb({ url: "image://grab/stale" });
            compare(root.stills[key], undefined);

            // Publish a fresh still; going off-screen invalidates it so
            // returning on-screen before live capture recovers does not reuse it.
            pendingCb = null;
            stillsExpiry.lifetime = 60;
            root.moveToWorkspace(top, 2, "DP-1");
            pendingCb({ url: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" });
            cap.hasContent = false;
            compare(cap.hasPicture, true);
            cap.stillAllowed = false;
            compare(cap.hasPicture, false);
            cap.stillAllowed = true;
            compare(cap.hasPicture, false);

            // Unused stills expire automatically.
            tryVerify(function () { return root.stills[key] === undefined; }, 400);
        }
    }
}
