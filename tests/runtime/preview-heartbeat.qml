import QtQuick
import QtTest

Item {
    id: root
    width: 640
    height: 480

    property var stills: ({})
    signal stillsNeeded(var batch)
    // The tests drive the beat themselves unless they turn this on.
    property bool livePreviews: false
    property bool opened: true
    property bool surfaceMounted: true
    property bool motionSettled: true
    property var workspaceSwipe: null

// OVERVIEW CODE

    SignalSpy {
        id: draws
        target: root
        signalName: "captureDrawNeeded"
    }

    Component {
        id: captureComponent
        MockCapture {
            // What the window shows; a grab reads it.
            property string pixels: "a"
            property int grabs: 0
            keeper: root
            source: ({})
            liveWanted: true
            width: 400
            height: 300
            customGrab: function (callback) {
                grabs++;
                callback({ image: pixels });
                return true;
            }
        }
    }

    Rectangle {
        id: swatch
        width: 40
        height: 40
    }

    TestCase {
        name: "PreviewHeartbeat"
        when: windowShown

        property int beat: 0
        property var capture: null

        function init() {
            root.livePreviews = false;
            root.motionSettled = true;
            root.workspaceSwipe = null;
            root.stills = {};
            beat = 0;
            capture = captureComponent.createObject(root);
        }

        function cleanup() {
            if (capture)
                capture.destroy();
            capture = null;
            wait(0);
            compare(root.liveCaptures, 0);
        }

        // Runs beats, 100 ms each; `draw` gets each beat's time first.
        function run(beats, draw) {
            for (var index = 0; index < beats; index++) {
                beat++;
                if (draw)
                    draw(beat * 100);
                root.previewBeat(beat);
            }
        }

        function settle() {
            run(20);
            compare(capture.live, false);
        }

        function test_unchangedWindowGoesIdleAndIsSampledUnderHalfASecond() {
            compare(capture.live, true);
            compare(root.liveCaptures, 1);
            run(14);
            compare(capture.live, true);
            run(6);
            compare(capture.live, false);
            compare(root.liveCaptures, 0);
            var asked = capture.framesAsked;
            run(40);
            compare(capture.framesAsked - asked, 10);
        }

        function test_movingWindowStaysLiveOnFewGrabs() {
            run(200, function (now) {
                capture.pixels = String(now);
                verify(capture.live);
            });
            verify(capture.grabs <= 30, capture.grabs + " grabs in 20 s");
            compare(capture.framesAsked, 0);
        }

        function test_motionWakesAnIdleWindow() {
            settle();
            // Within a second.
            run(10, function (now) { capture.pixels = String(now); });
            compare(capture.live, true);
        }

        function test_blinkingCursorIsNotMotion_data() {
            return [250, 300, 400, 500, 530, 600].map(function (half) { return { tag: String(half), half: half }; });
        }
        function test_blinkingCursorIsNotMotion(data) {
            // A busy shell runs its beats late.
            for (var stretch = 1; stretch < 1.1; stretch += 0.04) {
                for (var phase = 0; phase < data.half; phase += 50) {
                    capture.wake();
                    var blink = function (now) { capture.pixels = String(Math.floor((now * stretch + phase) / data.half) % 2); };
                    run(60, blink);
                    compare(capture.live, false);
                    run(60, function (now) {
                        blink(now);
                        compare(capture.live, false);
                    });
                }
            }
        }

        function test_resizeRestartAndReturnToLayoutGoLive() {
            settle();
            capture.sourceSize = Qt.size(500, 600);
            compare(capture.live, true);
            settle();
            root.stills = { window: { result: { url: "" }, area: 1 } };
            capture.stillKey = "window";
            capture.sourceSize = Qt.size(0, 0);
            capture.hasContent = false;
            // Neither a capture without a frame nor the still in its place.
            compare(capture.hasPicture, true);
            var grabs = capture.grabs;
            run(20);
            compare(capture.grabs, grabs);
            compare(capture.live, true);
            capture.sourceSize = Qt.size(500, 600);
            capture.hasContent = true;
            settle();
            capture.liveWanted = false;
            compare(capture.live, false);
            grabs = capture.grabs;
            run(20);
            compare(capture.grabs, grabs);
            capture.liveWanted = true;
            compare(capture.live, true);
        }

        function test_animationsKeepWindowsLiveWithoutGrabs_data() {
            return [{ tag: "opening", start: function () { root.motionSettled = false; } },
                { tag: "swipe", start: function () { root.workspaceSwipe = {}; } }];
        }
        function test_animationsKeepWindowsLiveWithoutGrabs(data) {
            settle();
            draws.clear();
            root.livePreviews = true;
            tryVerify(function () { return draws.count > 0; });
            data.start();
            compare(capture.live, true);
            var grabs = capture.grabs;
            wait(250);
            compare(capture.grabs, grabs);
            root.motionSettled = true;
            root.workspaceSwipe = null;
            compare(capture.live, false);
            compare(root.liveCaptures, 0);
            tryVerify(function () { return capture.grabs > grabs; });
        }

        // An idle capture answers after the beat that asked, so a grab shows
        // the frame before.
        function test_lateFramesStillTellMotionFromBlinking() {
            var shown = "";
            var asked = 0;
            capture.customGrab = function (callback) { callback({ image: shown }); return true; };
            var deliver = function (now, pixels) {
                if (capture.live || capture.framesAsked > asked)
                    shown = capture.pixels;
                asked = capture.framesAsked;
                capture.pixels = pixels;
            };
            for (var phase = 0; phase < 500; phase += 100) {
                run(60, function (now) { deliver(now, String(Math.floor((now + phase) / 500) % 2)); });
                compare(capture.live, false);
            }
            run(14, function (now) { deliver(now, String(now)); });
            compare(capture.live, true);
        }

        function test_lateGrabDoesNotStopIdleCaptures() {
            settle();
            capture.customGrab = function () { return true; };
            var asked = capture.framesAsked;
            run(40);
            compare(capture.framesAsked - asked, 10);
        }

        function test_captureOutOfRetriesNeedsNoDrawing() {
            capture.failures = 6;
            capture.hasContent = false;
            compare(root.liveCaptures, 1);
            tryCompare(root, "liveCaptures", 0, 2000);
            compare(capture.live, true);
            capture.hasContent = true;
            compare(root.liveCaptures, 1);
        }

        function test_obsoleteGrabsAreDropped() {
            var callbacks = [];
            capture.customGrab = function (callback) { callbacks.push(callback); return true; };
            run(10);
            // One at a time, however late it is.
            compare(callbacks.length, 1);
            capture.sourceSize = Qt.size(500, 600);
            callbacks[0]({ image: "old size" });
            compare(capture.lastGrab, null);
            run(1);
            compare(callbacks.length, 2);
            capture.liveWanted = false;
            capture.liveWanted = true;
            callbacks[1]({ image: "before it was hidden" });
            compare(capture.lastGrab, null);
            run(1);
            compare(callbacks.length, 3);
            capture.destroy();
            capture = null;
            wait(0);
            compare(root.liveCaptures, 0);
            failOnWarning(/.*/);
            callbacks[2]({ image: "gone" });
        }

        function test_eachWindowIsCountedAndSampledOnItsOwn() {
            var video = captureComponent.createObject(root);
            compare(root.liveCaptures, 2);
            run(40, function (now) { video.pixels = String(now); });
            compare(capture.live, false);
            compare(video.live, true);
            compare(root.liveCaptures, 1);
            video.destroy();
            wait(0);
            compare(root.liveCaptures, 0);
        }

        // On another display these only arrive because it is made to draw.
        function test_everyAskedFrameAsksTheDisplaysToDraw() {
            settle();
            run(4 - beat % 4);
            root.captureAsked = false;
            run(1, function (now) { capture.pixels = String(now); });
            compare(root.captureAsked, false);
            run(3);
            compare(root.captureAsked, true);
            root.captureAsked = false;
            run(1);
            compare(root.captureAsked, true);
        }

        function test_refusedGrabIsRetried() {
            var tries = 0;
            capture.customGrab = function () { tries++; return false; };
            run(8);
            compare(tries, 2);
        }

        // The heartbeat rests on QML comparing grabbed images by their pixels.
        function test_grabbedImagesCompareByPixels() {
            var results = [];
            function grab(color) {
                swatch.color = color;
                var count = results.length;
                verify(swatch.grabToImage(function (result) { results.push(result); }, Qt.size(16, 16)));
                tryVerify(function () { return results.length > count; });
            }
            grab("red");
            grab("red");
            grab("blue");
            verify(!(results[0].image !== results[1].image));
            verify(results[1].image !== results[2].image);
        }
    }
}
