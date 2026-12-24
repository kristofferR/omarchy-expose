import QtQuick
import QtQuick.Window

// Offscreen runtime check for LivePreviewPacer.qml: exercises real Window
// frameSwapped signals, real Item.grabToImage pixel comparisons, and timer
// transitions with fake WindowCapture items.
Window {
    id: win
    visible: true
    width: 320
    height: 240
    color: "#111111"

    property int armedCount: 0
    property int offCaptureCount: 0
    property bool activeMoving: false
    property bool externalBurst: false
    property bool offMoving: false
    property int step: 0

    function fail(message) {
        console.log("FAIL: " + message);
        Qt.quit();
    }

    function require(cond, message) {
        if (!cond)
            fail(message);
    }

    // Simulated grid containing one visible-workspace card and one off-workspace card.
    Item {
        id: gridArea
        width: 320
        height: 160

        Rectangle {
            id: visibleCard
            x: 10; y: 10; width: 140; height: 140
            color: "#224466"
            property bool restarting: false
            property var source: ({ id: "vis" })
            property bool hasContent: true
            function captureOnce() {
                win.armedCount++;
                if (win.activeMoving || win.externalBurst)
                    activeAnswerTimer.restart();
            }
        }

        Rectangle {
            id: offCard
            x: 170; y: 10; width: 140; height: 140
            color: "#442266"
            property bool restarting: false
            property var source: ({ id: "off" })
            property bool hasContent: true
            function captureOnce() {
                win.offCaptureCount++;
                if (win.offMoving)
                    offCard.color = offCard.color === Qt.color("#442266") ? "#cc8822" : "#442266";
                else
                    externalBarWidget.tick();
            }
        }
    }

    // Simulates an external compositor redraw (e.g. a bar animation) outside
    // any WindowCapture so frameSwapped fires while card pixels stay identical.
    Rectangle {
        id: externalBarWidget
        x: 0; y: 220; width: 10; height: 10
        color: "#333333"
        function tick() { color = color === Qt.color("#333333") ? "#444444" : "#333333"; }
    }

    // Drives a quick answer to visibleCard.captureOnce when simulating motion
    // or external compositor commits (e.g. a bar animation that leaves window
    // pixels unchanged).
    Timer {
        id: activeAnswerTimer
        interval: 20
        repeat: false
        onTriggered: {
            if (win.activeMoving)
                visibleCard.color = visibleCard.color === Qt.color("#224466") ? "#22aa66" : "#224466";
            else
                externalBarWidget.tick();
        }
    }

    // Keeps visibleCard animating while liveActive is true and activeMoving is true.
    Timer {
        interval: 40
        repeat: true
        running: pacer.liveActive && win.activeMoving
        onTriggered: visibleCard.color = visibleCard.color === Qt.color("#224466") ? "#22aa66" : "#224466"
    }

    // Keeps offCard animating while liveActive is true and offMoving is true.
    Timer {
        interval: 40
        repeat: true
        running: pacer.liveActive && win.offMoving
        onTriggered: offCard.color = offCard.color === Qt.color("#442266") ? "#cc8822" : "#442266"
    }

    LivePreviewPacer {
        id: pacer
        active: true
        settled: true
        refreshRate: 60
        isVisibleWindow: function (top) { return top === "visible"; }
    }

    onFrameSwapped: pacer.noteFrameSwapped()

    Component.onCompleted: {
        pacer.registerCapture(visibleCard, "visible");
        stepTimer.start();
    }

    Timer {
        id: stepTimer
        interval: 50
        repeat: true
        property int elapsed: 0
        property int armedAtIdle: 0
        property int offCountBeforeReady: 0
        onTriggered: {
            elapsed += interval;
            // Step 0: static visible window settles from live -> armed within 900 ms.
            if (win.step === 0) {
                if (pacer.phase === "armed") {
                    win.require(!pacer.liveActive, "idle preview drops liveActive");
                    win.require(win.armedCount === 1, "visible capture armed once, got " + win.armedCount);
                    armedAtIdle = win.armedCount;
                    win.step = 1;
                    elapsed = 0;
                } else if (elapsed > 1500) {
                    win.fail("did not settle to armed (phase=" + pacer.phase + ")");
                }
                return;
            }
            // Step 1: stays quiet for 250 ms while still, then runs an external
            // compositor burst (4 rapid swaps with identical card pixels) and
            // verifies liveActive NEVER turns true!
            if (win.step === 1) {
                if (elapsed === 250) {
                    win.require(pacer.phase === "armed", "stayed armed while idle (phase=" + pacer.phase + ")");
                    win.require(win.armedCount === armedAtIdle, "no self-feeding re-arms while idle");
                    win.externalBurst = true;
                    externalBarWidget.tick();
                } else if (elapsed > 250) {
                    win.require(!pacer.liveActive, "external bar burst must not promote liveActive");
                    if (win.armedCount >= armedAtIdle + 4) {
                        win.externalBurst = false;
                        // Wait for cooldown to pass? No: cooldown only skips verify,
                        // so let's reset via a clean active motion test after cooldown OR
                        // start active motion right after testing external burst!
                        win.step = 15;
                        elapsed = 0;
                    } else if (elapsed > 1500) {
                        win.fail("external burst did not complete (armed=" + win.armedCount + ")");
                    }
                }
                return;
            }
            // Step 15: after brief settle + cooldown, start real active-workspace motion.
            if (win.step === 15) {
                if (elapsed >= 2100 && pacer.phase === "armed") {
                    win.activeMoving = true;
                    visibleCard.color = "#22aa66";
                    win.step = 2;
                    elapsed = 0;
                } else if (elapsed > 3000) {
                    win.fail("did not settle back to armed after external burst (phase=" + pacer.phase + ")");
                }
                return;
            }
            // Step 2: active motion promotes to live within 1200 ms.
            if (win.step === 2) {
                if (pacer.phase === "live" && pacer.liveActive) {
                    win.activeMoving = false;
                    win.step = 3;
                    elapsed = 0;
                } else if (elapsed > 1500) {
                    win.fail("active motion did not promote to live (phase=" + pacer.phase + ", armed=" + win.armedCount + ")");
                }
                return;
            }
            // Step 3: once active motion stops, settles back to armed; register off-workspace card
            // and verify an active-card pixel change during off-workspace poll does NOT falsely promote!
            if (win.step === 3) {
                if (pacer.phase === "armed") {
                    pacer.registerCapture(offCard, "off-ws");
                    win.offMoving = false;
                    // Mutate visibleCard while offCard stays still — off-poll should NOT promote!
                    visibleCard.color = "#8844aa";
                    win.step = 4;
                    elapsed = 0;
                } else if (elapsed > 3500) {
                    win.fail("did not return to armed after motion stopped (phase=" + pacer.phase + ")");
                }
                return;
            }
            // Step 4: wait through one idle off-workspace poll (1200ms) -> stays out of live,
            // then move offCard while rapid 17ms unchanged visible replies keep arriving
            // (must NOT starve the off-workspace poll!).
            if (win.step === 4) {
                if (win.offCaptureCount >= 1 && pacer.phase === "armed") {
                    win.require(!pacer.liveActive, "active-card tick did not trick off-poll into live");
                    win.offMoving = true;
                    win.externalBurst = true;
                    activeAnswerTimer.interval = 17;
                    externalBarWidget.tick();
                    win.step = 5;
                    elapsed = 0;
                } else if (elapsed > 2600) {
                    win.fail("idle off-poll did not settle back to armed (phase=" + pacer.phase + ", offCaptures=" + win.offCaptureCount + ")");
                }
                return;
            }
            // Step 5: off-workspace poll still fires despite 17ms visible replies, detects pixel change, and promotes to live.
            if (win.step === 5) {
                if (pacer.phase === "live" && pacer.liveActive) {
                    win.externalBurst = false;
                    win.offMoving = false;
                    win.require(win.offCaptureCount >= 2, "off-workspace capture was polled despite rapid visible replies");
                    // Remove offCard and mark it unready (simulating a capture
                    // restarting after a workspace move) before settling to armed.
                    pacer.unregisterCapture(offCard);
                    offCard.hasContent = false;
                    pacer.registerCapture(offCard, "off-ws");
                    win.step = 6;
                    elapsed = 0;
                } else if (elapsed > 3000) {
                    win.fail("off-workspace pixel change was starved or did not promote to live (phase=" + pacer.phase + ", offCaptures=" + win.offCaptureCount + ")");
                }
                return;
            }
            // Step 6: once settled back to armed while offCard is unready, mark
            // offCard ready and notify noteCaptureReady() to start offPollTimer.
            if (win.step === 6) {
                if (pacer.phase === "armed") {
                    offCountBeforeReady = win.offCaptureCount;
                    offCard.hasContent = true;
                    win.offMoving = true;
                    pacer.noteCaptureReady();
                    win.step = 7;
                    elapsed = 0;
                } else if (elapsed > 3500) {
                    win.fail("did not return to armed with unready offCard (phase=" + pacer.phase + ")");
                }
                return;
            }
            // Step 7: offPollTimer started by noteCaptureReady() polls offCard and detects motion.
            if (win.step === 7) {
                if (pacer.phase === "live" && pacer.liveActive) {
                    win.require(win.offCaptureCount > offCountBeforeReady,
                        "late-ready off-workspace capture must be polled after noteCaptureReady()");
                    console.log("PASS: live preview pacer settles idle, wakes on active motion, detects off-workspace changes without starvation, and starts polling late-ready captures");
                    Qt.quit();
                } else if (elapsed > 2500) {
                    win.fail("late-ready off-workspace capture was not polled after noteCaptureReady() (phase=" + pacer.phase + ", offCaptures=" + win.offCaptureCount + ")");
                }
            }
        }
    }
}
