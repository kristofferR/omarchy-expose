import QtQuick
import QtTest
import "../PreviewPacing.js" as PreviewPacing

TestCase {
    name: "PreviewPacing"

    function test_settleDelayScalesWithRefreshRateAndStaysUnderHyprlandTimeout() {
        compare(PreviewPacing.settleDelayMs(240), 45);
        compare(PreviewPacing.settleDelayMs(144), 45);
        compare(PreviewPacing.settleDelayMs(120), 45);
        compare(PreviewPacing.settleDelayMs(60), 57);
        compare(PreviewPacing.settleDelayMs(48), 68);
        compare(PreviewPacing.settleDelayMs(30), 99);
        compare(PreviewPacing.settleDelayMs(24), 120);
        // Very low or invalid rates stay bounded well below Hyprland's 500 ms timer.
        compare(PreviewPacing.settleDelayMs(5), 250);
        compare(PreviewPacing.settleDelayMs(0), 57);
        compare(PreviewPacing.settleDelayMs(NaN), 57);
        verify(PreviewPacing.settleDelayMs(5) < PreviewPacing.HYPRLAND_SHARE_TIMEOUT_MS);
    }

    function test_visibilityClassifiesActiveOffPinnedMinimizedAndSpecial() {
        var monitors = [
            {
                name: "DP-1",
                id: 0,
                activeWorkspace: { id: 1, name: "1" },
                lastIpcObject: { activeWorkspace: { id: 1 }, specialWorkspace: { name: "special:notes" } }
            },
            {
                name: "DP-2",
                id: 1,
                activeWorkspace: { id: 11, name: "11" },
                lastIpcObject: { activeWorkspace: { id: 11 }, specialWorkspace: { name: "" } }
            }
        ];

        var activeWin = { monitor: { name: "DP-1" }, workspace: { id: 1, name: "1" }, lastIpcObject: {} };
        var offWin = { monitor: { name: "DP-1" }, workspace: { id: 2, name: "2" }, lastIpcObject: {} };
        var otherMonActive = { monitor: { name: "DP-2" }, workspace: { id: 11, name: "11" }, lastIpcObject: {} };
        var otherMonOff = { monitor: { name: "DP-2" }, workspace: { id: 12, name: "12" }, lastIpcObject: {} };
        var pinnedWin = { monitor: { name: "DP-1" }, workspace: { id: 2, name: "2" }, lastIpcObject: { pinned: true } };
        var minimizedWin = { monitor: { name: "DP-1" }, workspace: { id: -98, name: "special:minimized" }, lastIpcObject: {} };
        var shownSpecial = { monitor: { name: "DP-1" }, workspace: { id: -99, name: "special:notes" }, lastIpcObject: {} };
        var hiddenSpecial = { monitor: { name: "DP-1" }, workspace: { id: -97, name: "special:scratch" }, lastIpcObject: {} };

        verify(PreviewPacing.isVisibleOnMonitor(activeWin, monitors, {}));
        verify(!PreviewPacing.isVisibleOnMonitor(offWin, monitors, {}));
        verify(PreviewPacing.isVisibleOnMonitor(otherMonActive, monitors, {}));
        verify(!PreviewPacing.isVisibleOnMonitor(otherMonOff, monitors, {}));
        verify(PreviewPacing.isVisibleOnMonitor(pinnedWin, monitors, {}));
        verify(!PreviewPacing.isVisibleOnMonitor(minimizedWin, monitors, {}));
        verify(PreviewPacing.isVisibleOnMonitor(shownSpecial, monitors, {}));
        verify(!PreviewPacing.isVisibleOnMonitor(hiddenSpecial, monitors, {}));
        // Live shownSpecials map overrides stale lastIpcObject.
        verify(!PreviewPacing.isVisibleOnMonitor(shownSpecial, monitors, { "DP-1": "" }));
        verify(PreviewPacing.isVisibleOnMonitor(hiddenSpecial, monitors, { "DP-1": "special:scratch" }));
        // Matches monitor by ipc id when monitor object is absent.
        var ipcOnly = { lastIpcObject: { monitor: 1, workspace: { id: 11, name: "11" } } };
        verify(PreviewPacing.isVisibleOnMonitor(ipcOnly, monitors, {}));

        // Active named workspaces have negative IDs in Hyprland (e.g. -1337).
        var namedMonitors = [
            {
                name: "DP-1",
                id: 0,
                activeWorkspace: { id: -1337, name: "work" },
                lastIpcObject: { activeWorkspace: { id: -1337, name: "work" }, specialWorkspace: { name: "" } }
            }
        ];
        var namedActive = { monitor: { name: "DP-1" }, workspace: { id: -1337, name: "work" }, lastIpcObject: {} };
        var namedInactive = { monitor: { name: "DP-1" }, workspace: { id: -1338, name: "other" }, lastIpcObject: {} };
        verify(PreviewPacing.isVisibleOnMonitor(namedActive, namedMonitors, {}));
        verify(!PreviewPacing.isVisibleOnMonitor(namedInactive, namedMonitors, {}));
    }

    function test_idleLifecycleDropsFromLiveToSilentArmed() {
        var state = PreviewPacing.createState();

        // Opening animation keeps captures live.
        var a = PreviewPacing.syncActive(state, true, false, 100);
        compare(state.phase, PreviewPacing.PHASE_SETTLING);
        verify(state.live);
        compare(a.liveCheckMs, 0);

        // Motion settles -> enters LIVE and schedules quick initial check.
        a = PreviewPacing.syncActive(state, true, true, 500);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        compare(a.liveCheckMs, PreviewPacing.LIVE_INITIAL_CHECK_MS);

        // Initial check takes two identical snapshots -> drops to COOLING while
        // keeping the baseline for any future off-workspace polls.
        a = PreviewPacing.onLiveCheckTimer(state, true);
        compare(a.grabKind, "live-s1");
        a = PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "imgA" }, 700);
        compare(a.liveGapMs, PreviewPacing.LIVE_SAMPLE_GAP_MS);
        a = PreviewPacing.onLiveGapTimer(state, true);
        compare(a.grabKind, "live-s2");
        PreviewPacing.onFrameSwapped(state, 945);
        a = PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "imgA" }, 950);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        verify(!state.live);
        verify(a.settle);
        verify(PreviewPacing.hasKeys(state.offBaseline, ["c1"]));

        // Cooling swaps (e.g. grabToImage's own swap or UI hover) restart
        // settle without throwing away off-workspace capture baselines.
        a = PreviewPacing.onFrameSwapped(state, 955);
        verify(a.settle);
        verify(PreviewPacing.hasKeys(state.offBaseline, ["c1"]));

        // Settle finishes within 450 ms of last copy -> ARMED with m_isFirst=false
        // expected, arms visible captures, and skips off-poll when none exist.
        a = PreviewPacing.onSettleElapsed(state, 1012, true, []);
        compare(state.phase, PreviewPacing.PHASE_ARMED);
        verify(!state.live);
        verify(!state.armMayForceFrame);
        verify(a.armVisible);
        compare(a.offPollMs, 0);
    }

    function test_continuousVisibleMotionPromotesToLiveAndStaysLiveWhileMoving() {
        var state = PreviewPacing.createState();
        PreviewPacing.syncActive(state, true, true, 0);
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "still" }, 200);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onFrameSwapped(state, 445);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "still" }, 450);
        PreviewPacing.onSettleElapsed(state, 510, true, []);
        compare(state.phase, PreviewPacing.PHASE_ARMED);

        // Slow 1 Hz tick (e.g. bar clock) does not build fastHits or grab.
        var a = PreviewPacing.onFrameSwapped(state, 1510);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        compare(state.fastHits, 0);
        compare(a.grabKind, "");
        PreviewPacing.onSettleElapsed(state, 1570, true, []);

        // Hit 1 takes probe-base without turning live=true.
        a = PreviewPacing.onFrameSwapped(state, 1600);
        compare(state.phase, PreviewPacing.PHASE_VERIFY);
        verify(!state.live);
        compare(a.grabKind, "probe-base");
        a = PreviewPacing.onVerifyGrabResult(state, "probe-base", { c1: "frame1" }, 1605);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        compare(state.fastHits, 1);
        PreviewPacing.onSettleElapsed(state, 1660, true, []);

        // Hit 2 sees a pixel change -> promotes to LIVE with initial check so
        // continuous motion confirms to steady while a one-off tick settles quickly.
        a = PreviewPacing.onFrameSwapped(state, 1690);
        compare(state.phase, PreviewPacing.PHASE_VERIFY);
        compare(a.grabKind, "probe-check");
        a = PreviewPacing.onVerifyGrabResult(state, "probe-check", { c1: "frame2" }, 1695);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        compare(a.liveCheckMs, PreviewPacing.LIVE_INITIAL_CHECK_MS);

        // Initial live check sees continued motion -> switches to steady interval with zero drops.
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "frame3" }, 1900);
        PreviewPacing.onLiveGapTimer(state, true);
        a = PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "frame4" }, 2150);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        compare(a.liveCheckMs, PreviewPacing.LIVE_STEADY_CHECK_MS);
    }

    function test_guardsPreventFalsePromotionFromReprimePointerAndBarVisualizer() {
        var state = PreviewPacing.createState();
        PreviewPacing.syncActive(state, true, true, 0);
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "still" }, 200);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onFrameSwapped(state, 445);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "still" }, 450);

        // Long cooling (e.g. card drag > 500 ms) sets armMayForceFrame so the
        // single Hyprland m_isFirst damage frame does not count as motion.
        PreviewPacing.onSettleElapsed(state, 1100, true, []);
        verify(state.armMayForceFrame);
        PreviewPacing.onFrameSwapped(state, 1105);
        compare(state.fastHits, 0);

        // Next arm is within 450 ms, so armMayForceFrame clears.
        PreviewPacing.onSettleElapsed(state, 1165, true, []);
        verify(!state.armMayForceFrame);

        // Recent pointer move (software cursor) does not increment fastHits.
        PreviewPacing.onPointerMoved(state, 1180);
        PreviewPacing.onFrameSwapped(state, 1190);
        compare(state.fastHits, 0);

        // Animated bar widget (e.g. blinking eyes or visualizer) causes 3 rapid
        // output commits with identical window pixels -> NEVER flips live=true
        // and enters promote cooldown.
        for (var hit = 0; hit < 3; hit++) {
            var base = 1500 + hit * 100;
            PreviewPacing.onSettleElapsed(state, base, true, []);
            var va = PreviewPacing.onFrameSwapped(state, base + 20);
            compare(state.phase, PreviewPacing.PHASE_VERIFY);
            verify(!state.live);
            PreviewPacing.onVerifyGrabResult(state, va.grabKind, { c1: "still" }, base + 25);
            verify(!state.live);
            compare(state.phase, PreviewPacing.PHASE_COOLING);
        }
        verify(state.promoteCooldownUntil > 1725);

        // Further rapid hits during cooldown skip even verification grabs.
        PreviewPacing.onSettleElapsed(state, 1850, true, []);
        var coolA = PreviewPacing.onFrameSwapped(state, 1870);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        compare(coolA.grabKind, "");
        verify(!state.live);
    }

    function test_offWorkspacePollDetectsChangeReusesBaselineAndHandlesTopologyAbort() {
        var state = PreviewPacing.createState();
        PreviewPacing.syncActive(state, true, true, 0);
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "vis1", c2: "off1" }, 200);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onFrameSwapped(state, 445);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "vis1", c2: "off1" }, 450);

        // Enter ARMED with off-workspace capture c2: schedule remaining interval
        // since the LIVE check that captured the baseline at t=450.
        var a = PreviewPacing.onSettleElapsed(state, 510, true, ["c2"]);
        compare(a.offPollMs, PreviewPacing.OFF_POLL_INTERVAL_MS - 60);

        // Continuous 17 ms rapid unchanged replies (e.g. 60 Hz bar visualizer)
        // must NOT starve off-workspace polling: once the deadline arrives,
        // onSettleElapsed enters PHASE_OFF_POLL directly instead of rearming.
        var t = 510;
        var polled = false;
        for (var cycle = 0; cycle < 30; cycle++) {
            var reply = PreviewPacing.onFrameSwapped(state, t + 17);
            if (reply && reply.grabKind)
                PreviewPacing.onVerifyGrabResult(state, reply.grabKind, { c1: "vis1" }, t + 20);
            t += 65;
            a = PreviewPacing.onSettleElapsed(state, t, true, ["c2"]);
            if (state.phase === PreviewPacing.PHASE_OFF_POLL) {
                polled = true;
                break;
            }
        }
        verify(polled);
        verify(a.captureOff);
        compare(a.grabKind, "");
        compare(a.offTimeoutMs, PreviewPacing.OFF_POLL_TIMEOUT_MS);

        // Capture frame swaps -> short settle -> grab off-after.
        a = PreviewPacing.onFrameSwapped(state, t + 20);
        compare(a.offSettleMs, PreviewPacing.OFF_POLL_CAPTURE_SETTLE_MS);
        a = PreviewPacing.onOffSettleTimer(state);
        compare(a.grabKind, "off-after");

        // Unchanged off-workspace snapshot -> back to COOLING keeping baseline.
        var pollDone = t + 60;
        a = PreviewPacing.onOffGrabResult(state, "off-after", { c2: "off1" }, pollDone);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        verify(PreviewPacing.hasKeys(state.offBaseline, ["c2"]));

        // Active-workspace slow tick does NOT invalidate off-workspace baseline.
        PreviewPacing.onSettleElapsed(state, pollDone + 60, true, ["c2"]);
        PreviewPacing.onFrameSwapped(state, pollDone + 500);
        verify(PreviewPacing.hasKeys(state.offBaseline, ["c2"]));

        // Topology change invalidates baseline -> next poll takes off-before first.
        PreviewPacing.onSettleElapsed(state, pollDone + 560, true, ["c2"]);
        PreviewPacing.onTopologyChanged(state);
        compare(state.offBaseline, null);

        a = PreviewPacing.onOffPollTimer(state, ["c2"]);
        compare(a.grabKind, "off-before");
        verify(!a.captureOff);

        // Topology change mid-poll aborts cleanly to COOLING without promoting.
        a = PreviewPacing.onTopologyChanged(state);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        verify(!state.live);

        // Next poll sees a changed off-workspace frame -> promotes to LIVE!
        PreviewPacing.onSettleElapsed(state, pollDone + 800, false, ["c2"]);
        a = PreviewPacing.onOffPollTimer(state, ["c2"]);
        compare(a.grabKind, "off-before");
        a = PreviewPacing.onOffGrabResult(state, "off-before", { c2: "old" }, pollDone + 810);
        verify(a.captureOff);
        PreviewPacing.onFrameSwapped(state, pollDone + 830);
        PreviewPacing.onOffSettleTimer(state);
        a = PreviewPacing.onOffGrabResult(state, "off-after", { c2: "new" }, pollDone + 870);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        compare(a.liveCheckMs, PreviewPacing.LIVE_INITIAL_CHECK_MS);
    }

    function test_offPollTimeoutAndDeactivateResetCleanly() {
        var state = PreviewPacing.createState();
        PreviewPacing.syncActive(state, true, true, 0);
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "v1", c2: "o1" }, 200);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onFrameSwapped(state, 445);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "v1", c2: "o1" }, 450);

        // Overdue off-poll starts directly from COOLING (skipping visible arming).
        // If it times out, recovery must still arm visible captures and reschedule.
        var a = PreviewPacing.onSettleElapsed(state, 1700, true, ["c2"]);
        compare(state.phase, PreviewPacing.PHASE_OFF_POLL);
        verify(!a.armVisible);
        verify(a.captureOff);

        a = PreviewPacing.onOffPollTimeout(state, 2100, true, true);
        compare(state.phase, PreviewPacing.PHASE_ARMED);
        verify(a.armVisible);
        compare(a.offPollMs, PreviewPacing.OFF_POLL_INTERVAL_MS);

        // A failed off-workspace snapshot advances lastOffPollMs so the next
        // settle arms visible captures and waits the full poll interval instead
        // of retrying off-poll at settle cadence.
        a = PreviewPacing.onOffPollTimer(state, ["c2"]);
        compare(state.phase, PreviewPacing.PHASE_OFF_POLL);
        PreviewPacing.onFrameSwapped(state, 3320);
        PreviewPacing.onOffSettleTimer(state);
        a = PreviewPacing.onOffGrabResult(state, "off-after", null, 3360);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        verify(a.settle);

        a = PreviewPacing.onSettleElapsed(state, 3420, true, ["c2"]);
        compare(state.phase, PreviewPacing.PHASE_ARMED);
        verify(a.armVisible);
        compare(a.offPollMs, PreviewPacing.OFF_POLL_INTERVAL_MS - 60);

        // Deactivating clears everything and stops all timers.
        a = PreviewPacing.syncActive(state, false, true, 3500);
        compare(state.phase, PreviewPacing.PHASE_INACTIVE);
        verify(!state.live);
        compare(state.offBaseline, null);
        compare(state.liveSample1, null);
        verify(a.stopAll);
    }

    function test_contentRefreshWakesCoolingImmediatelyAndIgnoresInactiveOrSettling() {
        var state = PreviewPacing.createState();

        // Inactive ignores content refresh completely.
        compare(PreviewPacing.onContentRefresh(state, 100), null);
        compare(state.phase, PreviewPacing.PHASE_INACTIVE);
        verify(!state.live);

        // Settling stays in PHASE_SETTLING (live already true, timers stopped).
        PreviewPacing.syncActive(state, true, false, 200);
        compare(PreviewPacing.onContentRefresh(state, 250), null);
        compare(state.phase, PreviewPacing.PHASE_SETTLING);
        verify(state.live);

        // Settle into ARMED, then enter COOLING (e.g. during a card drag).
        PreviewPacing.syncActive(state, true, true, 300);
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "narrow" }, 500);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onFrameSwapped(state, 745);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "narrow" }, 750);
        PreviewPacing.onSettleElapsed(state, 810, true, []);
        PreviewPacing.onPointerMoved(state, 900);
        PreviewPacing.onFrameSwapped(state, 910);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        verify(!state.live);

        // Dropping a card onto another workspace triggers content refresh right
        // away during COOLING, entering PHASE_LIVE immediately instead of
        // waiting out drag and card-resize cooling swaps.
        var a = PreviewPacing.onContentRefresh(state, 1000);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        compare(a.liveCheckMs, PreviewPacing.LIVE_INITIAL_CHECK_MS);
        verify(!a.settle);

        // Subsequent metadata refresh (e.g. movedWindowRefresh at +100 ms)
        // resets the initial live check cleanly and invalidates in-flight grabs.
        var genBefore = state.generation;
        a = PreviewPacing.onContentRefresh(state, 1100);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        verify(state.generation > genBefore);
        compare(a.liveCheckMs, PreviewPacing.LIVE_INITIAL_CHECK_MS);

        // Once the resized window finishes painting, identical snapshots return
        // to passive ARMED.
        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "wide" }, 1300);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onFrameSwapped(state, 1545);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "wide" }, 1550);
        compare(state.phase, PreviewPacing.PHASE_COOLING);
        verify(!state.live);
        a = PreviewPacing.onSettleElapsed(state, 1610, true, []);
        compare(state.phase, PreviewPacing.PHASE_ARMED);
        verify(a.armVisible);

        // Also wakes cleanly from ARMED and OFF_POLL.
        a = PreviewPacing.onContentRefresh(state, 1700);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);

        PreviewPacing.onLiveCheckTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s1", { c1: "wide", c2: "off" }, 1900);
        PreviewPacing.onLiveGapTimer(state, true);
        PreviewPacing.onLiveGrabResult(state, "live-s2", { c1: "wide", c2: "off" }, 2150);
        PreviewPacing.onSettleElapsed(state, 2210, true, ["c2"]);
        PreviewPacing.onOffPollTimer(state, ["c2"]);
        compare(state.phase, PreviewPacing.PHASE_OFF_POLL);
        a = PreviewPacing.onContentRefresh(state, 3450);
        compare(state.phase, PreviewPacing.PHASE_LIVE);
        verify(state.live);
        compare(a.liveCheckMs, PreviewPacing.LIVE_INITIAL_CHECK_MS);
    }

    function test_ipcLayoutChangedIgnoresTitleOnlyRefreshesAndDetectsGeometryChanges() {
        var base = {
            a: { size: [749, 814], at: [10, 38], workspace: { id: 1, name: "1" }, monitor: 0, floating: false, pinned: false, fullscreen: 0, title: "Old title", focusHistoryID: 1 },
            b: { size: [749, 814], at: [770, 38], workspace: { id: 1, name: "1" }, monitor: 0, floating: false, pinned: false, fullscreen: 0, title: "Still" }
        };
        var titleOnly = {
            a: { size: [749, 814], at: [10, 38], workspace: { id: 1, name: "1" }, monitor: 0, floating: false, pinned: false, fullscreen: 0, title: "New title 12:01", focusHistoryID: 0 },
            b: { size: [749, 814], at: [770, 38], workspace: { id: 1, name: "1" }, monitor: 0, floating: false, pinned: false, fullscreen: 0, title: "Still" }
        };
        verify(!PreviewPacing.ipcLayoutChanged(base, titleOnly));

        // Missing numeric fields in both snapshots do not trigger NaN !== NaN false positives.
        verify(!PreviewPacing.ipcLayoutChanged({ a: {} }, { a: { title: "Updated" } }));

        // Resized tiled window (e.g. surviving neighbour after drag/close).
        var resized = {
            a: titleOnly.a,
            b: { size: [1512, 814], at: [10, 38], workspace: { id: 1, name: "1" }, monitor: 0, floating: false, pinned: false, fullscreen: 0 }
        };
        verify(PreviewPacing.ipcLayoutChanged(base, resized));

        // Moved to another workspace with identical size.
        var movedWs = {
            a: { size: [749, 814], at: [10, 38], workspace: { id: 2, name: "2" }, monitor: 0, floating: false, pinned: false, fullscreen: 0 },
            b: base.b
        };
        verify(PreviewPacing.ipcLayoutChanged(base, movedWs));

        // Floating/fullscreen change or window count change.
        var floated = {
            a: { size: [749, 814], at: [10, 38], workspace: { id: 1, name: "1" }, monitor: 0, floating: true, pinned: false, fullscreen: 0 },
            b: base.b
        };
        verify(PreviewPacing.ipcLayoutChanged(base, floated));
        verify(PreviewPacing.ipcLayoutChanged(base, { b: base.b }));
    }
}
