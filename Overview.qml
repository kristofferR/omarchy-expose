import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "DisplayModel.js" as DisplayModel
import "GridLayout.js" as GridLayout
import "IconResolver.js" as IconResolver
import "WindowModel.js" as WindowModel
import "WindowOrder.js" as WindowOrder
import "GlideMotion.js" as GlideMotion
import "WorkspaceModel.js" as WorkspaceModel
import "ScreenLayout.js" as ScreenLayout
import "SettingsSchema.js" as SettingsSchema
import "HotCorners.js" as HotCorners
import "Gestures.js" as Gestures

Item {
    id: root

    property var shell: null
    property var manifest: null
    readonly property alias windowBorders: compositorBorders
    WindowBorders { id: compositorBorders }
    // The plugin's text in the language picked in Omarchy, from i18n/.
    Commons.Translations {
        id: translations
        directory: Qt.resolvedUrl("i18n")
    }
    readonly property var strings: translations

    ShowDesktop {
        id: showDesktop
        strings: root.strings
    }
    readonly property string pluginId: String((root.manifest && root.manifest.id) || "expose.window-overview")
    readonly property string pluginDir: String((root.manifest && root.manifest.__sourceDir)
        || (Quickshell.env("HOME") + "/.config/omarchy/plugins/" + root.pluginId))
    readonly property var pluginEntry: pluginSettings.entry

    PluginSettings {
        id: pluginSettings
        pluginId: root.pluginId
        shell: root.shell
        onReloadRequested: Qt.callLater(pluginSettingsFile.reload)
    }

    UpdateNotice {
        strings: root.strings
        pluginDir: root.pluginDir
        entry: pluginSettings.diskEntry
        settingsReady: pluginSettings.ready
    }

    FileView {
        id: pluginSettingsFile
        // Match the host's userConfigPath, which does not use XDG_CONFIG_HOME.
        path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
        watchChanges: true
        printErrors: false
        onLoaded: pluginSettings.load(text())
        onLoadFailed: function(error) {
            pluginSettings.loadFailed();
            console.warn(root.pluginId + ": could not load shell.json: " + error);
        }
        onFileChanged: Qt.callLater(pluginSettingsFile.reload)
    }
    readonly property string previewPlacement: SettingsSchema.read(root.pluginEntry, "previewPlacement")
    readonly property string windowFooterStyle: SettingsSchema.read(root.pluginEntry, "windowFooterStyle")
    readonly property string selectionStyle: SettingsSchema.read(root.pluginEntry, "selectionStyle")
    // Off shows each window as the single frame its capture starts with.
    readonly property bool livePreviews: SettingsSchema.read(root.pluginEntry, "livePreviews")
    readonly property var animationStyles: SettingsSchema.values("animationStyle")
    readonly property string animationStyle: SettingsSchema.read(root.pluginEntry, "animationStyle")
    readonly property var defaultAnimationDurations: ({ original: 190, glide: 420, fade: 400, zoom: 320, slide: 320 })
    readonly property var animationTimings: {
        var configuredTimings = root.pluginEntry && root.pluginEntry.animationTimings
            && typeof root.pluginEntry.animationTimings === "object"
            ? root.pluginEntry.animationTimings
            : null;
        var configuredDurations = root.pluginEntry && root.pluginEntry.animationDurations
            && typeof root.pluginEntry.animationDurations === "object"
            ? root.pluginEntry.animationDurations
            : null;
        var configured = configuredTimings || configuredDurations || {};
        var legacyRaw = root.pluginEntry ? root.pluginEntry.animationDuration : undefined;
        var legacy = legacyRaw === null || legacyRaw === undefined ? NaN : Number(legacyRaw);
        function timingFor(style) {
            var raw = configured[style];
            var isObject = raw !== null && raw !== undefined && typeof raw === "object";
            var scalar = raw === null || raw === undefined ? NaN : Number(raw);
            var separate = isObject && raw.separate === true;
            var inValue = isObject ? Number(raw["in"]) : scalar;
            var outValue = isObject ? Number(raw["out"]) : scalar;
            if (!isFinite(inValue) && isFinite(legacy))
                inValue = legacy;
            if (!isFinite(outValue) && isFinite(legacy))
                outValue = legacy;
            if (!isFinite(inValue))
                inValue = root.defaultAnimationDurations[style];
            if (!isFinite(outValue))
                outValue = inValue;
            return {
                "in": root.clampAnimationDuration(inValue),
                "out": root.clampAnimationDuration(outValue),
                separate: separate
            };
        }
        return {
            original: timingFor("original"),
            glide: timingFor("glide"),
            fade: timingFor("fade"),
            zoom: timingFor("zoom"),
            slide: timingFor("slide")
        };
    }
    readonly property var slideVectors: ({
        left: {x: -1, y: 0},
        right: {x: 1, y: 0},
        up: {x: 0, y: -1},
        down: {x: 0, y: 1}
    })
    readonly property var slideDirections: Object.keys(root.slideVectors)
    // {"in", "out"}. A bare string in config is shorthand for both. The slide
    // timing's `separate` flag decides whether "out" is honored or mirrors "in".
    readonly property var slideDirection: {
        var raw = root.pluginEntry ? root.pluginEntry.slideDirection : undefined;
        var isObject = raw !== null && raw !== undefined && typeof raw === "object";
        var inValue = root.normalizeSlideDirection(isObject ? raw["in"] : raw);
        var outValue = root.animationTimingFor("slide").separate
            ? root.normalizeSlideDirection(isObject ? raw["out"] : raw)
            : inValue;
        return {"in": inValue, "out": outValue};
    }
    // Latched by animateMotionTo when a transition starts from rest, so reversing
    // mid-flight slides back out the side it came from instead of popping across.
    property string slideMotionDirection: ""
    readonly property var slideVector: root.slideVectors[root.slideMotionDirection] || root.slideVectors[root.slideDirection["in"]]
    readonly property real slideOffsetFraction: root.animationStyle === "slide"
        ? 0.11 * (1 - root.motionProgress)
        : 0
    readonly property real windowFooterHeight: root.windowFooterStyle === "overlay" ? 0 : Style.space(40)
    readonly property string backgroundMode: SettingsSchema.read(root.pluginEntry, "backgroundMode")
    readonly property int backgroundBlur: SettingsSchema.read(root.pluginEntry, "backgroundBlur")
    readonly property int backgroundDim: SettingsSchema.read(root.pluginEntry, "backgroundDim")
    // Off until settings load, so a saved "off" never flashes the corner on.
    readonly property bool hotCornerEnabled: pluginSettings.ready && SettingsSchema.read(root.pluginEntry, "hotCornerEnabled")
    // What each corner does: { "top-left": "all-windows", ... }. See HotCorners.js.
    readonly property var hotCornerActions: HotCorners.read(root.pluginEntry)
    readonly property var hotCornerCommands: {
        var commands = {};
        HotCorners.positions.forEach(function (position) {
            commands[position] = HotCorners.commandFor(root.pluginEntry, position);
        });
        return commands;
    }
    readonly property bool hotCornerAllDisplays: SettingsSchema.read(root.pluginEntry, "hotCornerAllDisplays")
    readonly property bool hotCornerIgnoreFullscreen: SettingsSchema.read(root.pluginEntry, "hotCornerIgnoreFullscreen")
    // Fullscreen events are only tracked while the setting is on.
    onHotCornerIgnoreFullscreenChanged: {
        if (root.hotCornerIgnoreFullscreen)
            Hyprland.refreshToplevels();
    }
    // One { position, action, screen } per corner that does something, on each
    // display that answers it: the outermost one on that side, or every display.
    readonly property var hotCornerSurfaces: {
        if (!root.hotCornerEnabled)
            return [];
        var screens = Quickshell.screens;
        var monitors = Hyprland.monitors ? Hyprland.monitors.values : [];
        var result = [];
        HotCorners.active(root.hotCornerActions).forEach(function (corner) {
            ScreenLayout.hotCornerScreens(screens, monitors, corner.position, root.hotCornerAllDisplays)
                .forEach(function (screen) {
                    // No action here: changing what a corner does keeps its
                    // surface, and the action is read when the corner fires.
                    result.push({ position: corner.position, screen: screen });
                });
        });
        return result;
    }
    onHotCornerSurfacesChanged: root.scheduleHotCornerRearm()
    // Trackpad gestures: what each slot does and its command (see Gestures.js),
    // and whether Hyprland let Exposé have it: "on", "free", "taken", or
    // "failed" when the helper could not tell.
    // What a slot has stored, or Omarchy's gesture where Omarchy defines one,
    // and Exposé's own default elsewhere; see Gestures.actionFor.
    readonly property var gestureActions: {
        var actions = {};
        Gestures.slots.forEach(function (slot) {
            var key = Gestures.keyFor(slot);
            var stored = root.pluginEntry && root.pluginEntry[key] !== undefined ? SettingsSchema.read(root.pluginEntry, key) : undefined;
            actions[slot] = Gestures.actionFor(slot, stored, SettingsSchema.spec(key).fallback, root.omarchyGestures);
        });
        return actions;
    }
    readonly property var gestureCommands: {
        var commands = {};
        Gestures.slots.forEach(function (slot) {
            commands[slot] = Gestures.commandFor(root.pluginEntry, slot);
        });
        return commands;
    }
    property var gestureStates: ({})
    // The gestures Omarchy defines, as omarchy-gestures.lua names them.
    property var omarchyGestures: []
    // What the settings grid shows for a slot; see Gestures.cell.
    function gestureCell(slot) {
        return Gestures.cell(slot, root.gestureActions[slot] || "off", root.gestureStates[slot] || "");
    }
    // The swipe between workspaces that a swipe left and right sets up, at a
    // percentage of Hyprland's speed, whether Omarchy's own three-finger swipe
    // rests while Exposé is open, and whether horizontal swipes page workspaces
    // inside the overview while showing the current workspace.
    readonly property int workspaceSwipeSpeed: SettingsSchema.read(root.pluginEntry, "workspaceSwipeSpeed")
    readonly property bool pauseWorkspaceSwipes: SettingsSchema.read(root.pluginEntry, "pauseWorkspaceSwipes")
    readonly property var storedSwipeInOverview: root.pluginEntry ? root.pluginEntry.swipeWorkspacesInOverview : undefined
    readonly property bool swipeWorkspacesInOverview: Gestures.swipesInOverview(
        root.storedSwipeInOverview, root.pauseWorkspaceSwipes, root.gestureActions)
    onSwipeWorkspacesInOverviewChanged: {
        if (!root.swipeWorkspacesInOverview)
            root.cancelWorkspaceSwipe();
    }
    readonly property bool workspaceSwipeChosen: root.gestureActions["3-side"] === "workspaces" || root.gestureActions["4-side"] === "workspaces"
    // The helper's arguments, as text so that only a change to what it sets
    // up runs it again; an action itself is read when its gesture fires.
    // Nothing is registered while the settings are unreadable.
    readonly property var gestureHelperArguments: [
        "speed:" + root.workspaceSwipeSpeed,
        "pause:" + (pluginSettings.ready && root.pauseWorkspaceSwipes ? 1 : 0),
        "paging:" + (pluginSettings.ready && root.swipeWorkspacesInOverview ? 1 : 0)
    ].concat(Gestures.slots.map(function (slot) {
            var action = pluginSettings.ready ? root.gestureActions[slot] : "off";
            return Gestures.helperArgumentFor(slot, action, root.gestureHelperMode(slot), root.omarchyGestures,
                pluginSettings.ready && root.pauseWorkspaceSwipes,
                pluginSettings.ready && root.storedSwipeInOverview === true);
        }))
    readonly property string gestureRegistration: pluginSettings.ready ? "ready:" + root.gestureHelperArguments.join(",") : ""

    // "follow" for a slot whose fingers the overview follows, which then
    // reports every movement; "on" for one that only says it was recognized,
    // and for the swipe between workspaces.
    function gestureHelperMode(slot) {
        return root.gestureFollowsFingers && Gestures.followsFingers(root.gestureActions[slot]) ? "follow" : "on";
    }
    onGestureRegistrationChanged: root.syncGestures()

    // One run at a time, each with the latest settings, so quick changes land
    // in order. The command is built here rather than bound: a binding would
    // still hold the previous settings when the change handler starts it.
    function syncGestures() {
        if (gestureSync.running) {
            gestureSync.queued = true;
            return;
        }
        gestureSync.command = [root.pluginDir + "/trackpad-gestures"].concat(root.gestureHelperArguments);
        gestureSync.running = true;
    }

    Process {
        id: gestureSync
        property bool queued: false
        stdout: SplitParser {
            onRead: function (line) {
                var fields = String(line).split(" ");
                if (!Gestures.isSlot(fields[0]))
                    return;
                var next = Object.assign({}, root.gestureStates);
                next[fields[0]] = fields[1];
                root.gestureStates = next;
            }
        }
        onExited: {
            // A run can define the open hook in Hyprland's Lua for the first
            // time, as after a config reload, so sync state and re-probe.
            root.notifyWorkspaceGesture(root.surfaceMounted, root.canSwipeWorkspaces);
            root.probeWorkspaceGesture();
            if (!queued)
                return;
            queued = false;
            root.syncGestures();
        }
    }

    // An Exposé line in input.lua used to set the workspace swipe up; see
    // Gestures.legacyWorkspaceGesture.
    function adoptLegacyWorkspaceGesture(text) {
        var settings = pluginSettings.ready ? Gestures.legacyWorkspaceGesture(root.pluginEntry, text) : null;
        for (var name in settings || {})
            root.updatePluginSetting(name, settings[name]);
    }

    // Before Omarchy's gestures could be chosen, Off on a gesture of Omarchy's
    // meant Exposé leaving it alone. Now Off means off, so once, where Omarchy
    // defines the gesture, a stored Off becomes Omarchy's own.
    function migrateOmarchyGestureCells() {
        var entry = root.pluginEntry;
        if (!pluginSettings.ready || !entry || entry.gestureOmarchyCells !== undefined || root.omarchyGestures.length === 0)
            return;
        Gestures.slots.forEach(function (slot) {
            var key = Gestures.keyFor(slot), home = Gestures.omarchyActionAt(slot);
            if (home && entry[key] === "off" && Gestures.omarchyDefines(slot, root.omarchyGestures))
                root.updatePluginSetting(key, home);
        });
        root.updatePluginSetting("gestureOmarchyCells", true);
    }

    function runGesture(slot) {
        var action = root.gestureActions[slot];
        if (!Gestures.isSlot(slot) || action === "off")
            return;
        root.cancelWorkspaceSwipe();
        root.releaseGestureTrack();
        if (root.gestureFollowsFingers && Gestures.followsFingers(action) && !Style.reduceMotion) {
            // An overview still animating away reopens on its own curve.
            if (!root.opened && !root.openingPending && !root.surfaceMounted) {
                root.beginGestureTrack(slot, true);
            } else if (root.opened && root.motionSettled && !root.settingsOpen
                    && !overviewMotionAnimation.running && root.showsOverviewMode(action, "")) {
                // The gesture closes the overview: it follows the fingers
                // back toward the desktop and only dismisses once they lift.
                root.beginGestureTrack(slot, false);
                if (root.glideStyle && !root.glideAnythingLands())
                    root.glideFading = true;
                root.motionTarget = 0;
                root.slideMotionDirection = String(root.slideDirection["out"]);
                root.motionEpoch++;
                return;
            }
        }
        root.runCornerAction(action, "", root.gestureCommands[slot]);
    }

    // The gesture the overview follows while the fingers are down, as
    // { slot, opening, distance, reversingAt, progress, velocity, samples, time, timedProgress };
    // see Gestures.js. The time is Hyprland's, of the movement the speed was
    // last measured at, and timedProgress is where the fingers stood then.
    property var gestureTrack: null

    function beginGestureTrack(slot, opening) {
        root.animationReplay = null;
        var tracker = Gestures.newVelocityTracker(opening ? 0 : 1);
        root.gestureTrack = {
            slot: slot,
            opening: opening,
            distance: 0,
            reversingAt: -1,
            progress: tracker.progress,
            velocity: tracker.velocity,
            samples: tracker.samples,
            time: tracker.time,
            timedProgress: tracker.timedProgress
        };
        gestureTrackTimeout.restart();
    }

    function updateGestureTrack(slot, distance, time) {
        var track = root.gestureTrack;
        if (!track || track.slot !== slot)
            return;
        gestureTrackTimeout.restart();
        var rawDistance = Number(distance);
        var progress = Gestures.progressFor(rawDistance, track.opening);
        Gestures.recordVelocity(track, progress, time);
        var previousDistance = track.distance;
        if (isFinite(rawDistance)) {
            track.distance = rawDistance;
            if (rawDistance < previousDistance)
                track.reversingAt = Date.now();
            else if (rawDistance > previousDistance)
                track.reversingAt = -1;
        }
        if (gestureCatchUp.running && isFinite(rawDistance)) {
            if (rawDistance < previousDistance) {
                root.gestureLag = Math.min(root.gestureLag, progress);
                if (root.gestureLag <= 0.001) {
                    root.stopGestureCatchUp();
                } else {
                    gestureCatchUp.from = root.gestureLag;
                    gestureCatchUp.done = 0;
                    gestureCatchUp.pauseRemaining = Gestures.restTime / 1000;
                }
            } else if (rawDistance > previousDistance) {
                gestureCatchUp.pauseRemaining = 0;
            }
        }
        root.applyGestureTrack();
    }

    // Stands the overview where the fingers are, once it is on screen; an
    // opening still waiting for its surface catches up when it gets there.
    function applyGestureTrack() {
        var track = root.gestureTrack;
        if (!track || !root.opened || !root.surfaceMounted || root.glideGateActive)
            return;
        overviewMotionAnimation.stop();
        // Short of settled, so the cards keep their motion until the fingers lift.
        root.motionProgress = Math.max(0, Math.min(0.998, track.progress - root.gestureLag));
    }

    // How far the overview is behind the fingers. It can only start once
    // its surface is up and the windows are captured, and a quick swipe is
    // nearly over by then; standing at the fingers at once was a jump from
    // closed to open. It closes the distance softly instead.
    property real gestureLag: 0
    FrameAnimation {
        id: gestureCatchUp
        property real from: 0
        property real done: 0
        property real pauseRemaining: 0
        running: false
        onTriggered: {
            if (!root.gestureTrack) {
                root.stopGestureCatchUp();
                return;
            }
            // A slow frame must not swallow the movement it was meant to show.
            var dt = Math.min(gestureCatchUp.frameTime, 0.034);
            if (gestureCatchUp.pauseRemaining > 0) {
                gestureCatchUp.pauseRemaining = Math.max(0, gestureCatchUp.pauseRemaining - dt);
                return;
            }
            gestureCatchUp.done = Math.min(1, gestureCatchUp.done + dt / 0.26);
            var left = 1 - gestureCatchUp.done;
            root.gestureLag = gestureCatchUp.from * left * left * left;
            if (gestureCatchUp.done >= 1)
                root.stopGestureCatchUp();
            root.applyGestureTrack();
        }
    }
    function startGestureCatchUp() {
        var lag = Math.max(0, root.gestureTrack.progress - root.motionProgress);
        if (lag <= 0.001 || Style.reduceMotion) {
            root.stopGestureCatchUp();
            return;
        }
        gestureCatchUp.from = lag;
        gestureCatchUp.done = 0;
        var reverseElapsed = root.gestureTrack.reversingAt >= 0 ? Date.now() - root.gestureTrack.reversingAt : Gestures.restTime;
        gestureCatchUp.pauseRemaining = reverseElapsed >= 0 && reverseElapsed < Gestures.restTime
            ? (Gestures.restTime - reverseElapsed) / 1000 : 0;
        root.gestureLag = lag;
        gestureCatchUp.restart();
    }
    function stopGestureCatchUp() {
        gestureCatchUp.stop();
        gestureCatchUp.pauseRemaining = 0;
        root.gestureLag = 0;
    }

    // Without a time, when Hyprland never said the fingers lifted, they count
    // as resting.
    function endGestureTrack(slot, cancelled, time) {
        var track = root.gestureTrack;
        if (!track || track.slot !== slot)
            return;
        // Fingers that rested before lifting were not flicking.
        var velocity = Gestures.liftVelocity(track, time);
        // Dismissed with the track still set, so the exit knows the fingers
        // held the overview (see startDismiss).
        if (!Gestures.endsOpen(track.progress, velocity, track.opening, cancelled)) {
            root.dismiss();
            return;
        }
        root.releaseGestureTrack();
    }

    // Stops following a gesture and settles the overview back open from
    // wherever the fingers left it, both when the fingers lift to open and
    // when something else takes over. An opening still on its way to the
    // screen animates in by itself.
    function releaseGestureTrack() {
        if (!root.gestureTrack)
            return;
        root.gestureTrack = null;
        gestureTrackTimeout.stop();
        root.stopGestureCatchUp();
        if (root.opened && root.surfaceMounted && !root.glideGateActive)
            root.animateMotionTo(1);
    }

    // Interactive horizontal workspace paging inside the overview (Current scope
    // only). Kept independent of motionProgress and gestureTrack so opening/
    // closing transitions and workspace paging never share state.
    property var workspaceSwipe: null
    property real workspaceSwipeProgress: 0
    property int workspaceSwipeRevision: 0
    // Stays true through atomic handoff until the next event-loop turn so card
    // geometry Behaviors do not animate incoming or pinned cards into place.
    property bool workspaceSwipeGeometryLocked: false
    property string workspaceSwipeGridScreen: ""
    readonly property bool canSwipeWorkspaces: root.swipeWorkspacesInOverview && root.canSlideWorkspaces
    // Without the setting, which is about trackpad gestures: the wheel over the
    // workspace strip slides too.
    readonly property bool canSlideWorkspaces: root.opened && root.surfaceMounted && root.motionSettled
        && root.workspaceScope === "current"
        && !root.settingsOpen
        && !root.previewToplevel && !root.previewExitToplevel
        && !root.draggedToplevel
        && !root.gestureTrack
        && !overviewMotionAnimation.running
        && !root.glideGateActive
    // Wheel travel short of a notch, and notches still to slide; up is positive.
    property real workspaceWheelTravel: 0
    property int workspaceWheelSteps: 0
    // The display whose strip the wheel was turned over; both belong to it.
    property string workspaceWheelScreen: ""
    readonly property string workspaceGestureNotifyState: (root.surfaceMounted ? "1" : "0") + ":" + (root.canSwipeWorkspaces ? "1" : "0")
    onWorkspaceGestureNotifyStateChanged: root.notifyWorkspaceGesture(root.surfaceMounted, root.canSwipeWorkspaces)

    function workspaceSwipeTarget() {
        if (root.multiMonitorMode === "all-monitors") {
            var screen = "";
            if (root.pointerSurface && root.pointerSurface.hasGrid)
                screen = String(root.pointerSurface.screenName || "");
            if (!screen) {
                var surfaces = surfaceInstances.instances;
                for (var index = 0; index < surfaces.length; index++) {
                    if (surfaces[index] && surfaces[index].hasGrid && surfaces[index].pointerInside) {
                        screen = String(surfaces[index].screenName || "");
                        break;
                    }
                }
            }
            if (!screen)
                screen = root.effectiveOverviewScreenName || root.keyboardScreenName;
            return { gridScreen: screen, monitorScreen: screen };
        }
        var grid = root.effectiveOverviewScreenName || root.keyboardScreenName;
        if (root.multiMonitorMode === "per-monitor")
            return { gridScreen: grid, monitorScreen: grid };
        var focused = Hyprland.focusedWorkspace;
        var monitor = (focused && focused.monitor && focused.monitor.name)
            ? String(focused.monitor.name)
            : (root.focusedMonitorName || grid);
        return { gridScreen: grid, monitorScreen: monitor };
    }

    // The wheel turns the workspaces of the display it is over, focused or not.
    function activeWorkspaceForSwipe(monitorScreen, slot) {
        if (slot === "wheel") {
            var monitor = root.monitorForScreen(monitorScreen);
            return monitor && monitor.activeWorkspace || null;
        }
        if (root.multiMonitorMode === "mirrored")
            return Hyprland.focusedWorkspace || null;
        return root.workspaceForScreen(monitorScreen);
    }

    function beginWorkspaceSwipe(slot, invert) {
        if (slot === "wheel" ? !root.canSlideWorkspaces : !root.canSwipeWorkspaces || !Gestures.isSideSlot(slot))
            return;
        if (root.workspaceSwipe) {
            var prior = root.workspaceSwipe;
            if (prior.phase !== "settling" || !prior.compositorDone)
                return;
            if (prior.targetWorkspace) {
                var live = root.activeWorkspaceForSwipe(prior.monitorScreen, prior.slot);
                if (!live || Number(live.id) !== Number(prior.targetWorkspace.id)) {
                    root.cancelWorkspaceSwipe();
                    return;
                }
            }
            root.completeWorkspaceSwipe();
        }
        var target = slot === "wheel"
            ? { gridScreen: root.workspaceWheelScreen, monitorScreen: root.workspaceWheelScreen }
            : root.workspaceSwipeTarget();
        if (!target.gridScreen || !target.monitorScreen)
            return;
        var current = root.activeWorkspaceForSwipe(target.monitorScreen, slot);
        var workspaces = root.stripWorkspacesForScreen(target.monitorScreen);
        if (!current || !workspaces.length)
            return;
        var originId = Number(current.id);
        var found = workspaces.some(function (workspace) { return workspace && Number(workspace.id) === originId; });
        if (!found)
            return;
        workspaceSwipeAnimation.stop();
        workspaceSwipeConfirmTimeout.stop();
        root.animationReplay = null;
        root.restPointer();
        root.workspaceSwipeGridScreen = target.gridScreen;
        root.workspaceSwipeGeometryLocked = true;
        root.workspaceSwipeProgress = 0;
        root.workspaceSwipe = {
            slot: slot,
            invert: invert === true,
            interactive: root.gestureFollowsFingers && !Style.reduceMotion,
            gridScreen: target.gridScreen,
            monitorScreen: target.monitorScreen,
            // What the grid shows, which with all displays in one grid can be
            // the workspace of another display.
            originWorkspace: slot === "wheel" ? root.workspaceForScreen(target.gridScreen) : current,
            originWorkspaceId: originId,
            leftNeighbor: Gestures.workspaceSwipeNeighbor(workspaces, originId, -1, invert === true),
            rightNeighbor: Gestures.workspaceSwipeNeighbor(workspaces, originId, 1, invert === true),
            distance: 0,
            tracker: Gestures.newVelocityTracker(0),
            phase: "tracking",
            targetDir: 0,
            targetWorkspace: null,
            animationDone: false,
            compositorDone: false
        };
        root.workspaceSwipeRevision++;
        workspaceSwipeTimeout.restart();
    }

    function updateWorkspaceSwipe(slot, distance, time) {
        var swipe = root.workspaceSwipe;
        if (!swipe || swipe.phase !== "tracking" || swipe.slot !== slot)
            return;
        workspaceSwipeTimeout.restart();
        swipe.distance = Number(distance) || 0;
        var raw = Gestures.workspaceRawProgressFor(swipe.distance);
        Gestures.recordVelocity(swipe.tracker, raw, time);
        if (!swipe.interactive)
            return;
        root.workspaceSwipeProgress = Gestures.workspaceProgressFor(
            swipe.distance, Boolean(swipe.leftNeighbor), Boolean(swipe.rightNeighbor));
    }

    function endWorkspaceSwipe(slot, cancelled, time) {
        var swipe = root.workspaceSwipe;
        if (!swipe || swipe.phase !== "tracking" || swipe.slot !== slot)
            return;
        workspaceSwipeTimeout.stop();
        var canLeft = Boolean(swipe.leftNeighbor);
        var canRight = Boolean(swipe.rightNeighbor);
        var targetDir = swipe.interactive
            ? Gestures.workspaceSwipeCommit(root.workspaceSwipeProgress, Gestures.liftVelocity(swipe.tracker, time),
                cancelled === true, canLeft, canRight)
            : Gestures.workspaceSwipeNonInteractiveCommit(swipe.distance, cancelled === true, canLeft, canRight);
        root.settleWorkspaceSwipe(targetDir);
    }

    // Slides to the neighbor on one side, or back to where it began for 0.
    function settleWorkspaceSwipe(targetDir) {
        var swipe = root.workspaceSwipe;
        var targetWorkspace = targetDir < 0 ? swipe.leftNeighbor : (targetDir > 0 ? swipe.rightNeighbor : null);
        // Revalidate that the target still belongs to this monitor (including
        // placeholders) and has not been claimed by another monitor while
        // fingers were down.
        if (targetWorkspace) {
            var targetId = Number(targetWorkspace.id);
            var claimedElsewhere = root.allWorkspaces.some(function (workspace) {
                return workspace && Number(workspace.id) === targetId
                    && (!workspace.monitor || String(workspace.monitor.name || "") !== swipe.monitorScreen);
            });
            var available = claimedElsewhere ? [] : root.stripWorkspacesForScreen(swipe.monitorScreen);
            var stillPresent = available.some(function (workspace) {
                return workspace && Number(workspace.id) === targetId;
            });
            if (!stillPresent) {
                targetDir = 0;
                targetWorkspace = null;
            }
        }
        swipe.phase = "settling";
        swipe.targetDir = targetDir;
        swipe.targetWorkspace = targetWorkspace;
        swipe.animationDone = false;
        swipe.compositorDone = targetDir === 0;
        root.workspaceSwipeRevision++;

        if (swipe.targetWorkspace) {
            root.dispatchWorkspaceSwipeSwitch(Number(swipe.targetWorkspace.id), swipe.monitorScreen);
            workspaceSwipeConfirmTimeout.restart();
        }
        var destination = targetDir;
        var remaining = Math.abs(destination - root.workspaceSwipeProgress);
        if (remaining < 0.001 || Style.reduceMotion) {
            root.workspaceSwipeProgress = destination;
            root.onWorkspaceSwipeAnimationFinished();
            return;
        }
        workspaceSwipeAnimation.from = root.workspaceSwipeProgress;
        workspaceSwipeAnimation.to = destination;
        workspaceSwipeAnimation.duration = Math.max(1, Math.round(220 * Math.max(0.25, remaining)));
        workspaceSwipeAnimation.start();
    }

    // The wheel over the strip: one workspace for each notch, down to the next.
    // Notches turned during a slide follow it.
    function wheelWorkspaces(delta, screenName) {
        if (screenName !== root.workspaceWheelScreen) {
            root.workspaceWheelScreen = screenName;
            root.workspaceWheelTravel = 0;
            root.workspaceWheelSteps = 0;
        }
        if (delta * root.workspaceWheelTravel < 0)
            root.workspaceWheelTravel = 0;
        if (delta * root.workspaceWheelSteps < 0)
            root.workspaceWheelSteps = 0;
        root.workspaceWheelTravel += delta;
        var notches = Math.trunc(root.workspaceWheelTravel / 120);
        if (notches === 0)
            return;
        root.workspaceWheelTravel -= notches * 120;
        root.workspaceWheelSteps += notches;
        root.stepWorkspaceByWheel();
    }

    function stepWorkspaceByWheel() {
        if (root.workspaceWheelSteps === 0 || root.workspaceSwipe)
            return;
        var direction = root.workspaceWheelSteps > 0 ? 1 : -1;
        root.beginWorkspaceSwipe("wheel", true);
        var swipe = root.workspaceSwipe;
        if (!swipe || !(direction > 0 ? swipe.rightNeighbor : swipe.leftNeighbor)) {
            root.cancelWorkspaceSwipe();
            return;
        }
        root.workspaceWheelSteps -= direction;
        workspaceSwipeTimeout.stop();
        root.settleWorkspaceSwipe(direction);
    }

    function onWorkspaceSwipeAnimationFinished() {
        var swipe = root.workspaceSwipe;
        if (!swipe || swipe.phase !== "settling")
            return;
        swipe.animationDone = true;
        if (swipe.compositorDone) {
            if (swipe.targetWorkspace) {
                var live = root.activeWorkspaceForSwipe(swipe.monitorScreen, swipe.slot);
                if (!live || Number(live.id) !== Number(swipe.targetWorkspace.id)) {
                    root.cancelWorkspaceSwipe();
                    return;
                }
            }
            root.completeWorkspaceSwipe();
            return;
        }
        // Nudge Hyprland models in case a newly created placeholder workspace
        // has not synced yet; workspaceSwipeConfirmTimeout bounds the wait.
        Hyprland.refreshMonitors();
        Hyprland.refreshWorkspaces();
    }

    function reconcileWorkspaceSwipe() {
        var swipe = root.workspaceSwipe;
        if (!swipe)
            return;
        if (!root.monitorForScreen(swipe.monitorScreen)) {
            root.cancelWorkspaceSwipe();
            return;
        }
        var live = root.activeWorkspaceForSwipe(swipe.monitorScreen, swipe.slot);
        var liveId = live ? Number(live.id) : 0;
        if (swipe.phase === "tracking" || swipe.targetDir === 0) {
            if (liveId !== swipe.originWorkspaceId)
                root.cancelWorkspaceSwipe();
            return;
        }
        var targetId = swipe.targetWorkspace ? Number(swipe.targetWorkspace.id) : 0;
        if (liveId === targetId) {
            swipe.compositorDone = true;
            if (swipe.animationDone)
                root.completeWorkspaceSwipe();
            return;
        }
        if (swipe.compositorDone || liveId !== swipe.originWorkspaceId)
            root.cancelWorkspaceSwipe();
    }

    function completeWorkspaceSwipe() {
        var swipe = root.workspaceSwipe;
        if (!swipe)
            return;
        var committed = swipe.targetDir !== 0 && swipe.targetWorkspace !== null;
        var gridScreen = swipe.gridScreen;
        workspaceSwipeAnimation.stop();
        workspaceSwipeTimeout.stop();
        workspaceSwipeConfirmTimeout.stop();
        root.workspaceSwipe = null;
        root.workspaceSwipeProgress = 0;
        root.workspaceSwipeRevision++;
        root.restPointer();
        root.modelRevision++;
        if (committed) {
            var gridWindows = root.toplevelsForScreen(gridScreen);
            if (Hyprland.activeToplevel && gridWindows.indexOf(Hyprland.activeToplevel) !== -1)
                root.selectedToplevel = Hyprland.activeToplevel;
            else if (gridWindows.length > 0)
                root.selectedToplevel = gridWindows[0];
            else
                root.selectedToplevel = root.filteredToplevels[0] || null;
            Qt.callLater(root.focusKeyboardSurface);
        }
        root.unlockWorkspaceSwipeGeometry();
        if (root.workspaceWheelSteps !== 0)
            Qt.callLater(root.stepWorkspaceByWheel);
    }

    function cancelWorkspaceSwipe() {
        root.workspaceWheelTravel = 0;
        root.workspaceWheelSteps = 0;
        if (!root.workspaceSwipe && !workspaceSwipeAnimation.running && root.workspaceSwipeProgress === 0)
            return;
        workspaceSwipeAnimation.stop();
        workspaceSwipeTimeout.stop();
        workspaceSwipeConfirmTimeout.stop();
        root.workspaceSwipe = null;
        root.workspaceSwipeProgress = 0;
        root.workspaceSwipeRevision++;
        root.unlockWorkspaceSwipeGeometry();
    }

    function unlockWorkspaceSwipeGeometry() {
        Qt.callLater(function () {
            if (!root.workspaceSwipe) {
                root.workspaceSwipeGeometryLocked = false;
                root.workspaceSwipeGridScreen = "";
            }
        });
    }

    NumberAnimation {
        id: workspaceSwipeAnimation
        target: root
        property: "workspaceSwipeProgress"
        easing.type: Easing.OutCubic
        onFinished: root.onWorkspaceSwipeAnimationFinished()
    }

    Timer {
        id: workspaceSwipeTimeout
        interval: 30000
        onTriggered: {
            if (root.workspaceSwipe && root.workspaceSwipe.phase === "tracking")
                root.endWorkspaceSwipe(root.workspaceSwipe.slot, true);
        }
    }

    Timer {
        id: workspaceSwipeConfirmTimeout
        interval: 450
        onTriggered: {
            if (!root.workspaceSwipe)
                return;
            root.refreshHyprlandState();
            root.cancelWorkspaceSwipe();
        }
    }

    // Finishes a gesture whose end Hyprland never sent, so the overview is not
    // left halfway. Resting fingers send nothing, so this waits far longer
    // than anyone pauses mid-swipe; a config reload, which drops the end too,
    // finishes the gesture at once (see onRawEvent).
    Timer {
        id: gestureTrackTimeout
        interval: 30000
        onTriggered: {
            if (root.gestureTrack)
                root.endGestureTrack(root.gestureTrack.slot, false);
        }
    }

    // How long the pointer has to rest in the corner before it fires. Zero
    // keeps the original instant trip; longer dwells stop stray flings.
    readonly property int hotCornerDelay: SettingsSchema.read(root.pluginEntry, "hotCornerDelay")
    // Which windows the overview starts with. "all" keeps every workspace, as
    // before; "current" opens on the active workspace and leaves Tab to widen.
    readonly property string initialWorkspaceScope: SettingsSchema.read(root.pluginEntry, "initialWorkspaceScope")
    // How a workspace is named on the cards and in the scope indicator. Plugins
    // such as per-monitor-workspaces name a workspace "<monitor description>:<slot>",
    // which is far wider than a card footer; "slot" prints the trailing slot only.
    readonly property string workspaceLabelStyle: SettingsSchema.read(root.pluginEntry, "workspaceLabelStyle")
    // Reach farther along both screen edges than into the desktop. Fast flings
    // are easier to catch without stealing a large square from the bar below.
    readonly property int hotCornerReach: Style.space(48)
    readonly property int hotCornerDepth: Style.space(6)
    readonly property bool moveCursorToWindow: SettingsSchema.read(root.pluginEntry, "moveCursorToWindow")
    readonly property bool gestureFollowsFingers: SettingsSchema.read(root.pluginEntry, "gestureFollowsFingers")
    readonly property bool minimizeFloatingOnTiledActivation: SettingsSchema.read(root.pluginEntry, "minimizeFloatingOnTiledActivation")
    // Minimized windows come back only through the dock, so Omarchy does not
    // minimize while the dock is off, and neither does this setting.
    readonly property bool minimizeUnselectedFloats: root.minimizeFloatingOnTiledActivation
        && pluginSettings.dockVisibility !== "off"
    readonly property string multiMonitorMode: SettingsSchema.read(root.pluginEntry, "multiMonitorMode")
    readonly property bool showFooter: SettingsSchema.read(root.pluginEntry, "showFooter")
    readonly property bool closeButton: SettingsSchema.read(root.pluginEntry, "closeButton")
    readonly property string closeButtonSide: SettingsSchema.read(root.pluginEntry, "closeButtonSide")
    readonly property bool specialWorkspaces: SettingsSchema.read(root.pluginEntry, "specialWorkspaces")
    readonly property bool workspaceStrip: SettingsSchema.read(root.pluginEntry, "workspaceStrip")
    readonly property bool workspaceDrag: SettingsSchema.read(root.pluginEntry, "workspaceDrag")
    readonly property bool dragToWorkspaces: root.workspaceStrip && root.workspaceDrag
    readonly property bool workspaceStripIcons: SettingsSchema.read(root.pluginEntry, "workspaceStripIcons")
    readonly property int workspaceStripMinimum: SettingsSchema.read(root.pluginEntry, "workspaceStripMinimum")
    readonly property bool reorderWindows: SettingsSchema.read(root.pluginEntry, "reorderWindows")
    // Turning reordering off goes back to the desktop's order.
    onReorderWindowsChanged: {
        if (root.reorderWindows)
            return;
        root.customOrder = [];
        if (root.surfaceMounted || root.openingPending)
            root.setSessionOrder(WindowOrder.arrange(root.sessionToplevels, []));
    }
    property bool opened: false
    property bool surfaceMounted: false
    property bool hotCornerArmed: true
    property string filterText: ""
    // "all-windows", or "app-windows" for the windows of the apps named by
    // appKeys (their app ids in lower case), as macOS Application Windows
    // does. appKeys is set by every open() and by switchOverviewMode() only,
    // from appKeysFor(). Both keep their last values once closed and mean
    // nothing then; anything reporting them checks `opened` first.
    readonly property string overviewMode: root.appKeys.length ? "app-windows" : "all-windows"
    property var appKeys: []
    // What the search field calls the apps App windows shows.
    readonly property string appWindowsName: root.overviewMode === "app-windows" ? root.appNamesFor(root.appKeys) : ""
    // A deferred intent, set when Desktop fires with Exposé open: the desktop
    // is shown once the overview has gone, so the two never fight over focus.
    // Consumed by finishDismiss(); cleared by open(), so reopening before the
    // overview is gone cancels it and it can never fire on a later close.
    property bool desktopAfterDismiss: false
    property string workspaceScope: "all"
    // Selection state holds windows, not positions in filteredToplevels, so it
    // survives the list being rebuilt by filtering, scope, or windows closing.
    property var selectedToplevel: null
    property var hoveredToplevel: null
    // The window whose card is under the pointer, and the one whose card the
    // pointer last moved over. Only that one hovers, so a card that slides
    // under a still pointer does not take the selection.
    property var pointerToplevel: null
    property var pointedToplevel: null
    // The last pointer report this session, and the surface it came from.
    property var pointerSurface: null
    property point pointerPosition
    property var previewToplevel: null
    property var previewExitToplevel: null
    // The window the overview was opened from. Hyprland's active window stops
    // matching any card once the overlay holds keyboard focus.
    property var originToplevel: null
    // Window to focus, or workspace to show ({ id, screen }), once the overlay
    // releases the keyboard.
    property var pendingActivation: null
    property var pendingWorkspace: null
    // Each display's workspace, card membership, and visible grid order when a
    // close began. Keeping them frozen prevents mid-close workspace or monitor
    // moves from shifting slots or rebuilding surviving cards.
    property var closingWorkspaces: null
    property var closingCardToplevels: null
    property var closingScreenToplevels: null
    // The window whose card is being dragged, and the window whose place it
    // takes if dropped now (null over anything but another card).
    property var draggedToplevel: null
    property var reorderTarget: null
    // The order cards were dragged into, kept across openings until the shell
    // restarts; see WindowOrder.arrange.
    property var customOrder: []
    readonly property var allWorkspaces: Hyprland.workspaces ? Hyprland.workspaces.values : []
    // Workspaces added with + that have no window yet; see WorkspaceModel.placeholder.
    property var addedWorkspaces: []
    // The placeholders for always-shown slots; see WorkspaceModel.minimumPlaceholders.
    property var minimumWorkspaceCache: ({})
    // Omarchy's record of which block of ten workspace ids each monitor owns.
    property string workspaceBlocks: ""
    property bool previewSlowMotion: false
    property bool previewNavigationSlowMotion: false
    property bool openingPending: false
    property bool settingsOpen: false
    property int settingsCategoryIndex: 0
    property bool footerHideConfirmationOpen: false
    property bool footerHideAcknowledged: false
    property string animationDurationPreviewStyle: ""
    property real animationInDurationPreview: -1
    property real animationOutDurationPreview: -1
    property real backgroundBlurPreview: -1
    property real backgroundDimPreview: -1
    property real hotCornerDelayPreview: -1
    property real workspaceSwipeSpeedPreview: -1
    readonly property int effectiveWorkspaceSwipeSpeed: root.workspaceSwipeSpeedPreview >= 0 ? Math.round(root.workspaceSwipeSpeedPreview) : root.workspaceSwipeSpeed
    readonly property real effectiveBackgroundBlur: root.backgroundBlurPreview >= 0 ? root.backgroundBlurPreview : root.backgroundBlur
    // Glide always rests on the wallpaper: its previews are the windows, so the
    // windows themselves must not show behind the grid.
    readonly property bool wallpaperBackdrop: root.backgroundMode === "wallpaper" || root.glideStyle
    readonly property real desktopBackgroundBlur: root.wallpaperBackdrop ? 0 : root.effectiveBackgroundBlur
    readonly property real effectiveBackgroundDim: root.backgroundDimPreview >= 0 ? root.backgroundDimPreview : root.backgroundDim
    readonly property int effectiveHotCornerDelay: root.hotCornerDelayPreview >= 0 ? Math.round(root.hotCornerDelayPreview) : root.hotCornerDelay
    readonly property int previewAnimationDuration: Style.duration(root.previewSlowMotion || root.previewNavigationSlowMotion ? 4000 : 190)
    readonly property int previewFadeDuration: Style.duration(root.previewSlowMotion || root.previewNavigationSlowMotion ? 4000 : 130)
    readonly property int previewAnimationEasing: root.previewNavigationSlowMotion ? Easing.InOutCubic : Easing.OutQuart
    property bool backgroundBlurPrimed: false
    property bool backgroundBlurFailed: false
    property bool dismissNotifyShell: false
    // 0 idle, 1 restoring the desktop blur while the surface is transparent.
    property int backgroundBlurReleasePhase: 0
    property int backgroundBlurSeq: 0
    property bool backgroundBlurActive: false
    property bool backgroundBlurReady: false
    property bool backgroundBlurStopping: false
    property string backgroundBlurPendingCommand: ""
    readonly property bool backgroundBlurDesired: pluginSettings.ready && root.desktopBackgroundBlur > 0 && !root.backgroundBlurFailed
    onBackgroundBlurDesiredChanged: root.syncBackgroundBlurResident()
    property real motionProgress: 0
    readonly property bool glideStyle: root.animationStyle === "glide"
    // A closing with no window to fly home (an empty workspace, or one the
    // grid does not list) fades the overview out whole, as the other styles do.
    property bool glideFading: false
    readonly property bool glideMotion: root.glideStyle && !root.glideFading
    readonly property bool glideOpening: root.motionTarget > 0
    readonly property real glideCover: root.glideMotion ? GlideMotion.coverOpacity(root.motionProgress, root.glideOpening) : 1
    readonly property real glideBackdrop: root.glideMotion ? GlideMotion.backdropStrength(root.motionProgress) : 1
    readonly property real glideChrome: root.glideMotion && !root.motionSettled ? GlideMotion.chromeOpacity(root.motionProgress) : 1
    // Bumped whenever a transition starts, so Glide cards look up where their
    // windows are on screen afresh.
    property int motionEpoch: 0
    // Glide holds the opening until the overlay has drawn and the captures
    // show their windows; the first frames otherwise take long enough that
    // the animation would start halfway, over empty previews.
    property bool glideGateActive: false
    // The window chosen to close onto. It is focused as soon as the overview
    // lets go of the keyboard, so its preview lands on top of its own kind.
    property var glideLandingTop: null
    property int activationRestoreWorkspaceId: -1
    property bool awaitingFloatingActivation: false
    property int floatingActivationSequence: 0
    // The workspace each display is about to show, by display name, when the
    // overview closes onto another workspace: its GlideMotion.workspaceKey.
    // Previews then land on the windows that will be there, not on the ones
    // being left.
    property var glideLandingWorkspaces: ({})
    function setGlideLanding(workspaceKey, monitor) {
        var landing = {};
        if (monitor && workspaceKey)
            landing[monitor.name] = String(workspaceKey);
        root.glideLandingWorkspaces = landing;
    }
    // Whether Glide has a preview to fly home.
    function glideAnythingLands() {
        var surfaces = surfaceInstances.instances;
        for (var index = 0; index < surfaces.length; index++)
            if (surfaces[index] && surfaces[index].hasGrid && surfaces[index].anyCardLands())
                return true;
        return false;
    }
    property string workspaceGestureMode: "none"
    function notifyWorkspaceGesture(open, paging) {
        if (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
            Hyprland.dispatch("(function() if rawget(_G, '__omarchy_expose_set_open') then __omarchy_expose_set_open("
                + (open ? "true" : "false") + ", " + (paging ? "true" : "false") + ") end end)");
    }
    function probeWorkspaceGesture() {
        if (!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
            return;
        if (workspaceGestureProbe.running) {
            workspaceGestureProbe.queued = true;
            return;
        }
        workspaceGestureProbe.detected = "none";
        workspaceGestureProbe.running = true;
    }
    onSurfaceMountedChanged: {
        if (!root.surfaceMounted) {
            root.glideFading = false;
            root.clearStills();
        }
    }
    readonly property bool surfacesConfigured: {
        if (!root.surfaceMounted)
            return false;
        var surfaces = surfaceInstances.instances;
        for (var index = 0; index < surfaces.length; index++) {
            var surface = surfaces[index];
            if (surface && surface.surfaceActive && !surface.configuredFrameDrawn)
                return false;
        }
        return true;
    }
    // Keep fullscreen pointer capture only while the overview is open or an
    // activation/workspace dispatch is still in flight. Once closing is under
    // way, releasing the input mask hands clicks and scroll back to the desktop
    // immediately instead of blocking for the whole close animation.
    readonly property bool overviewPointerGrab: root.surfaceMounted
        && (root.opened || root.openingPending || root.awaitingFloatingActivation
            || root.pendingActivation !== null || root.pendingWorkspace !== null)
    // When `grabbing` is true (Exposé holds exclusive keyboard focus), re-pick
    // unconditionally so clicks land on the overview. When releasing the grab
    // during close (`grabbing` is false), skip the synthetic warp if the cursor
    // rests in a hot corner's L-shaped input mask, over an interactive layer,
    // or over a non-active window that Hyprland's follow_mouse /
    // float_switch_override_focus rules would focus instead of the active
    // window. Hyprland has no pointer-only repick dispatcher, so preserving
    // keyboard focus takes precedence over stationary scroll on unfocused
    // windows under those rules.
    function repickCursorSurface(grabbing) {
        if (!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
            return;
        if (grabbing) {
            Hyprland.dispatch("(function() local p = hl.get_cursor_pos(); if p then hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y })) end end)");
            return;
        }
        var depth = Math.max(1, Math.round(root.hotCornerDepth));
        Hyprland.dispatch("(function() "
            + "local p = hl.get_cursor_pos(); if not p then return end; "
            + "local fm = hl.get_config('input:follow_mouse'); "
            + "local d = " + depth + "; "
            + "local vis = {}; "
            + "for _, mon in ipairs(hl.get_monitors() or {}) do "
            + "  if mon.active_workspace then vis[mon.active_workspace.id] = 1 end; "
            + "  if mon.active_special_workspace then vis[mon.active_special_workspace.id] = 2 end "
            + "end; "
            + "local a = hl.get_active_window(); "
            + "local aid = a and a.workspace and a.workspace.id; "
            + "local aVis = a and a.mapped and not a.hidden and a.at and a.size and (a.pinned or (aid and vis[aid])); "
            + "local aHit = aVis and p.x >= a.at.x and p.x < a.at.x + a.size.x and p.y >= a.at.y and p.y < a.at.y + a.size.y; "
            + "for _, l in ipairs(hl.get_layers() or {}) do "
            + "  local lm = l.mapped and l.monitor; "
            + "  if lm and l.x and l.y and l.w and l.h then "
            + "    local lx = p.x - l.x; local ly = p.y - l.y; "
            + "    if lx >= 0 and lx < l.w and ly >= 0 and ly < l.h then "
            + "      if l.namespace == 'expose-hot-corner' then "
            + "        local turned = (lm.transform or 0) % 2 == 1; "
            + "        local scale = (lm.scale and lm.scale > 0) and lm.scale or 1; "
            + "        local mw = (turned and lm.height or lm.width) / scale; "
            + "        local mh = (turned and lm.width or lm.height) / scale; "
            + "        local onLeft = (l.x - lm.x) < (lm.x + mw) - (l.x + l.w); "
            + "        local onTop = (l.y - lm.y) < (lm.y + mh) - (l.y + l.h); "
            + "        if (onTop and ly < d) or (not onTop and ly >= l.h - d) "
            + "            or (onLeft and lx < d) or (not onLeft and lx >= l.w - d) then return end "
            + "      elseif fm ~= 3 and (l.keyboard_interactivity or 0) ~= 0 "
            + "          and l.namespace ~= 'expose-window-overview-surface' "
            + "          and ((l.layer or 0) >= 2 or not aHit) then "
            + "        return "
            + "      end "
            + "    end "
            + "  end "
            + "end; "
            + "local fsof = hl.get_config('input:float_switch_override_focus') or 0; "
            + "if fm == 1 or ((fm == 0 or fm == 2) and fsof ~= 0) then "
            + "  local wins = hl.get_windows() or {}; "
            + "  local aboveTiles = aHit and (a.floating or (a.fullscreen or 0) ~= 0 or (aid and vis[aid] == 2)); "
            + "  if not aboveTiles then "
            + "    for _, u in ipairs(wins) do "
            + "      if u.mapped and not u.hidden and u.at and u.size then "
            + "        local uid = u.workspace and u.workspace.id; "
            + "        if (u.pinned or (uid and vis[uid])) "
            + "            and (u.floating or (u.fullscreen or 0) ~= 0 or (uid and vis[uid] == 2)) "
            + "            and p.x >= u.at.x and p.x < u.at.x + u.size.x "
            + "            and p.y >= u.at.y and p.y < u.at.y + u.size.y then "
            + "          aboveTiles = true; break "
            + "        end "
            + "      end "
            + "    end "
            + "  end; "
            + "  local bs = hl.get_config('general:border_size') or 0; "
            + "  local rob = hl.get_config('general:resize_on_border'); "
            + "  local grab = (rob == true or (type(rob) == 'number' and rob ~= 0)) "
            + "      and (bs + (hl.get_config('general:extend_border_grab_area') or 0)) or 0; "
            + "  for _, w in ipairs(wins) do "
            + "    if (not a or w.address ~= a.address) and w.mapped and not w.hidden and w.at and w.size then "
            + "      local wid = w.workspace and w.workspace.id; "
            + "      if w.pinned or (wid and vis[wid]) then "
            + "        local pad = (aHit and not w.floating) and 0 or (bs + grab); "
            + "        if p.x >= w.at.x - pad and p.x < w.at.x + w.size.x + pad "
            + "            and p.y >= w.at.y - pad and p.y < w.at.y + w.size.y + pad then "
            + "          local tiledBelow = aboveTiles and not w.floating and (w.fullscreen or 0) == 0 and not (wid and vis[wid] == 2); "
            + "          if not tiledBelow then "
            + "            if fm == 1 then return end; "
            + "            if a and ((fsof == 2 and w.floating) or (w.floating ~= a.floating)) then return end "
            + "          end "
            + "        end "
            + "      end "
            + "    end "
            + "  end "
            + "end; "
            + "hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y })) "
            + "end)");
    }
    // Hyprland picks the surface under a still pointer when a surface maps, not
    // when a mapped one grows or changes input mask. The pre-warmed overlay
    // grows from its parked 1x1, so until the mouse moved, clicks went to the
    // window beneath it. Warping the cursor to where it already is runs that
    // pick again, as mapping did.
    onSurfacesConfiguredChanged: {
        root.checkGlideGate();
        if (root.surfacesConfigured && root.opened)
            root.repickCursorSurface(true);
    }
    property int glideCapturesWaiting: 0
    onGlideCapturesWaitingChanged: root.checkGlideGate()
    function glideCaptureWaiting(waiting) {
        root.glideCapturesWaiting = Math.max(0, root.glideCapturesWaiting + (waiting ? 1 : -1));
    }
    property real motionTarget: 0
    // Cards bind to this instead of motionProgress so the animation only
    // notifies them twice, not once per frame.
    readonly property bool motionSettled: root.motionProgress >= 0.999
    property int lastRequestedBlur: -1
    property var iconCache: ({})
    // Held inside a plain object so lazy indexing inside iconFor() never writes
    // a QML property during binding evaluation; incremented on desktop entry
    // changes so app-name bindings re-evaluate too.
    readonly property var desktopEntryCache: ({ index: null })
    property int desktopEntriesRevision: 0
    function invalidateDesktopEntries() {
        root.desktopEntryCache.index = null;
        root.iconCache = {};
        root.desktopEntriesRevision++;
    }
    property int modelRevision: 0
    property var sessionToplevels: []
    // Each session window's card shape, by WindowModel.keyFor.
    property var sessionAspectRatios: ({})
    // Each window's Hyprland object as of the last update, by
    // WindowModel.keyFor, which the grid and the strip read instead of the
    // window's own. A refresh reports every window on its own; lists reading
    // the live objects would be rebuilt, and the grid with them, once for each.
    property var sessionIpc: ({})
    readonly property var allToplevels: Hyprland.toplevels ? Hyprland.toplevels.values : []
    // Every display's place on the desktop, as Hyprland reports it, for
    // telling which windows are drawn on none of them.
    readonly property var monitorPlaces: (Hyprland.monitors ? Hyprland.monitors.values : [])
        .map(function (monitor) { return monitor.lastIpcObject; })
    readonly property string focusedMonitorName: Hyprland.focusedMonitor
        ? String(Hyprland.focusedMonitor.name || "")
        : ""
    property string overviewScreenName: ""
    property bool overviewScreenPinned: false
    readonly property var effectiveOverviewScreen: {
        var screens = Quickshell.screens;
        var wanted = String(root.overviewScreenName || "");
        var fallback = null;
        for (var index = 0; index < screens.length; index++) {
            var screen = screens[index];
            if (!screen)
                continue;
            if (!fallback)
                fallback = screen;
            if (wanted && String(screen.name || "") === wanted)
                return screen;
        }
        return fallback;
    }
    readonly property string effectiveOverviewScreenName: root.effectiveOverviewScreen
        ? String(root.effectiveOverviewScreen.name || "")
        : ""
    readonly property string keyboardScreenName: {
        if (root.effectiveOverviewScreenName && (root.surfaceMounted || root.overviewScreenName))
            return root.effectiveOverviewScreenName;
        if (root.overviewScreenName)
            return root.overviewScreenName;
        if (root.focusedMonitorName)
            return root.focusedMonitorName;
        var active = Hyprland.activeToplevel;
        if (active && active.monitor)
            return String(active.monitor.name || "");
        return Quickshell.screens.length ? String(Quickshell.screens[0].name || "") : "";
    }
    // Each display gets a grid in all-monitors mode. Per-display filtering
    // keeps each screencopy capture on exactly one surface.
    readonly property var mountedScreens: {
        return DisplayModel.mountedScreens(Quickshell.screens, root.effectiveOverviewScreen,
            root.multiMonitorMode, root.surfaceMounted);
    }
    // Every display's place on the desktop, for the workspace strips.
    readonly property var displays: ScreenLayout.displays(Quickshell.screens, Hyprland.monitors ? Hyprland.monitors.values : [])
    readonly property var backdropScreens: {
        return DisplayModel.backdropScreens(Quickshell.screens, root.effectiveOverviewScreen,
            root.multiMonitorMode, root.surfaceMounted);
    }
    readonly property var overviewKeyboardTargets: {
        var active = [];
        var surfaces = surfaceInstances.instances;
        for (var index = 0; index < surfaces.length; index++)
            if (surfaces[index] && surfaces[index].hasGrid)
                active.push(surfaces[index]);
        return DisplayModel.keyboardTargets(active);
    }
    // Every listed window, which the selection is one of. Each display's grid
    // in all-monitors mode lists only its own windows, so a window is never
    // listed twice.
    readonly property var filteredToplevels: {
        var revision = root.modelRevision;
        if (root.multiMonitorMode !== "all-monitors")
            return root.toplevelsForScreen(root.keyboardScreenName);
        var result = [];
        for (var index = 0; index < root.mountedScreens.length; index++)
            result = result.concat(root.toplevelsForScreen(String(root.mountedScreens[index].name || "")));
        return result;
    }
    // What Enter opens.
    readonly property var selection: WindowModel.selectionFor(root.filteredToplevels, root.selectedToplevel, root.originToplevel)

    onSpecialWorkspacesChanged: root.handleToplevelCollectionChanged()
    onMultiMonitorModeChanged: {
        root.cancelWorkspaceSwipe();
        root.restPointer();
        root.clearPreview();
        root.modelRevision++;
        root.selectedToplevel = root.originToplevel;
    }

    onDesktopBackgroundBlurChanged: {
        if (!root.surfaceMounted)
            return;
        if (!backgroundBlurSession.running && root.desktopBackgroundBlur > 0 && !root.backgroundBlurFailed) {
            root.backgroundBlurPrimed = false;
            root.lastRequestedBlur = root.requestedBackgroundBlur();
            root.writeBackgroundBlur(root.lastRequestedBlur);
        } else {
            root.scheduleBackgroundBlurUpdate();
        }
    }

    function open(payload) {
        // Taken before the overlay takes keyboard focus. Right after a shell
        // restart the active window is not known yet; focus history may be.
        root.originToplevel = Hyprland.activeToplevel || WindowModel.mostRecent(root.allToplevels);
        root.clearSpecialRehide();
        // Anything else opening the overview takes it from a gesture closing it.
        root.cancelWorkspaceSwipe();
        if (root.gestureTrack && !root.gestureTrack.opening)
            root.releaseGestureTrack();
        // Reopening before the overlay is gone cancels the activation.
        root.pendingActivation = null;
        root.pendingWorkspace = null;
        root.glideLandingTop = null;
        root.activationRestoreWorkspaceId = -1;
        root.awaitingFloatingActivation = false;
        floatingActivationTimeout.stop();
        root.glideLandingWorkspaces = {};
        root.closingWorkspaces = null;
        root.closingCardToplevels = null;
        root.closingScreenToplevels = null;
        root.closingDeadToplevels = [];
        root.draggedToplevel = null;
        root.reorderTarget = null;
        root.animationReplay = null;
        root.addedWorkspaces = [];
        root.clearStills();
        var blurRestoreInFlight = root.backgroundBlurReleasePhase === 1 && backgroundBlurSession.running;
        if (!blurRestoreInFlight)
            root.backgroundBlurReleasePhase = 0;
        root.closeSettings();
        root.filterText = "";
        root.desktopAfterDismiss = false;
        var options = root.payloadOptions(payload);
        root.appKeys = root.appKeysFor(options.mode, options.apps);
        root.workspaceScope = root.initialWorkspaceScope;
        root.dismissNotifyShell = false;
        if (root.surfaceMounted) {
            if (blurRestoreInFlight) {
                root.openingPending = true;
                root.refreshHyprlandState();
                root.applyToplevelMetadata();
                return;
            }
            root.opened = true;
            root.animateMotionTo(1);
            root.refreshHyprlandState();
            root.applyToplevelMetadata();
            Qt.callLater(root.focusKeyboardSurface);
            return;
        }
        if (root.openingPending)
            return;
        if (!root.overviewScreenPinned)
            root.overviewScreenName = root.keyboardScreenName;
        overviewMotionAnimation.stop();
        root.motionTarget = 0;
        root.motionProgress = 0;
        root.openingPending = true;
        root.refreshHyprlandState();
        root.resetSessionToplevels();
        root.selectedToplevel = root.originToplevel;
        root.restPointer();
        // The pointer may have moved anywhere since the last session.
        root.pointerSurface = null;
        root.clearPreview();
        root.backgroundBlurPrimed = false;
        root.backgroundBlurFailed = false;
        if (root.desktopBackgroundBlur > 0) {
            if (!blurRestoreInFlight)
                root.requestBackgroundBlurOpen();
        } else {
            root.prepareOpenSurface();
        }
    }

    function close() {
        root.startDismiss(false);
    }

    // Openings without desktop blur (Wallpaper mode, or blur 0) skip the blur
    // session, so its layer rule is installed up front as well.
    function installLayerRule() {
        Quickshell.execDetached([root.pluginDir + "/background-blur-session", "--layer-rule"]);
    }
    Component.onCompleted: {
        root.installLayerRule();
        root.notifyWorkspaceGesture(false, false);
        root.probeWorkspaceGesture();
    }
    Component.onDestruction: root.notifyWorkspaceGesture(false, false)

    function startDismiss(notifyShell, replay) {
        root.stopGlideGate();
        root.cancelWorkspaceSwipe();
        // However it closes, an overview the fingers held part way has never
        // settled; see beginExitMotion.
        var followed = !!root.gestureTrack;
        root.gestureTrack = null;
        gestureTrackTimeout.stop();
        root.stopGestureCatchUp();
        if ((root.opened || root.openingPending) && root.surfaceMounted && !root.closingCardToplevels) {
            var heldWorkspaces = Object.create(null);
            var heldCards = Object.create(null);
            var heldScreens = Object.create(null);
            var screens = Quickshell.screens || [];
            for (var index = 0; index < screens.length; index++) {
                var name = String(screens[index].name || "");
                heldWorkspaces[name] = root.workspaceForScreen(name);
                heldCards[name] = root.toplevelsOnScreen(name);
                heldScreens[name] = root.toplevelsForScreen(name);
            }
            var keyboardScreen = String(root.keyboardScreenName || "");
            if (!Object.prototype.hasOwnProperty.call(heldCards, keyboardScreen)) {
                heldWorkspaces[keyboardScreen] = root.workspaceForScreen(keyboardScreen);
                heldCards[keyboardScreen] = root.toplevelsOnScreen(keyboardScreen);
                heldScreens[keyboardScreen] = root.toplevelsForScreen(keyboardScreen);
            }
            root.closingWorkspaces = heldWorkspaces;
            root.closingCardToplevels = heldCards;
            root.closingScreenToplevels = heldScreens;
        }
        root.openingPending = false;
        movedWindowRefresh.stop();
        sessionOrderSettle.stop();
        root.closeSettings();
        root.animationReplay = replay || null;
        root.restPointer();
        root.clearPreview();
        // Letting go of the keyboard gives it back to the window that had it.
        // One on a hidden special workspace brings that workspace back, so a
        // close that chose nothing hides it again (see onRawEvent).
        if (root.opened) {
            root.specialRehide = root.pendingActivation || root.pendingWorkspace
                ? null : root.hiddenSpecialOf(root.originToplevel);
            if (root.specialRehide)
                specialRehideTimeout.restart();
        }
        root.opened = false;
        root.dismissNotifyShell = root.dismissNotifyShell || notifyShell;
        if (root.backgroundBlurReleasePhase > 0)
            return;
        if (root.surfaceMounted) {
            if (!root.awaitingFloatingActivation)
                root.beginExitMotion(followed);
            return;
        }
        overviewMotionAnimation.stop();
        root.motionTarget = 0;
        root.motionProgress = 0;
        root.backgroundBlurPrimed = false;
        root.backgroundBlurReleasePhase = 0;
        if (root.backgroundBlurActive) {
            if (backgroundBlurSession.running && root.backgroundBlurReady && !root.backgroundBlurStopping) {
                root.requestBackgroundBlurClose();
            } else {
                root.backgroundBlurActive = false;
                root.backgroundBlurSeq++;
                root.backgroundBlurPendingCommand = "";
            }
        }
        root.clearOverviewScreen();
        root.finishDismiss();
        root.syncBackgroundBlurResident();
    }

    // The special workspace each display shows, by display name, as
    // Hyprland's activespecial events report it; "" for none. Kept from the
    // events rather than read from the last refresh, which a keybind pressed
    // while the overview is open leaves out of date.
    property var shownSpecials: ({})
    function specialShownOn(monitor) {
        var name = String(monitor.name || "");
        if (root.shownSpecials.hasOwnProperty(name))
            return root.shownSpecials[name];
        var shown = monitor.lastIpcObject ? monitor.lastIpcObject.specialWorkspace : null;
        return shown ? String(shown.name || "") : "";
    }

    // A special workspace to hide again once Hyprland brings it back:
    // { name, monitor, address, focused }, or null.
    property var specialRehide: null
    function hiddenSpecialOf(top) {
        var name = top && top.workspace ? String(top.workspace.name || "") : "";
        var monitor = top ? top.monitor : null;
        var address = top ? String(top.address || "").replace(/^0x/, "") : "";
        if (name.indexOf("special:") !== 0 || !monitor || !address || root.specialShownOn(monitor) === name)
            return null;
        return { name: name, monitor: String(monitor.name || ""), address: address, focused: false };
    }

    // Hyprland hands the keyboard back, and with it the special workspace,
    // within a frame or two. Only that return counts: one asked for later,
    // by a key or a command, is left alone.
    function handleSpecialRehideEvent(event) {
        var rehide = root.specialRehide;
        if (event.name === "activewindowv2") {
            var address = String(event.data || "").replace(/^0x/, "");
            // Empty while the overlay holds the keyboard.
            if (!rehide || !address)
                return;
            if (address === rehide.address)
                rehide.focused = true;
            else
                root.clearSpecialRehide();
            return;
        }
        var data = String(event.data || "");
        var comma = data.lastIndexOf(",");
        var shown = data.slice(0, comma);
        var monitor = data.slice(comma + 1);
        var next = Object.assign({}, root.shownSpecials);
        next[monitor] = shown;
        root.shownSpecials = next;
        if (!rehide || monitor !== rehide.monitor)
            return;
        root.clearSpecialRehide();
        var lua = root.luaMonitorName(monitor);
        // Hyprland may have moved on since it sent the event, so it checks
        // that this is still the workspace shown as it hides it.
        if (rehide.focused && shown === rehide.name && lua)
            Hyprland.dispatch("(function() local m = hl.get_monitor('" + lua + "'); "
                + "local shown = m and m.active_special_workspace; "
                + "if shown and shown.name == " + root.luaString(rehide.name)
                + " then m:set_special_workspace(nil) end end)");
    }

    function clearSpecialRehide() {
        root.specialRehide = null;
        specialRehideTimeout.stop();
    }

    Timer {
        id: specialRehideTimeout
        interval: 500
        onTriggered: root.specialRehide = null
    }

    // A closing with no window to fly home fades out whole. An overview the
    // fingers held part way (`followed`) never settled, and has no flight
    // under way to keep.
    function beginExitMotion(followed) {
        if (root.glideStyle && (root.motionSettled || followed) && !root.glideAnythingLands())
            root.glideFading = true;
        root.animateMotionTo(0);
    }

    function finishFloatingActivation() {
        if (!root.awaitingFloatingActivation)
            return;
        root.awaitingFloatingActivation = false;
        floatingActivationTimeout.stop();
        root.beginExitMotion();
    }

    Timer {
        id: floatingActivationTimeout
        // The compositor normally acknowledges the dispatch before this.
        interval: 300
        onTriggered: {
            if (root.pendingActivation)
                root.dispatchPendingActivation();
            root.finishFloatingActivation();
        }
    }

    function dismiss() {
        root.startDismiss(true);
    }

    function toggle() {
        root.showOverview("all-windows", "");
    }

    // { "mode": "app-windows" } opens on the focused app's windows, and with
    // "apps": "id,id" on those apps' windows; anything else, including no
    // payload, opens on every window.
    function payloadOptions(payload) {
        try {
            var options = typeof payload === "string" ? JSON.parse(payload || "{}") : payload;
            return options && typeof options === "object" ? options : {};
        } catch (error) {
            return {};
        }
    }

    // The apps a mode shows: none for every window; for App windows, those
    // named by `appIds`, else the focused app. With no window to take the
    // app from, App windows has none and shows every window.
    function appKeysFor(mode, appIds) {
        if (mode !== "app-windows")
            return [];
        var keys = WindowModel.appKeysFrom(appIds);
        if (keys.length)
            return keys;
        var focused = WindowModel.appKeyFor(root.originToplevel);
        return focused ? [focused] : [];
    }

    // Whether the open overview already shows a mode and its apps, in any order.
    function showsOverviewMode(mode, appIds) {
        var keys = root.appKeysFor(mode, appIds);
        return keys.length === root.appKeys.length
            && keys.every(function (key) { return root.appKeys.indexOf(key) !== -1; });
    }

    // A corner or key for a mode: opens Exposé in that mode, closes it when it
    // is already showing that mode, and otherwise switches in place, as macOS
    // moves between Mission Control and Application Windows.
    function showOverview(mode, screenName, appIds) {
        if (root.opened || root.openingPending) {
            if (root.showsOverviewMode(mode, appIds))
                root.dismiss();
            else
                root.switchOverviewMode(mode, appIds);
            return;
        }
        var name = String(screenName || "");
        if (name) {
            root.overviewScreenPinned = true;
            root.overviewScreenName = name;
        }
        root.open(JSON.stringify({ mode: mode, apps: appIds }));
    }

    // Opens Exposé in a mode, or switches an open one to it.
    function openOverview(mode, appIds) {
        if (!root.opened && !root.openingPending) {
            root.open(JSON.stringify({ mode: mode, apps: appIds }));
        } else if (!root.showsOverviewMode(mode, appIds)) {
            root.switchOverviewMode(mode, appIds);
        } else {
            // Already showing it, but a gesture may still be holding it part
            // way: the request to open wins over the fingers.
            root.animationReplay = null;
            root.releaseGestureTrack();
        }
    }

    function switchOverviewMode(mode, appIds) {
        root.cancelWorkspaceSwipe();
        root.releaseGestureTrack();
        root.animationReplay = null;
        root.appKeys = root.appKeysFor(mode, appIds);
        root.filterText = "";
        root.restPointer();
        root.clearPreview();
        root.modelRevision++;
        root.selectedToplevel = root.originToplevel;
    }

    // The Desktop corner or key. With Exposé open it closes Exposé and shows
    // the desktop, as the macOS Desktop corner does from Mission Control.
    function toggleDesktop() {
        root.animationReplay = null;
        // A Desktop waiting for Exposé to close counts as shown, so a second
        // toggle cancels it.
        if (root.desktopAfterDismiss) {
            root.desktopAfterDismiss = false;
            return;
        }
        if (root.opened || root.openingPending) {
            root.desktopAfterDismiss = true;
            root.dismiss();
            return;
        }
        showDesktop.toggle();
    }

    // A corner's or a gesture's action. The command is for the "command" action.
    function runCornerAction(action, screenName, command) {
        if (action === "desktop") {
            root.toggleDesktop();
            return;
        }
        if (action === "all-windows" || action === "app-windows") {
            root.showOverview(action, screenName);
            return;
        }
        var argv = HotCorners.argvFor(action, command);
        if (!argv)
            return;
        root.animationReplay = null;
        // What the corner opens should not land behind the overview.
        if (root.opened || root.openingPending)
            root.dismiss();
        Quickshell.execDetached(argv);
    }

    function requestedBackgroundBlur() {
        return Math.max(0, Math.round(root.desktopBackgroundBlur));
    }

    function stopBackgroundBlurSession() {
        if (!backgroundBlurSession.running)
            return;
        root.backgroundBlurStopping = true;
        root.backgroundBlurReady = false;
        backgroundBlurSession.running = false;
    }

    function syncBackgroundBlurResident() {
        if (root.backgroundBlurDesired) {
            if (!backgroundBlurSession.running)
                backgroundBlurSession.running = true;
            return;
        }
        if (!root.surfaceMounted && !root.openingPending
                && root.backgroundBlurReleasePhase === 0 && !root.backgroundBlurActive
                && backgroundBlurSession.running && !root.backgroundBlurStopping)
            root.stopBackgroundBlurSession();
    }

    function sendBackgroundBlurCommand(line) {
        if (backgroundBlurSession.running && root.backgroundBlurReady && !root.backgroundBlurStopping) {
            backgroundBlurSession.write(line);
            return;
        }
        root.backgroundBlurPendingCommand = line;
        if (!backgroundBlurSession.running)
            backgroundBlurSession.running = true;
    }

    function requestBackgroundBlurOpen() {
        var initialBlur = root.requestedBackgroundBlur();
        root.backgroundBlurSeq++;
        root.lastRequestedBlur = initialBlur;
        root.backgroundBlurPrimed = false;
        root.backgroundBlurActive = true;
        root.sendBackgroundBlurCommand("open " + root.backgroundBlurSeq + " " + initialBlur + "\n");
    }

    function requestBackgroundBlurClose() {
        root.backgroundBlurSeq++;
        root.sendBackgroundBlurCommand("close " + root.backgroundBlurSeq + "\n");
    }

    function writeBackgroundBlur(size) {
        root.backgroundBlurSeq++;
        if (size > 0)
            root.backgroundBlurActive = true;
        root.sendBackgroundBlurCommand("set " + root.backgroundBlurSeq + " " + String(size) + "\n");
    }

    function scheduleBackgroundBlurUpdate() {
        if (backgroundBlurSession.running && !backgroundBlurUpdate.running)
            backgroundBlurUpdate.start();
    }

    function prepareOpenSurface() {
        if (!root.openingPending)
            return;
        if (root.desktopBackgroundBlur > 0 && !root.backgroundBlurFailed) {
            if (!backgroundBlurSession.running) {
                root.requestBackgroundBlurOpen();
                return;
            }
            if (!root.backgroundBlurPrimed)
                return;
        }
        if (!root.overviewScreenPinned)
            root.overviewScreenName = root.focusedMonitorName || root.keyboardScreenName;
        root.surfaceMounted = true;
        Qt.callLater(function () {
            if (!root.surfaceMounted || !root.openingPending)
                return;
            root.opened = true;
            root.openingPending = false;
            if (root.glideMotion && !Style.reduceMotion) {
                root.glideGateActive = true;
                glideGate.reset();
                glideGate.start();
                root.checkGlideGate();
            } else {
                root.animateMotionTo(1);
            }
            root.focusKeyboardSurface();
        });
    }

    function animateMotionTo(target) {
        root.stopGlideGate();
        var next = target >= 0.5 ? 1 : 0;
        overviewMotionAnimation.stop();
        // An opening that follows the fingers waits on them, not on a clock.
        if (next > 0 && root.gestureTrack && root.gestureTrack.opening) {
            if (root.motionTarget <= 0)
                root.slideMotionDirection = String(root.slideDirection["in"]);
            root.motionTarget = 1;
            root.motionEpoch++;
            root.startGestureCatchUp();
            root.applyGestureTrack();
            return;
        }
        root.motionTarget = next;
        var distance = Math.abs(next - root.motionProgress);
        // Omarchy's no-animations mode (`omarchy toggle animations`) skips the
        // transition and lands on the final frame.
        if (distance < 0.001 || Style.reduceMotion) {
            root.motionProgress = next;
            root.completeMotion();
            return;
        }
        if (root.motionProgress <= 0.001 || root.motionProgress >= 0.999)
            root.slideMotionDirection = String(root.slideDirection[next > 0 ? "in" : "out"]);
        root.motionEpoch++;
        overviewMotionAnimation.from = root.motionProgress;
        overviewMotionAnimation.to = next;
        var configuredDuration = next > root.motionProgress
            ? root.animationInDurationFor(root.animationStyle)
            : root.animationOutDurationFor(root.animationStyle);
        overviewMotionAnimation.duration = Math.max(1, Math.round(configuredDuration * distance));
        if (root.glideStyle) {
            // One ease-out both ways: windows leave at once, without a jump on
            // the first frame, and settle softly into the grid or back onto
            // the desktop.
            overviewMotionAnimation.easing.type = Easing.BezierSpline;
            overviewMotionAnimation.easing.bezierCurve = [0.25, 0.75, 0.25, 1, 1, 1];
        } else {
            // Ease-out both ways so closing responds on the first frame
            // instead of sitting visually still through an ease-in dead zone.
            overviewMotionAnimation.easing.type = root.animationStyle === "original"
                ? Easing.OutQuart
                : Easing.OutCubic;
        }
        overviewMotionAnimation.start();
    }

    // Settings' animation preview: the overview really closes and, after a
    // moment on the desktop, opens again as it was, so both animations show as
    // they are. After a short pause on the settled overview, Settings returns
    // to its page. Holds { mode, apps, screen, category }, and `reopened` once
    // the overview is on its way back. Anything else the user asks for
    // meanwhile ends the preview: an opening, a dismissal, another mode,
    // Settings, the desktop, a corner's or gesture's action, or interacting
    // with the overview.
    property var animationReplay: null
    onAnimationReplayChanged: {
        if (!root.animationReplay)
            animationReplayPause.stop();
        if (!root.animationReplay || !root.animationReplay.reopened)
            animationReplayReturn.stop();
    }

    function previewAnimation() {
        if (!root.opened || !root.motionSettled)
            return;
        // The shell is not told: the overview is back before it could matter.
        root.startDismiss(false, {
            mode: root.overviewMode,
            apps: root.appKeys.join(","),
            screen: root.effectiveOverviewScreenName,
            category: root.settingsCategoryIndex,
            reopened: false
        });
    }

    Timer {
        id: animationReplayPause
        interval: 300
        onTriggered: {
            var replay = root.animationReplay;
            if (!replay || replay.reopened || root.opened || root.openingPending || root.surfaceMounted)
                return;
            // The blur restore is still in flight.
            if (root.backgroundBlurReleasePhase > 0) {
                animationReplayPause.restart();
                return;
            }
            if (replay.screen) {
                root.overviewScreenPinned = true;
                root.overviewScreenName = replay.screen;
            }
            root.open(JSON.stringify({ mode: replay.mode, apps: replay.apps }));
            replay.reopened = true;
            root.animationReplay = replay;
        }
    }

    Timer {
        id: animationReplayReturn
        interval: 1000
        onTriggered: {
            var replay = root.animationReplay;
            if (!replay || !replay.reopened || !root.opened || !root.surfaceMounted || !root.motionSettled || root.settingsOpen)
                return;
            root.openSettings(replay.category);
            // Back on the button, the page's first control.
            Qt.callLater(function () {
                var surface = root.keyboardSurface();
                if (surface && root.settingsOpen)
                    surface.focusFirstSettingsControl();
            });
        }
    }

    function completeMotion() {
        root.motionProgress = root.motionTarget;
        if (root.motionTarget > 0) {
            root.glideFading = false;
            root.scheduleBackgroundBlurUpdate();
            compositorBorders.refresh();
            Qt.callLater(root.focusKeyboardSurface);
            var replay = root.animationReplay;
            if (replay && replay.reopened)
                animationReplayReturn.restart();
            return;
        }
        backgroundBlurUpdate.stop();
        if (backgroundBlurSession.running && root.backgroundBlurActive) {
            root.backgroundBlurReleasePhase = 1;
            root.backgroundBlurPrimed = false;
            root.requestBackgroundBlurClose();
            return;
        }
        root.releaseBlurredSurface();
    }

    function releaseBlurredSurface() {
        root.surfaceMounted = false;
        root.closingWorkspaces = null;
        root.closingCardToplevels = null;
        root.closingScreenToplevels = null;
        root.closingDeadToplevels = [];
        root.backgroundBlurPrimed = false;
        root.clearOverviewScreen();
        root.backgroundBlurReleasePhase = 0;
        root.finishDismiss();
        root.scheduleHotCornerRearm();
        root.syncBackgroundBlurResident();
    }

    function finishDismiss() {
        if (root.pendingActivation || root.pendingWorkspace)
            root.dispatchPendingActivation();
        if (root.desktopAfterDismiss) {
            root.desktopAfterDismiss = false;
            showDesktop.show();
        }
        var notifyShell = root.dismissNotifyShell;
        root.dismissNotifyShell = false;
        if (notifyShell && root.shell && typeof root.shell.hide === "function")
            root.shell.hide(root.pluginId);
        if (root.animationReplay)
            animationReplayPause.restart();
    }

    function updatePluginSetting(name, value) {
        return pluginSettings.update(name, value);
    }

    // Stores a simple setting from the schema; returns the value it now has.
    function setSetting(name, value) {
        if (name === "hotCornerEnabled")
            return root.setHotCornerEnabled(value);
        if (name === "hotCornerPosition")
            return root.setHotCornerPosition(value);
        var corner = root.cornerForSetting(name);
        if (corner)
            return root.setHotCornerAction(corner, value);
        var next = SettingsSchema.normalize(name, value, root[name]);
        // This one's default moves, so a choice that matches it is stored too.
        var current = name === "swipeWorkspacesInOverview" ? root.storedSwipeInOverview : root[name];
        if (next !== current)
            root.updatePluginSetting(name, next);
        return next;
    }

    // IPC form of setSetting: rejects unlisted options and non on/off booleans
    // with a message, and answers with the stored value as text.
    function setSettingFromIpc(name, text) {
        var parsed = SettingsSchema.parseIpc(name, text);
        if (parsed.error)
            return parsed.error;
        var next = root.setSetting(name, parsed.value);
        return typeof next === "boolean" ? (next ? "on" : "off") : String(next);
    }

    function clampAnimationDuration(value) {
        var numeric = Number(value);
        if (!isFinite(numeric))
            return 320;
        var clamped = Math.max(100, Math.min(800, numeric));
        return Math.round(clamped / 10) * 10;
    }

    function animationTimingFor(style) {
        var mode = root.animationStyles.indexOf(style) !== -1 ? style : "original";
        return root.animationTimings[mode];
    }

    function animationInDurationFor(style) {
        if (root.animationInDurationPreview >= 0 && root.animationDurationPreviewStyle === style)
            return root.animationInDurationPreview;
        return Number(root.animationTimingFor(style)["in"]);
    }

    function animationOutDurationFor(style) {
        if (root.animationOutDurationPreview >= 0 && root.animationDurationPreviewStyle === style)
            return root.animationOutDurationPreview;
        return Number(root.animationTimingFor(style)["out"]);
    }

    function setAnimationTiming(style, inValue, outValue, separate) {
        var mode = root.animationStyles.indexOf(style) !== -1 ? style : "original";
        var nextIn = root.clampAnimationDuration(inValue);
        var nextOut = root.clampAnimationDuration(outValue);
        var nextSeparate = separate === true;
        if (mode === "slide" && !nextSeparate)
            root.setSlideDirection(root.slideDirection["in"]);
        var current = root.animationTimingFor(mode);
        if (nextIn !== Number(current["in"])
                || nextOut !== Number(current["out"])
                || nextSeparate !== (current.separate === true)) {
            var timings = {};
            for (var index = 0; index < root.animationStyles.length; index++) {
                var animationMode = root.animationStyles[index];
                var timing = root.animationTimingFor(animationMode);
                timings[animationMode] = animationMode === mode
                    ? {"in": nextIn, "out": nextOut, separate: nextSeparate}
                    : {"in": Number(timing["in"]), "out": Number(timing["out"]), separate: timing.separate === true};
            }
            root.updatePluginSetting("animationTimings", timings);
        }
        return {"in": nextIn, "out": nextOut, separate: nextSeparate};
    }

    function setAnimationDuration(style, value) {
        var next = root.clampAnimationDuration(value);
        root.setAnimationTiming(style, next, next, false);
        return next;
    }

    function setAnimationDurationIn(style, value) {
        var timing = root.animationTimingFor(style);
        var next = root.clampAnimationDuration(value);
        root.setAnimationTiming(style, next, timing["out"], true);
        return next;
    }

    function setAnimationDurationOut(style, value) {
        var timing = root.animationTimingFor(style);
        var next = root.clampAnimationDuration(value);
        root.setAnimationTiming(style, timing["in"], next, true);
        return next;
    }

    function setAnimationTimingSeparate(style, separate) {
        var timing = root.animationTimingFor(style);
        return separate
            ? root.setAnimationTiming(style, timing["in"], timing["out"], true)
            : root.setAnimationTiming(style, timing["in"], timing["in"], false);
    }

    function isSlideDirection(value) {
        var direction = String(value === null || value === undefined ? "" : value);
        return root.slideDirections.indexOf(direction) !== -1;
    }

    function normalizeSlideDirection(value) {
        var direction = String(value === null || value === undefined ? "" : value);
        return root.isSlideDirection(direction) ? direction : "left";
    }

    function setSlideDirections(inValue, outValue) {
        var nextIn = root.normalizeSlideDirection(inValue);
        var nextOut = root.normalizeSlideDirection(outValue);
        var current = root.slideDirection;
        if (nextIn !== String(current["in"]) || nextOut !== String(current["out"]))
            root.updatePluginSetting("slideDirection", {"in": nextIn, "out": nextOut});
    }

    function setSlideDirection(value) {
        var next = root.normalizeSlideDirection(value);
        root.setSlideDirections(next, next);
        return next;
    }

    // Splitting a side also splits slide timing: one toggle governs both.
    function setSlideDirectionIn(value) {
        var next = root.normalizeSlideDirection(value);
        root.setAnimationTimingSeparate("slide", true);
        root.setSlideDirections(next, root.slideDirection["out"]);
        return next;
    }

    function setSlideDirectionOut(value) {
        var next = root.normalizeSlideDirection(value);
        root.setAnimationTimingSeparate("slide", true);
        root.setSlideDirections(root.slideDirection["in"], next);
        return next;
    }

    function clearAnimationTimingPreview() {
        root.animationDurationPreviewStyle = "";
        root.animationInDurationPreview = -1;
        root.animationOutDurationPreview = -1;
    }

    // Opens on the first page, or on the page given.
    function openSettings(categoryIndex) {
        root.cancelWorkspaceSwipe();
        root.releaseGestureTrack();
        // A closing overview opens again too, rather than leaving Settings
        // open on nothing.
        if (!root.opened && !root.openingPending)
            root.open("{}");
        root.animationReplay = null;
        root.closeFooterHideConfirmation();
        root.clearAnimationTimingPreview();
        root.backgroundBlurPreview = -1;
        root.backgroundDimPreview = -1;
        root.hotCornerDelayPreview = -1;
        root.workspaceSwipeSpeedPreview = -1;
        root.settingsCategoryIndex = Number(categoryIndex) || 0;
        root.settingsOpen = true;
        Qt.callLater(root.focusKeyboardSurface);
    }

    function closeSettings() {
        var restoreKeyboardFocus = root.settingsOpen && root.opened;
        root.animationReplay = null;
        root.closeFooterHideConfirmation();
        root.settingsOpen = false;
        root.clearAnimationTimingPreview();
        root.backgroundBlurPreview = -1;
        root.backgroundDimPreview = -1;
        root.hotCornerDelayPreview = -1;
        root.workspaceSwipeSpeedPreview = -1;
        if (restoreKeyboardFocus)
            Qt.callLater(function () {
                if (root.opened)
                    root.focusKeyboardSurface();
            });
    }

    function clearPreview() {
        previewExitTimer.stop();
        root.previewSlowMotion = false;
        root.previewNavigationSlowMotion = false;
        root.previewToplevel = null;
        root.previewExitToplevel = null;
    }

    function cornerForSetting(name) {
        for (var index = 0; index < HotCorners.positions.length; index++)
            if (HotCorners.keyFor(HotCorners.positions[index]) === name)
                return HotCorners.positions[index];
        return "";
    }

    function storeCornerSettings(settings) {
        for (var key in settings)
            root.updatePluginSetting(key, settings[key]);
    }

    // One corner's action; the other corners keep theirs.
    function setHotCornerAction(position, action) {
        if (!HotCorners.isPosition(position))
            return "";
        var next = HotCorners.isAction(action) ? action : "off";
        root.storeCornerSettings(HotCorners.withAction(root.pluginEntry, position, next));
        return next;
    }

    // The shell command a corner runs when its action is "command".
    function setHotCornerCommand(position, command) {
        if (!HotCorners.isPosition(position))
            return "";
        var next = String(command || "").trim();
        if (next !== root.hotCornerCommands[position])
            root.updatePluginSetting(HotCorners.commandKeyFor(position), next);
        return next;
    }

    // The shell command a gesture runs when its action is "command".
    function setGestureCommand(slot, command) {
        if (!Gestures.isSlot(slot))
            return "";
        var next = String(command || "").trim();
        if (next !== root.gestureCommands[slot])
            root.updatePluginSetting(Gestures.commandKeyFor(slot), next);
        return next;
    }

    // The single-corner setting: that corner opens all windows, alone.
    function setHotCornerPosition(position) {
        var next = HotCorners.isPosition(position) ? position : "top-left";
        root.storeCornerSettings(HotCorners.withAllWindowsAt(root.pluginEntry, next));
        return next;
    }

    function setHotCornerEnabled(enabled) {
        var next = enabled === true;
        // The corner is also disabled while settings load; an early "off"
        // command must still be queued even though the surface is inactive.
        root.updatePluginSetting("hotCornerEnabled", next);
        return next;
    }

    function requestFooterHide() {
        if (!root.showFooter)
            return;
        root.footerHideAcknowledged = false;
        root.footerHideConfirmationOpen = true;
    }

    function closeFooterHideConfirmation() {
        root.footerHideConfirmationOpen = false;
        root.footerHideAcknowledged = false;
    }

    function confirmFooterHide() {
        if (!root.footerHideConfirmationOpen || !root.footerHideAcknowledged || !root.showFooter)
            return;
        root.updatePluginSetting("showFooter", false);
        root.closeFooterHideConfirmation();
    }

    function hotCornerHovered() {
        var corners = hotCornerInstances.instances;
        for (var cIndex = 0; cIndex < corners.length; cIndex++)
            if (corners[cIndex] && corners[cIndex].cornerHovered())
                return true;
        var surfaces = surfaceInstances.instances;
        for (var sIndex = 0; sIndex < surfaces.length; sIndex++)
            if (surfaces[sIndex] && surfaces[sIndex].surfaceActive && surfaces[sIndex].cornerHovered())
                return true;
        return false;
    }

    // A freshly mapped overview gets no pointer enter until the pointer moves,
    // so until one of its surfaces has seen the pointer it may still be resting
    // in the corner underneath.
    function overviewPointerSeen() {
        var surfaces = surfaceInstances.instances;
        for (var index = 0; index < surfaces.length; index++)
            if (surfaces[index] && surfaces[index].surfaceActive && surfaces[index].pointerInside)
                return true;
        return false;
    }

    // Every corner shares one latch: after any corner fires, none fires again
    // until the pointer has left the corners (see hotCornerRearm).
    function triggerHotCorner(screenName, position) {
        if (!root.hotCornerEnabled || !root.hotCornerArmed)
            return;
        // Corners still close whatever they opened.
        var idle = !root.opened && !root.openingPending && showDesktop.phase === "idle";
        if (idle && root.hotCornerIgnoreFullscreen && HotCorners.showsFullscreen(Hyprland.monitors ? Hyprland.monitors.values : [], screenName))
            return;
        root.hotCornerArmed = false;
        root.runCornerAction(root.hotCornerActions[position], screenName, root.hotCornerCommands[position]);
    }

    function clearOverviewScreen() {
        root.overviewScreenPinned = false;
        root.overviewScreenName = "";
    }

    function scheduleHotCornerRearm() {
        hotCornerRearm.restart();
    }

    onHotCornerEnabledChanged: {
        if (!root.hotCornerEnabled) {
            hotCornerRearm.stop();
            root.hotCornerArmed = true;
        }
    }

    // Keyboard focus goes wherever it belongs now: the settings when they are
    // open, the window grid otherwise. Every request asks the same question, so
    // a late one from the open sequence cannot pull focus out of settings.
    function focusKeyboardSurface() {
        var surface = root.keyboardSurface();
        if (!surface)
            return;
        if (root.settingsOpen)
            surface.focusSettings();
        else
            surface.keyboardItem.forceActiveFocus();
    }

    // The mounted surface that takes the keyboard, or null while unmounted.
    function keyboardSurface() {
        var surfaces = surfaceInstances.instances;
        for (var index = 0; index < surfaces.length; index++)
            if (surfaces[index] && surfaces[index].hasGrid && surfaces[index].acceptsKeyboard)
                return surfaces[index];
        return null;
    }

    // How IPC names a window: its title, or its application when untitled.
    function windowLabel(top) {
        return String(top.title || WindowModel.appIdFor(top));
    }

    // An arrow key's move, for IPC.
    function moveFromIpc(dx, dy) {
        root.moveDirectional(dx, dy, false);
    }

    function focusSettingsItem(item) {
        if (!item || !item.visible || !item.enabled)
            return false;
        item.forceActiveFocus();
        return true;
    }

    // Tab/Shift+Tab wrap through every focusable item. Up/Down (and Left/Right
    // inside the confirmation dialog) step without wrapping, so arrow keys never
    // jump from the last control back to the sidebar.
    function handleSettingsNavigation(event) {
        if (!root.settingsOpen)
            return false;
        var isTab = event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab;
        var isStep = event.key === Qt.Key_Up || event.key === Qt.Key_Down
            || (root.footerHideConfirmationOpen && (event.key === Qt.Key_Left || event.key === Qt.Key_Right));
        if (!isTab && !isStep)
            return false;
        var forward = isTab
            ? event.key !== Qt.Key_Backtab && !(event.modifiers & Qt.ShiftModifier)
            : event.key === Qt.Key_Down || event.key === Qt.Key_Right;
        var surface = root.keyboardSurface();
        if (!surface)
            return false;
        if (root.footerHideConfirmationOpen)
            surface.moveFooterConfirmationFocus(forward, isTab);
        else
            surface.moveSettingsFocus(forward, isTab);
        event.accepted = true;
        return true;
    }

    function handleSettingsTab(event) {
        if (event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab)
            return false;
        return root.handleSettingsNavigation(event);
    }

    // Wherever the grid is laid out anew: no card is pointed at until the
    // pointer moves again.
    function restPointer() {
        root.hoveredToplevel = null;
        root.pointedToplevel = null;
    }

    // From each card, as the pointer comes onto it or leaves it, whichever of
    // the two moved. A card the pointer has left is no longer pointed at, so
    // sliding back under it does not count.
    function notePointerOver(top, over) {
        if (over) {
            root.pointerToplevel = top;
            return;
        }
        if (root.pointerToplevel === top)
            root.pointerToplevel = null;
        if (root.pointedToplevel === top)
            root.pointedToplevel = null;
    }

    // Every hover event on an overview surface. Cards moving under a still
    // pointer bring them too, from where it rests, so only one from anywhere
    // else means the pointer moved.
    function notePointer(surface, position) {
        var moved = root.pointerSurface !== null && (surface !== root.pointerSurface
            || position.x !== root.pointerPosition.x || position.y !== root.pointerPosition.y);
        root.pointerSurface = surface;
        root.pointerPosition = position;
        // Only once Qt has delivered the move to the cards as well: the
        // surface hears of it first, while a card just left still has it.
        if (moved)
            Qt.callLater(function () { root.pointedToplevel = root.pointerToplevel; });
    }

    function setFilter(value) {
        root.cancelWorkspaceSwipe();
        root.animationReplay = null;
        root.filterText = value;
        root.restPointer();
        root.clearPreview();
        root.modelRevision++;
        root.selectedToplevel = root.filteredToplevels[0] || null;
    }

    function setWorkspaceScope(value) {
        var next = value === "current" ? "current" : "all";
        if (next === "current" && !root.workspaceForScreen(root.keyboardScreenName))
            return;
        if (next === root.workspaceScope)
            return;
        root.cancelWorkspaceSwipe();
        root.animationReplay = null;
        root.workspaceScope = next;
        root.restPointer();
        root.clearPreview();
        root.modelRevision++;
        root.selectedToplevel = root.originToplevel;
    }

    function toggleWorkspaceScope() {
        root.setWorkspaceScope(root.workspaceScope === "all" ? "current" : "all");
    }

    function refreshHyprlandState() {
        Hyprland.refreshMonitors();
        Hyprland.refreshWorkspaces();
        Hyprland.refreshToplevels();
    }

    function handleDisplayStateChanged() {
        if (!root.opened && !root.openingPending)
            return;
        if (root.workspaceSwipe)
            root.reconcileWorkspaceSwipe();
        if (!root.overviewScreenPinned && (!root.surfaceMounted || root.openingPending))
            root.overviewScreenName = root.focusedMonitorName || root.keyboardScreenName;
        root.restPointer();
        root.clearPreview();
        root.modelRevision++;
    }

    // A Hyprland refresh reports every window's change on its own, so the
    // grid is updated once after the last of them instead of once for each.
    function handleToplevelMetadataChanged() {
        if (root.opened || root.openingPending)
            Qt.callLater(root.applyToplevelMetadata);
    }

    function applyToplevelMetadata() {
        if (!root.opened && !root.openingPending)
            return;
        // Focus history arrives with the first refresh after a shell restart.
        if (!root.originToplevel)
            root.originToplevel = WindowModel.mostRecent(root.allToplevels);
        var membershipChanged = root.syncSessionToplevels();
        if (!membershipChanged)
            root.captureSessionIpc();
        // A card takes the window's new shape, such as when closing a window
        // lets its neighbour grow. A refresh without a size keeps the old one.
        var ratios = null;
        for (var index = 0; index < root.sessionToplevels.length; index++) {
            var top = root.sessionToplevels[index];
            var size = WindowModel.ipcFor(top).size || [];
            if (!(Number(size[0]) > 0 && Number(size[1]) > 0))
                continue;
            var live = root.liveAspectRatioFor(top);
            var key = WindowModel.keyFor(top);
            var previous = root.sessionAspectRatios[key] || 0;
            if (!(previous > 0) || Math.abs(live - previous) / Math.max(live, previous) > 0.005) {
                ratios = ratios || Object.assign({}, root.sessionAspectRatios);
                ratios[key] = live;
            }
        }
        if (ratios)
            root.sessionAspectRatios = ratios;
        if (!membershipChanged)
            root.modelRevision++;
        root.clearUnlistedPreview();
        root.settleSessionOrder();
    }

    function clearUnlistedPreview() {
        var listed = root.filteredToplevels;
        if ((root.previewToplevel && listed.indexOf(root.previewToplevel) === -1)
                || (root.previewExitToplevel && listed.indexOf(root.previewExitToplevel) === -1))
            root.clearPreview();
    }

    function handleToplevelCollectionChanged() {
        if (!root.surfaceMounted && !root.openingPending)
            return;
        // While closing, avoid layout/refresh churn from newly opened windows
        // or workspace moves, and stop captures on destroyed windows without
        // mutating sessionToplevels (which would rebuild every surviving card
        // in the array-backed Repeater and discard their latched Glide paths).
        if (!root.opened && !root.openingPending) {
            var live = WindowModel.byWindow(root.allToplevels);
            var dead = null;
            for (var index = 0; index < root.sessionToplevels.length; index++) {
                var top = root.sessionToplevels[index];
                if ((!WindowModel.has(live, top) || WindowModel.waylandFor(top) === null)
                        && root.closingDeadToplevels.indexOf(top) === -1) {
                    dead = dead || root.closingDeadToplevels.slice();
                    dead.push(top);
                }
            }
            if (dead)
                root.closingDeadToplevels = dead;
            return;
        }
        var previous = root.filteredToplevels;
        var selected = root.selection;
        var membershipChanged = root.syncSessionToplevels();
        if (!membershipChanged && root.filterText.length > 0)
            root.modelRevision++;
        root.selectedToplevel = WindowModel.successorFor(previous, root.filteredToplevels, selected);
        root.clearUnlistedPreview();
    }

    function activate(top) {
        if (!top || root.workspaceSwipe)
            return;
        root.pendingWorkspace = null;
        root.pendingActivation = top;
        root.glideLandingTop = top;
        // A window on a special workspace comes to the workspace shown, or is
        // shown over it; the display keeps its workspace.
        var workspace = top.workspace;
        var special = !workspace || String(workspace.name || "").indexOf("special:") === 0;
        var ipc = WindowModel.ipcFor(top);
        var monitor = Hyprland.focusedMonitor;
        root.activationRestoreWorkspaceId = WindowModel.isMinimized(top) && monitor && monitor.activeWorkspace
            ? Number(monitor.activeWorkspace.id) : -1;
        var floating = ipc.floating === true;
        if (floating && root.activationRestoreWorkspaceId >= 1)
            root.setGlideLanding(String(root.activationRestoreWorkspaceId), monitor);
        else
            root.setGlideLanding(special ? "" : GlideMotion.workspaceKey(ipc.workspace), special ? null : workspace.monitor);
        var address = WindowModel.addressFor(top);
        if (address && root.minimizeUnselectedFloats && !floating)
            root.prepareActivationBeforeDismiss(address, root.activationRestoreWorkspaceId);
        // A raise alone cannot show a minimized window or put a float over a
        // fullscreen tile. Release the keyboard while the overview is still
        // in place and start closing once Hyprland has applied the activation.
        if (address && floating && root.surfaceMounted) {
            root.floatingActivationSequence++;
            root.awaitingFloatingActivation = true;
            floatingActivationTimeout.restart();
        }
        root.dismiss();
    }

    function raiseWindowCommand(address) {
        return "hl.dispatch(hl.dsp.window.alter_zorder({ mode = 'top', window = 'address:" + address + "' }))";
    }

    // Change the stacking under the overview before it exposes the desktop.
    // Leave focus to dispatchPendingActivation after the keyboard is released.
    function prepareActivationBeforeDismiss(address, restoreWorkspaceId) {
        var prepare = "local chosen = hl.get_window('address:" + address + "')"
            + "; if chosen and not chosen.floating then"
            + " local workspace = chosen.workspace and chosen.workspace.id"
            + "; if chosen.workspace and chosen.workspace.name == 'special:minimized' then workspace = " + restoreWorkspaceId + " end"
            + "; if workspace and workspace >= 1 then"
            + " local origin = 'omarchy-minimized-from-' .. workspace"
            + "; for _, other in ipairs(hl.get_workspace_windows(tostring(workspace))) do"
            + " if other.floating and not other.pinned and other.pid ~= chosen.pid"
            + " and not (other.class or ''):match('^[Xx]dg%-desktop%-portal') then"
            + " local window = 'address:' .. other.address"
            + "; for _, rawTag in ipairs(other.tags or {}) do"
            + " local tag = rawTag:gsub('%*$', '')"
            + "; if tag ~= origin and tag:match('^omarchy%-minimized%-from%-%d+$') then"
            + " hl.dispatch(hl.dsp.window.tag({ tag = '-' .. tag, window = window }))"
            + " end end"
            + "; hl.dispatch(hl.dsp.window.tag({ tag = '+' .. origin, window = window }))"
            + "; hl.dispatch(hl.dsp.window.move({ workspace = 'special:minimized', follow = false, window = window }))"
            + " end end end end";
        Hyprland.dispatch("(function() " + prepare + " end)");
    }

    // Any text as a Lua string, such as a workspace name, which can hold quotes.
    function luaString(text) {
        return "'" + String(text).replace(/[\\']/g, "\\$&").replace(/\n/g, "\\n").replace(/\r/g, "\\r") + "'";
    }

    // A connector name that is safe to put in a Lua string.
    function luaMonitorName(screenName) {
        var name = String(screenName || "");
        return /^[A-Za-z0-9_.-]+$/.test(name) ? name : "";
    }

    function stripWorkspacesForScreen(screenName) {
        return WorkspaceModel.withPlaceholders(root.allWorkspaces,
            root.minimumWorkspacesForScreen(screenName).concat(root.addedWorkspaces), screenName);
    }

    // The slots the strip always shows on a display, as placeholders.
    function minimumWorkspacesForScreen(screenName) {
        return WorkspaceModel.minimumPlaceholders(root.workspaceStripMinimum, root.blockForScreen(screenName),
            screenName, root.minimumWorkspaceCache);
    }

    // + adds an empty workspace to the strip and keeps the overview open.
    function addWorkspace(screenName) {
        var id = root.newWorkspaceIdForScreen(screenName);
        if (id > 0)
            root.addedWorkspaces = root.addedWorkspaces.concat([WorkspaceModel.placeholder(id, screenName)]);
    }

    function activeWorkspaceIdForScreen(screenName) {
        var monitor = root.monitorForScreen(screenName);
        return monitor && monitor.activeWorkspace ? Number(monitor.activeWorkspace.id) : 0;
    }

    function blockForScreen(screenName) {
        return WorkspaceModel.blockFor(root.workspaceBlocks, screenName, root.activeWorkspaceIdForScreen(screenName));
    }

    function newWorkspaceIdForScreen(screenName) {
        var ids = root.allWorkspaces.concat(root.addedWorkspaces, root.minimumWorkspacesForScreen(screenName))
            .map(function (workspace) { return Number(workspace.id); });
        return WorkspaceModel.newWorkspaceId(ids, root.blockForScreen(screenName));
    }

    // Closes the overview onto a workspace of a display.
    function switchToWorkspace(id, screenName) {
        if (!(id >= 1))
            return;
        root.pendingActivation = null;
        root.pendingWorkspace = { id: id, screen: String(screenName || "") };
        // An existing workspace shows on its own display; a new one opens on
        // the display asked for, or the focused one.
        var monitor = root.monitorForScreen(screenName) || Hyprland.focusedMonitor;
        for (var index = 0; index < root.allWorkspaces.length; index++) {
            var workspace = root.allWorkspaces[index];
            if (workspace && Number(workspace.id) === Number(id) && workspace.monitor)
                monitor = workspace.monitor;
        }
        root.setGlideLanding(String(id), monitor);
        root.dismiss();
    }

    // Number keys pick a slot of the display the strip shows, as Super+N does
    // on the focused one.
    function switchToSlot(slot) {
        var surface = root.keyboardSurface();
        var screenName = surface ? surface.stripScreenName : root.keyboardScreenName;
        root.switchToWorkspace(WorkspaceModel.slotId(root.blockForScreen(screenName), slot), screenName);
    }

    // Moves a window to a workspace of a display, or to a new one ("new"),
    // without following it. The overview stays open.
    function moveToWorkspace(top, target, screenName) {
        var id = target === "new" ? root.newWorkspaceIdForScreen(screenName) : Number(target);
        var address = WindowModel.addressFor(top);
        var workspace = top && top.workspace ? top.workspace : null;
        if (!address || !(id >= 1) || WindowModel.isPinned(top) || (workspace && Number(workspace.id) === id))
            return;
        var lua = "hl.dispatch(hl.dsp.window.move({ workspace = '" + id + "', follow = false, window = 'address:" + address + "' }))";
        // A workspace that does not exist yet opens on the window's display;
        // bring it to this one.
        var exists = root.allWorkspaces.some(function (existing) { return Number(existing.id) === id; });
        var monitor = root.luaMonitorName(screenName);
        var windowMonitor = top.monitor ? String(top.monitor.name || "") : "";
        if (!exists && monitor && windowMonitor !== monitor)
            lua += "; hl.dispatch(hl.dsp.workspace.move({ workspace = '" + id + "', monitor = '" + monitor + "' }))";
        root.captureStillsBefore(function () {
            Hyprland.dispatch("(function() " + lua + " end)");
            // Hyprland reports where the window now sits on the next refresh.
            movedWindowRefresh.restart();
        });
    }

    // Also restarted when the session's windows change.
    Timer {
        id: movedWindowRefresh
        interval: 100
        onTriggered: root.refreshHyprlandState()
    }

    FileView {
        id: workspaceBlocksFile
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/monitors/workspaces"
        watchChanges: true
        printErrors: false
        onLoaded: root.workspaceBlocks = text()
        onLoadFailed: root.workspaceBlocks = ""
        onFileChanged: Qt.callLater(workspaceBlocksFile.reload)
    }

    // Lua command that focuses a monitor (when needed) and switches it to a
    // numbered workspace. Shared by workspace-strip dismissal and in-overview
    // workspace swiping.
    function focusWorkspaceLua(workspaceId, screenName) {
        var monitor = root.luaMonitorName(screenName);
        var show = "hl.dispatch(hl.dsp.focus({ workspace = '" + Number(workspaceId) + "' }))";
        // A workspace that does not exist yet opens on the focused display.
        if (monitor)
            show = "local m = hl.get_monitor('" + monitor + "'); if m and not m.focused then "
                + "hl.dispatch(hl.dsp.focus({ monitor = '" + monitor + "' })) end; " + show;
        return "(function() " + show + " end)";
    }

    function dispatchWorkspaceSwipeSwitch(workspaceId, screenName) {
        Hyprland.dispatch(root.focusWorkspaceLua(workspaceId, screenName));
    }

    // Runs once a surface has lost the keyboard, or once the surfaces are gone
    // if none held it. When an exclusive-keyboard layer lets go, Hyprland
    // returns focus to the previous window, overriding any earlier request.
    function dispatchPendingActivation() {
        var workspace = root.pendingWorkspace;
        root.pendingWorkspace = null;
        if (workspace) {
            root.pendingActivation = null;
            Hyprland.dispatch(root.focusWorkspaceLua(workspace.id, workspace.screen));
            return;
        }
        var top = root.pendingActivation;
        var address = WindowModel.addressFor(top);
        root.pendingActivation = null;
        if (!address)
            return;
        var target = "window = 'address:" + address + "'";
        // Focus alone does not raise a floating window in Hyprland, so on a
        // floating workspace the chosen window would stay behind the ones
        // covering it. Raise it as well, as Omarchy's Alt+Tab and the dock do.
        var raise = root.raiseWindowCommand(address);
        // Hyprland keeps a hidden stacking state on a workspace with a
        // maximized or fullscreen window W:
        //   W on top      the usual state once W is maximized or fullscreen
        //   W covered     a floating window was focused meanwhile and is now
        //                 drawn above W; raising W does not undo this
        //   W on top      again whenever W's state is set afresh
        // Picking another window should leave W covered, so that window shows.
        // Picking W must put W back on top, so its state is unset and set
        // again, in one call so it keeps its size. That runs only when a
        // floating, non-fullscreen window shares W's workspace, the only kind
        // that can cover it, so a lone or tiled-only W is never resized.
        raise += "; local w = hl.get_window('address:" + address + "')"
            + "; if w and (w.fullscreen == 1 or w.fullscreen == 2) and w.workspace then"
            + " local covered = false"
            + " for _, other in ipairs(hl.get_workspace_windows(tostring(w.workspace.id))) do"
            + " if other.address ~= w.address and other.floating and (other.fullscreen or 0) == 0 then covered = true end"
            + " end"
            + " if covered then"
            + " local mode = w.fullscreen == 1 and 'maximized' or 'fullscreen'"
            + "; hl.dispatch(hl.dsp.window.fullscreen({ mode = mode, action = 'unset', window = w }))"
            + "; hl.dispatch(hl.dsp.window.fullscreen({ mode = mode, action = 'set', window = w }))"
            + " end end";
        var focus = "hl.dispatch(hl.dsp.focus({ " + target + " })); " + raise;
        // A window off every display comes back to the middle of its own, so
        // focusing it shows it. Hyprland's own state decides, as Exposé's copy
        // can be out of date, and a window restored from the dock below has
        // moved by then. Display sizes are before scaling and turning, as in
        // WindowModel.monitorRect.
        focus ="local stray = hl.get_window('address:" + address + "')"
            + "; if stray and stray.at and stray.size then"
            + " local shown = false"
            + " for _, m in ipairs(hl.get_monitors()) do"
            + " local turned = (m.transform or 0) % 2 == 1"
            + "; local scale = (m.scale and m.scale > 0) and m.scale or 1"
            + "; local mw = (turned and m.height or m.width) / scale"
            + "; local mh = (turned and m.width or m.height) / scale"
            + "; if stray.at.x < m.x + mw and m.x < stray.at.x + stray.size.x"
            + " and stray.at.y < m.y + mh and m.y < stray.at.y + stray.size.y then shown = true end"
            + " end"
            + " if not shown then hl.dispatch(hl.dsp.window.center({ " + target + " })) end"
            + " end; " + focus;
        // A window minimized to the dock comes back to the workspace in front
        // of the user, on top and without animating in, as the dock restores it.
        var workspaceId = root.activationRestoreWorkspaceId;
        if (WindowModel.isMinimized(top) && workspaceId >= 1) {
            focus = "hl.dispatch(hl.dsp.window.set_prop({ prop = 'no_anim', value = '1', " + target + " })); "
                + "hl.dispatch(hl.dsp.window.move({ workspace = '" + workspaceId + "', follow = false, " + target + " })); "
                + focus;
            restoredAnimationTimer.targets.push(target);
            restoredAnimationTimer.restart();
        }
        if (!root.moveCursorToWindow)
            focus = "local p = hl.get_cursor_pos(); " + focus
                + "; hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y }))";
        if (root.awaitingFloatingActivation)
            focus += "; hl.dispatch(hl.dsp.event('expose.window-overview:activation-ready:" + root.floatingActivationSequence + "'))";
        Hyprland.dispatch("(function() " + focus + " end)");
    }

    // Keep every restore target when rapid activations restart the delay.
    Timer {
        id: restoredAnimationTimer
        property var targets: []
        interval: 400
        onTriggered: {
            for (var index = 0; index < targets.length; index++)
                Hyprland.dispatch("hl.dsp.window.set_prop({ prop = 'no_anim', value = 'unset', " + targets[index] + " })");
            targets = [];
        }
    }

    // Windows the overview asked to close. Their captures stop first:
    // Hyprland drops the shell's whole Wayland connection when it is asked to
    // capture a window that has just been destroyed.
    property var closingToplevels: []
    // Windows destroyed while the overview is closing. Stopping their captures
    // and hiding only their cards avoids rebuilding surviving cards mid-flight.
    property var closingDeadToplevels: []

    // Where a window is on screen, local to `screenName` (any display when
    // empty), or null when it is not on screen.
    function glideStartRectFor(top, screenName) {
        var ipc = WindowModel.ipcFor(top);
        // The restore command has run, but the compositor model can still
        // describe the chosen float as minimized when Glide latches its path.
        if (top === root.glideLandingTop && ipc.floating === true && root.activationRestoreWorkspaceId >= 1
                && ipc.workspace && ipc.workspace.name === WindowModel.MINIMIZED_WORKSPACE)
            ipc = Object.assign({}, ipc, { workspace: { id: root.activationRestoreWorkspaceId } });
        // Glide latches its landing rectangles before the compositor model
        // reports the moves. Let those cards fade in place as minimized cards.
        if (root.minimizeUnselectedFloats && root.glideLandingTop
                && WindowModel.willMinimizeForTiledActivation(ipc, WindowModel.ipcFor(root.glideLandingTop),
                    root.activationRestoreWorkspaceId))
            return null;
        var monitors = Hyprland.monitors ? Hyprland.monitors.values : [];
        for (var index = 0; index < monitors.length; index++) {
            var monitor = monitors[index];
            if (!monitor || (screenName && monitor.name !== screenName))
                continue;
            var rect = GlideMotion.startRect(ipc, monitor.lastIpcObject, root.glideLandingWorkspaces[monitor.name]);
            if (rect)
                return rect;
        }
        return null;
    }

    // Hyprland before 0.57 crashes on a window capture requested while no
    // display is connected, as when a KVM switches away from the only one.
    // Captures let go of their windows until a display is back. The headless
    // FALLBACK output Hyprland adds meanwhile does not count: windows stay
    // off it.
    readonly property bool hasMonitors: Hyprland.monitors
        ? Hyprland.monitors.values.some(function (monitor) { return monitor.name !== "FALLBACK"; })
        : false

    function captureSourceFor(top) {
        if (!root.hasMonitors
                || root.closingToplevels.indexOf(top) !== -1
                || root.closingDeadToplevels.indexOf(top) !== -1)
            return null;
        return WindowModel.waylandFor(top);
    }

    // Hyprland ends the capture of a window that moves to another workspace or
    // gets another size, and the next takes a moment to start. A still of each
    // visible capture, taken just before a move or close, stands in until live
    // capture returns: { result, area } entries keyed by WindowModel.keyFor.
    property var stills: ({})
    property int stillSession: 0
    signal stillsNeeded(var batch)

    // The shared beat every WindowCapture checks its window for motion on. It
    // rests while the overview animates: every capture is live then, and a grab
    // could cost the animation a frame. Idle windows are sampled every fourth
    // beat. Hyprland ends a capture session after 500 ms without a frame, and
    // announces each end and start, so that must stay well below 500 ms.
    readonly property bool previewsAnimating: !root.motionSettled || root.workspaceSwipe !== null
    property int liveCaptures: 0
    signal previewBeat(int beat)
    // Set by a capture that asked for a frame on this beat; every display then
    // draws once, since a capture is answered when its window's display commits
    // and a window on a hidden workspace never causes that itself.
    property bool captureAsked: false
    signal captureDrawNeeded()
    Timer {
        property int beat: 0
        interval: 100
        repeat: true
        running: root.livePreviews && root.opened && root.surfaceMounted && !root.previewsAnimating
        onTriggered: {
            root.captureAsked = false;
            root.previewBeat(++beat);
            if (root.captureAsked)
                root.captureDrawNeeded();
        }
    }

    function clearStills() {
        root.stillSession++;
        stillsExpiry.stop();
        if (Object.keys(root.stills).length > 0)
            root.stills = {};
    }

    function clearStill(key) {
        if (!key || !Object.prototype.hasOwnProperty.call(root.stills, key))
            return;
        var next = Object.assign({}, root.stills);
        delete next[key];
        root.stills = next;
        if (Object.keys(next).length === 0)
            stillsExpiry.stop();
    }

    function recordStill(batch, key, result, area) {
        if (!batch || batch.finished)
            return;
        if (result && result.url && String(result.url).length > 0
                && batch.session === root.stillSession && root.opened && root.surfaceMounted) {
            var previous = batch.entries[key];
            if (!previous || area >= previous.area) {
                batch.entries[key] = { result: result, area: area };
                batch.hasEntries = true;
            }
        }
        batch.pending = Math.max(0, batch.pending - 1);
        if (batch.pending === 0)
            root.finishStillBatch(batch);
    }

    function finishStillBatch(batch) {
        if (!batch || batch.finished)
            return;
        batch.finished = true;
        stillBatchTimeout.batches = stillBatchTimeout.batches.filter(function (entry) { return !entry.finished; });
        if (stillBatchTimeout.batches.length === 0)
            stillBatchTimeout.stop();
        if (batch.hasEntries && batch.session === root.stillSession && root.opened && root.surfaceMounted) {
            var now = Date.now();
            var expiresAt = now + stillsExpiry.lifetime;
            var next = Object.assign({}, root.stills);
            var keys = Object.keys(batch.entries);
            for (var index = 0; index < keys.length; index++) {
                var key = keys[index];
                var entry = batch.entries[key];
                next[key] = { result: entry.result, area: entry.area, expiresAt: expiresAt };
            }
            root.stills = next;
            stillsExpiry.schedule(now);
        }
        if (typeof batch.action === "function")
            batch.action();
    }

    function captureStillsBefore(action, skipKey) {
        var batch = {
            session: root.stillSession,
            skipKey: skipKey || "",
            pending: 0,
            finished: false,
            hasEntries: false,
            entries: {},
            deadline: 0,
            action: action
        };
        if (root.opened && root.surfaceMounted)
            root.stillsNeeded(batch);
        if (batch.pending <= 0) {
            action();
            return;
        }
        batch.deadline = Date.now() + 80;
        stillBatchTimeout.batches.push(batch);
        if (!stillBatchTimeout.running) {
            stillBatchTimeout.interval = 80;
            stillBatchTimeout.start();
        }
    }

    // Bounded wait so a stalled grab never delays a window move or close.
    Timer {
        id: stillBatchTimeout
        property var batches: []
        interval: 80
        onTriggered: {
            var now = Date.now();
            var snapshot = stillBatchTimeout.batches.slice();
            for (var index = 0; index < snapshot.length; index++) {
                var batch = snapshot[index];
                if (!batch.finished && batch.deadline <= now)
                    root.finishStillBatch(batch);
            }
            stillBatchTimeout.batches = stillBatchTimeout.batches.filter(function (entry) { return !entry.finished; });
            var nextDelay = 0;
            for (var i = 0; i < stillBatchTimeout.batches.length; i++) {
                var left = Math.max(1, stillBatchTimeout.batches[i].deadline - now);
                if (nextDelay === 0 || left < nextDelay)
                    nextDelay = left;
            }
            if (nextDelay > 0) {
                stillBatchTimeout.interval = nextDelay;
                stillBatchTimeout.restart();
            }
        }
    }

    // Drop unused stills whose captures never went away, so they do not stay
    // resident or mask a later unrelated capture loss.
    Timer {
        id: stillsExpiry
        property int lifetime: 5000
        interval: lifetime
        function schedule(now) {
            var keys = Object.keys(root.stills);
            var earliest = 0;
            for (var index = 0; index < keys.length; index++) {
                var expiry = root.stills[keys[index]].expiresAt || 0;
                if (earliest === 0 || expiry < earliest)
                    earliest = expiry;
            }
            if (earliest === 0) {
                stillsExpiry.stop();
                return;
            }
            stillsExpiry.interval = Math.max(1, earliest - now);
            stillsExpiry.restart();
        }
        onTriggered: {
            var now = Date.now();
            var keys = Object.keys(root.stills);
            var next = {};
            var removed = false;
            for (var index = 0; index < keys.length; index++) {
                var key = keys[index];
                var entry = root.stills[key];
                if (entry.expiresAt && entry.expiresAt > now)
                    next[key] = entry;
                else
                    removed = true;
            }
            if (removed)
                root.stills = next;
            stillsExpiry.schedule(now);
        }
    }

    function requestClose(top) {
        if (root.workspaceSwipe)
            return;
        var wayland = WindowModel.waylandFor(top);
        if (!wayland || typeof wayland.close !== "function")
            return;
        root.animationReplay = null;
        var closedKey = WindowModel.keyFor(top);
        root.captureStillsBefore(function () {
            root.closingToplevels = root.closingToplevels.concat([top]);
            closingRelease.restart();
            root.clearStill(closedKey);
            // Sent after the captures have let go of the window.
            Qt.callLater(function () { wayland.close(); });
        }, closedKey);
    }

    // A window that is still open, such as one asking to save first, gets its
    // capture back.
    Timer {
        id: closingRelease
        interval: 2000
        onTriggered: root.closingToplevels = []
    }

    function listedToplevels() {
        var result = [];
        for (var index = 0; index < root.allToplevels.length; index++) {
            var top = root.allToplevels[index];
            if (WindowModel.isEligible(top) && (root.specialWorkspaces || !WindowModel.isOnSpecialWorkspace(top)))
                result.push(top);
        }
        return result;
    }

    function resetSessionToplevels() {
        var open = WindowModel.byWindow(root.allToplevels);
        root.customOrder = root.customOrder.filter(function (top) { return WindowModel.has(open, top); });
        root.sessionToplevels = WindowOrder.arrange(root.listedToplevels(), root.customOrder);
        root.captureSessionAspectRatios();
        root.captureSessionIpc();
        root.modelRevision++;
        sessionOrderSettle.restart();
    }

    // Window positions arrive with the refresh an opening asks for, just after
    // the grid is first arranged. Until then the order may follow where the
    // windows were at the previous refresh, so it is arranged again as they
    // arrive; after that it holds still while the overview is open.
    Timer {
        id: sessionOrderSettle
        interval: 300
    }

    function settleSessionOrder() {
        if (sessionOrderSettle.running)
            root.setSessionOrder(WindowOrder.arrange(root.sessionToplevels, root.customOrder));
    }

    // Puts the session's windows in a new order. Their shapes are kept by
    // window, so they move with them.
    function setSessionOrder(next) {
        if (root.toplevelListsEqual(next, root.sessionToplevels))
            return;
        root.sessionToplevels = next;
        root.modelRevision++;
    }

    // Dropping a card on another moves its window to that window's place.
    function reorderWindow(dragged, target) {
        if (!root.reorderWindows)
            return;
        var next = WindowOrder.moved(root.sessionToplevels, dragged, target);
        if (next === root.sessionToplevels)
            return;
        sessionOrderSettle.stop();
        root.setSessionOrder(next);
        root.customOrder = next.slice();
    }

    function syncSessionToplevels() {
        if (!root.surfaceMounted && !root.openingPending)
            return false;
        var current = root.listedToplevels();
        var listed = WindowModel.byWindow(current);
        var next = root.sessionToplevels.filter(function (top) { return WindowModel.has(listed, top); });
        var kept = WindowModel.byWindow(next);
        next = next.concat(WindowOrder.desktopOrder(current.filter(function (top) { return !WindowModel.has(kept, top); })));
        if (root.toplevelListsEqual(next, root.sessionToplevels))
            return false;

        var shapes = root.sessionAspectRatios;
        root.sessionToplevels = next;
        root.sessionAspectRatios = WindowModel.byWindow(next, function (top) {
            return shapes[WindowModel.keyFor(top)] || root.liveAspectRatioFor(top);
        });
        root.captureSessionIpc();
        root.modelRevision++;
        // A window opening or closing retiles its neighbours, and Hyprland
        // reports their new sizes on the next refresh.
        movedWindowRefresh.restart();
        return true;
    }

    function captureSessionAspectRatios() {
        root.sessionAspectRatios = WindowModel.byWindow(root.sessionToplevels, function (top) { return root.liveAspectRatioFor(top); });
    }

    // Every window's, not only the listed ones': the strip draws windows the
    // grid leaves out, such as one still waiting for its Wayland handle.
    function captureSessionIpc() {
        root.sessionIpc = WindowModel.byWindow(root.allToplevels, function (top) { return WindowModel.ipcFor(top); });
    }

    function formatWorkspaceLabel(name) {
        if (String(name) === WindowModel.MINIMIZED_WORKSPACE)
            return root.strings.t("window.minimized");
        return WindowModel.formatWorkspaceLabel(name, root.workspaceLabelStyle);
    }

    function workspaceName(top) {
        return root.formatWorkspaceLabel(WindowModel.workspaceName(top));
    }

    function workspaceLabel(top) {
        return root.strings.t("workspace.named").arg(root.workspaceName(top));
    }

    function monitorForScreen(screenName) {
        var wanted = String(screenName || "");
        var monitors = Hyprland.monitors ? Hyprland.monitors.values : [];
        for (var index = 0; index < monitors.length; index++) {
            var monitor = monitors[index];
            if (monitor && monitor.name === wanted)
                return monitor;
        }
        return null;
    }

    function workspaceForScreen(screenName) {
        if (DisplayModel.usesOwnWindows(root.multiMonitorMode)) {
            var monitor = root.monitorForScreen(screenName);
            if (monitor && monitor.activeWorkspace)
                return monitor.activeWorkspace;
        }
        return Hyprland.focusedWorkspace || null;
    }

    function activeWorkspaceLabelForScreen(screenName) {
        var workspace = root.workspaceForScreen(screenName);
        if (!workspace)
            return "—";
        return root.formatWorkspaceLabel(String(workspace.name || workspace.id || "—"));
    }

    function workspaceScopeLabelForScreen(screenName) {
        return root.workspaceScope === "current"
            ? root.strings.t("workspace.named").arg(root.activeWorkspaceLabelForScreen(screenName))
            : root.strings.t("overview.scope.all");
    }

    function isOnScreen(top, screenName) {
        return WindowModel.isOnScreen(top, screenName, DisplayModel.usesOwnWindows(root.multiMonitorMode));
    }

    function toplevelsOnScreen(screenName) {
        var key = String(screenName || "");
        if (root.closingCardToplevels)
            return root.closingCardToplevels[key] || [];
        var result = [];
        var source = root.surfaceMounted || root.openingPending ? root.sessionToplevels : root.allToplevels;
        for (var index = 0; index < source.length; index++) {
            var top = source[index];
            if (top && root.isOnScreen(top, key))
                result.push(top);
        }
        return result;
    }

    function toplevelsForScreen(screenName, workspaceOverride) {
        var key = String(screenName || "");
        if (!workspaceOverride && root.closingScreenToplevels)
            return root.closingScreenToplevels[key] || [];
        var needle = root.filterText.toLowerCase();
        var currentWorkspace = workspaceOverride
            || (root.closingWorkspaces && root.closingWorkspaces[key])
            || root.workspaceForScreen(key);
        var candidates = root.toplevelsOnScreen(key);
        var result = [];
        for (var index = 0; index < candidates.length; index++) {
            var top = candidates[index];
            // Read as of the last update, and only what the filter needs.
            var ipc = root.sessionIpc[WindowModel.keyFor(top)];
            if ((workspaceOverride || root.workspaceScope === "current")
                    && !WindowModel.isOnWorkspace(top, currentWorkspace, ipc))
                continue;
            if (root.overviewMode === "app-windows" && !WindowModel.matchesApp(top, root.appKeys, ipc))
                continue;
            if (!needle || WindowModel.searchTextFor(top, ipc).indexOf(needle) !== -1)
                result.push(top);
        }
        return result;
    }

    // Whether two lists hold the same windows, in any order. A card's place
    // comes from its slot, so a new order alone needs no new cards.
    function sameToplevels(left, right) {
        if (left.length !== right.length)
            return false;
        var listed = WindowModel.byWindow(right);
        return left.every(function (top) { return WindowModel.has(listed, top); });
    }

    function toplevelListsEqual(left, right) {
        if (left.length !== right.length)
            return false;
        for (var index = 0; index < left.length; index++)
            if (left[index] !== right[index])
                return false;
        return true;
    }

    function liveAspectRatioFor(top) {
        return WindowModel.aspectRatioFor(top);
    }

    function aspectRatioFor(top) {
        var ratio = root.surfaceMounted ? root.sessionAspectRatios[WindowModel.keyFor(top)] : 0;
        return ratio > 0 ? ratio : root.liveAspectRatioFor(top);
    }

    function previewRectFor(top, sourceRect, bounds, padding, footerHeight) {
        return GridLayout.previewRect(root.aspectRatioFor(top), root.previewPlacement === "centered",
            sourceRect, bounds, padding, footerHeight);
    }

    // Steps to the nearest card in a direction, across every mounted grid.
    function moveDirectional(dx, dy, slowMotion) {
        root.cancelWorkspaceSwipe();
        root.animationReplay = null;
        var rects = [];
        var tops = [];
        var surfaces = surfaceInstances.instances;
        for (var index = 0; index < surfaces.length; index++) {
            if (!surfaces[index] || !surfaces[index].hasGrid)
                continue;
            rects = rects.concat(surfaces[index].navigationRects());
            tops = tops.concat(surfaces[index].screenToplevels);
        }
        var bestIndex = GridLayout.neighbourIndex(rects, tops.indexOf(root.selection), dx, dy);
        if (bestIndex < 0)
            return;

        var previousPreview = root.previewToplevel;
        var next = tops[bestIndex];
        root.selectedToplevel = next;
        if (previousPreview) {
            root.previewSlowMotion = false;
            root.previewNavigationSlowMotion = slowMotion === true;
            previewExitTimer.stop();
            root.previewExitToplevel = previousPreview;
            root.previewToplevel = next;
            previewExitTimer.restart();
        }
    }

    function togglePreview(slowMotion) {
        root.cancelWorkspaceSwipe();
        root.animationReplay = null;
        root.previewNavigationSlowMotion = false;
        root.previewSlowMotion = slowMotion === true;
        if (root.previewToplevel) {
            root.previewExitToplevel = root.previewToplevel;
            root.previewToplevel = null;
            previewExitTimer.restart();
            return;
        }
        previewExitTimer.stop();
        root.previewExitToplevel = null;
        var target = root.hoveredToplevel || root.selection;
        if (target && root.filteredToplevels.indexOf(target) !== -1) {
            root.selectedToplevel = target;
            root.previewToplevel = target;
        }
    }

    function desktopEntriesIndex() {
        var revision = root.desktopEntriesRevision;
        if (!root.desktopEntryCache.index) {
            var entries = DesktopEntries.applications ? DesktopEntries.applications.values : [];
            root.desktopEntryCache.index = IconResolver.buildIndex(entries);
        }
        return root.desktopEntryCache.index;
    }

    // The app's name from its desktop entry, else its app id.
    function appNameFor(top) {
        var identity = IconResolver.identityFor(top);
        var entry = IconResolver.findInIndex(root.desktopEntriesIndex(), identity.candidates);
        return String((entry && entry.name) || WindowModel.appIdFor(top) || root.strings.t("window.appFallback"));
    }

    // Each app's name from one of its windows, else from the desktop entry
    // its app key names, else the key itself.
    function appNamesFor(keys) {
        var index = root.desktopEntriesIndex();
        return keys.map(function (key) {
            for (var topIndex = 0; topIndex < root.allToplevels.length; topIndex++)
                if (WindowModel.matchesApp(root.allToplevels[topIndex], [key]))
                    return root.appNameFor(root.allToplevels[topIndex]);
            var entry = IconResolver.findInIndex(index, [key]);
            return String((entry && entry.name) || key);
        }).join(", ");
    }

    function iconFor(top) {
        var identity = IconResolver.identityFor(top);
        if (Object.prototype.hasOwnProperty.call(root.iconCache, identity.key))
            return root.iconCache[identity.key];
        var entry = IconResolver.findInIndex(root.desktopEntriesIndex(), identity.candidates);
        var iconName = entry
            ? String(entry.icon || "application-x-executable")
            : String(identity.candidates[0] || "application-x-executable");
        var appLibrary = root.shell && root.shell.appLibrary ? root.shell.appLibrary : null;
        var result = themedIcons.source(iconName);
        if (!result && appLibrary && typeof appLibrary.iconSource === "function")
            result = String(appLibrary.iconSource(iconName) || "");
        if (!result)
            result = Quickshell.iconPath(iconName, true);
        // Drop identities no open window has, so closed or renamed windows do
        // not pile up: after each miss the cache holds only open windows.
        var live = {};
        for (var index = 0; index < root.allToplevels.length; index++)
            live[IconResolver.identityFor(root.allToplevels[index]).key] = true;
        for (var key in root.iconCache)
            if (!live[key])
                delete root.iconCache[key];
        root.iconCache[identity.key] = result;
        return result;
    }

    function handleKey(event) {
        if (root.settingsOpen) {
            if (event.key === Qt.Key_Escape) {
                if (root.footerHideConfirmationOpen)
                    root.closeFooterHideConfirmation();
                else
                    root.closeSettings();
                event.accepted = true;
            } else {
                event.accepted = false;
            }
            return;
        }
        if (event.key === Qt.Key_Escape) {
            if (root.draggedToplevel)
                root.draggedToplevel = null;
            else if (root.previewToplevel || root.previewExitToplevel)
                root.clearPreview();
            else
                root.dismiss();
        } else if (event.key === Qt.Key_Space || event.text === " ") {
            if (!event.isAutoRepeat)
                root.togglePreview(Boolean(event.modifiers & Qt.ShiftModifier));
        }
        else if (event.key === Qt.Key_Tab
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            if (!event.isAutoRepeat)
                root.toggleWorkspaceScope();
        }
        else if (event.key === Qt.Key_Left)
            root.moveDirectional(-1, 0, Boolean(event.modifiers & Qt.ShiftModifier));
        else if (event.key === Qt.Key_Right)
            root.moveDirectional(1, 0, Boolean(event.modifiers & Qt.ShiftModifier));
        else if (event.key === Qt.Key_Up)
            root.moveDirectional(0, -1, Boolean(event.modifiers & Qt.ShiftModifier));
        else if (event.key === Qt.Key_Down)
            root.moveDirectional(0, 1, Boolean(event.modifiers & Qt.ShiftModifier));
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            root.activate(root.selection);
        else if (event.key === Qt.Key_Q
                && Boolean(event.modifiers & Qt.ShiftModifier)
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            if (!event.isAutoRepeat)
                root.requestClose(root.selection);
        }
        // With the workspace strip, the number row switches workspace until a
        // filter is typed, so digits can still narrow a filter.
        else if (root.workspaceStrip && !root.filterText
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                && WorkspaceModel.slotForKey(event.key, event.nativeScanCode) > 0) {
            if (!event.isAutoRepeat)
                root.switchToSlot(WorkspaceModel.slotForKey(event.key, event.nativeScanCode));
        }
        else if (Util.editsFilter(event, root.filterText))
            root.setFilter(Util.editedFilter(event, root.filterText));
        else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && !(event.modifiers & (Qt.AltModifier | Qt.MetaModifier)))
            root.setFilter(root.filterText + event.text);
        else
            return;
        event.accepted = true;
    }

    Connections {
        target: Hyprland.toplevels
        function onValuesChanged() { root.handleToplevelCollectionChanged(); }
    }

    Instantiator {
        model: Hyprland.toplevels

        delegate: Connections {
            required property var modelData
            target: modelData
            // Many windows can move at once, such as when a display is
            // unplugged; the grid follows once.
            function onWorkspaceChanged() { Qt.callLater(root.handleDisplayStateChanged); }
            function onMonitorChanged() { Qt.callLater(root.handleDisplayStateChanged); }
            function onLastIpcObjectChanged() { root.handleToplevelMetadataChanged(); }
            function onWaylandHandleChanged() { root.handleToplevelCollectionChanged(); }
        }
    }

    Instantiator {
        model: Hyprland.monitors

        delegate: Connections {
            required property var modelData
            target: modelData
            function onActiveWorkspaceChanged() { root.handleDisplayStateChanged(); }
        }
    }

    // Hyprland moves windows as displays come and go, and reports where only
    // on a refresh. A window back on a display then gets its preview again.
    Connections {
        target: Hyprland.monitors
        function onValuesChanged() {
            if (root.workspaceSwipe && !root.monitorForScreen(root.workspaceSwipe.monitorScreen))
                root.cancelWorkspaceSwipe();
            if (root.opened || root.openingPending)
                movedWindowRefresh.restart();
        }
    }

    // In-place desktop entry edits emit applicationsChanged on the singleton
    // without changing the model's values list; listen to both signals.
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() { root.invalidateDesktopEntries(); }
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { root.invalidateDesktopEntries(); }
    }

    Connections {
        target: root.shell && root.shell.appLibrary ? root.shell.appLibrary : null
        function onIconIndexChanged() { root.iconCache = {}; }
    }

    function warmIconCache() {
        if (root.surfaceMounted || root.openingPending)
            return;
        root.desktopEntriesIndex();
        var toplevels = root.allToplevels;
        for (var index = 0; index < toplevels.length; index++) {
            var top = toplevels[index];
            if (top && WindowModel.isEligible(top))
                root.iconFor(top);
        }
    }

    ThemedIcons {
        id: themedIcons
        onRevisionChanged: {
            root.iconCache = {};
            Qt.callLater(root.warmIconCache);
        }
    }

    Timer {
        id: previewExitTimer
        interval: root.previewAnimationDuration
        onTriggered: {
            root.previewExitToplevel = null;
            root.previewNavigationSlowMotion = false;
            if (!root.previewToplevel)
                root.previewSlowMotion = false;
        }
    }

    function stopGlideGate() {
        glideGate.stop();
        root.glideGateActive = false;
    }

    function checkGlideGate() {
        if (root.glideGateActive && root.surfacesConfigured && root.glideCapturesWaiting <= 0)
            root.animateMotionTo(1);
    }

    FrameAnimation {
        id: glideGate
        onTriggered: {
            if ((root.surfacesConfigured && root.glideCapturesWaiting <= 0) || glideGate.elapsedTime > 0.3)
                root.animateMotionTo(1);
        }
    }

    NumberAnimation {
        id: overviewMotionAnimation
        target: root
        property: "motionProgress"
        onFinished: root.completeMotion()
    }

    WallpaperSource {
        id: wallpaperSource
        active: (root.wallpaperBackdrop || root.workspaceStrip) && (root.openingPending || root.surfaceMounted)
        retained: root.wallpaperBackdrop || root.workspaceStrip
    }

    Timer {
        id: backgroundBlurUpdate
        interval: 16
        onTriggered: {
            // A restore in flight must see its close acknowledged first; a
            // reopen then writes the latest value (see the session's reader).
            if (!backgroundBlurSession.running || root.backgroundBlurReleasePhase === 1)
                return;
            var requested = root.requestedBackgroundBlur();
            if (requested === root.lastRequestedBlur)
                return;
            root.lastRequestedBlur = requested;
            root.writeBackgroundBlur(requested);
        }
    }

    Timer {
        id: hotCornerRearm
        interval: 100
        onTriggered: {
            // Hiding the closed corner under the overview reports an exit
            // even though the pointer never moved. Arming then would let the
            // first motion out of the corner dismiss the overview again.
            if (root.overviewPointerGrab && !root.overviewPointerSeen())
                return;
            if (!root.hotCornerHovered())
                root.hotCornerArmed = true;
        }
    }

    Process {
        id: backgroundBlurSession
        command: [root.pluginDir + "/background-blur-session", "--resident"]
        stdinEnabled: true
        onStarted: {
            root.backgroundBlurStopping = false;
            root.backgroundBlurReady = true;
            if (root.backgroundBlurPendingCommand) {
                var command = root.backgroundBlurPendingCommand;
                root.backgroundBlurPendingCommand = "";
                backgroundBlurSession.write(command);
            }
        }
        stdout: SplitParser {
            onRead: function (line) {
                if (root.backgroundBlurStopping)
                    return;
                var parts = String(line).trim().split(/\s+/);
                if (parts.length < 2)
                    return;
                var kind = parts[0];
                var seq = Number(parts[1]);
                if (!isFinite(seq) || seq !== root.backgroundBlurSeq)
                    return;
                if (kind === "err") {
                    root.backgroundBlurActive = false;
                    if (root.backgroundBlurReleasePhase > 0) {
                        root.backgroundBlurReleasePhase = 0;
                        root.stopBackgroundBlurSession();
                        if (root.surfaceMounted) {
                            root.surfaceMounted = false;
                            root.closingWorkspaces = null;
                            root.closingCardToplevels = null;
                            root.closingScreenToplevels = null;
                            root.closingDeadToplevels = [];
                            root.backgroundBlurPrimed = false;
                            root.clearOverviewScreen();
                        }
                        if (root.openingPending) {
                            root.backgroundBlurFailed = true;
                            root.prepareOpenSurface();
                        } else {
                            root.finishDismiss();
                        }
                        return;
                    }
                    root.backgroundBlurFailed = true;
                    root.prepareOpenSurface();
                    return;
                }
                if (kind === "closed") {
                    root.backgroundBlurActive = false;
                    if (root.backgroundBlurReleasePhase === 1) {
                        root.backgroundBlurReleasePhase = 0;
                        if (root.openingPending)
                            root.requestBackgroundBlurOpen();
                        else
                            root.releaseBlurredSurface();
                    } else {
                        root.syncBackgroundBlurResident();
                    }
                    return;
                }
                if (kind === "ok") {
                    var applied = parts.length > 2 ? Number(parts[2]) : 0;
                    if (isFinite(applied) && applied === 0)
                        root.backgroundBlurActive = false;
                    if (root.openingPending) {
                        root.backgroundBlurReleasePhase = 0;
                        root.backgroundBlurPrimed = true;
                        root.prepareOpenSurface();
                    }
                }
            }
        }
        onExited: function (exitCode, exitStatus) { // qmllint disable signal-handler-parameters
            var wasStopping = root.backgroundBlurStopping;
            var pending = root.backgroundBlurPendingCommand;
            var pendingBlur = root.lastRequestedBlur;
            root.backgroundBlurStopping = false;
            root.backgroundBlurReady = false;
            root.backgroundBlurPendingCommand = "";
            root.backgroundBlurActive = false;
            root.backgroundBlurPrimed = false;
            root.lastRequestedBlur = -1;
            if (wasStopping && (pending || root.backgroundBlurDesired)) {
                if (pending) {
                    root.backgroundBlurPendingCommand = pending;
                    root.lastRequestedBlur = pendingBlur;
                    if (pending.indexOf("open ") === 0 || pending.indexOf("set ") === 0)
                        root.backgroundBlurActive = true;
                }
                backgroundBlurSession.running = true;
                return;
            }
            if (root.backgroundBlurReleasePhase > 0) {
                root.backgroundBlurReleasePhase = 0;
                if (root.surfaceMounted) {
                    root.surfaceMounted = false;
                    root.clearOverviewScreen();
                }
                if (!root.surfaceMounted && !root.openingPending)
                    root.finishDismiss();
            }
            if (root.openingPending) {
                root.backgroundBlurFailed = true;
                root.prepareOpenSurface();
            }
        }
    }

    Process {
        id: workspaceGestureProbe
        property bool queued: false
        property string detected: "none"
        // Detect whether Hyprland has the updated hook, an older workspace-gesture
        // helper loaded from any config path (via live Lua registry callbacks),
        // or no workspace-gesture helper at all.
        readonly property string legacyRegistryLua:
            "assert(type(debug) == 'table' and type(debug.getregistry) == 'function'); "
            + "local reg = debug.getregistry(); "
            + "local seen = { [_G] = true }; "
            + "if type(package) == 'table' then "
            + "  seen[package] = true; "
            + "  if type(package.loaded) == 'table' then seen[package.loaded] = true end; "
            + "  if type(package.preload) == 'table' then seen[package.preload] = true end; "
            + "end; "
            + "if type(reg._LOADED) == 'table' then seen[reg._LOADED] = true end; "
            + "if type(reg._PRELOAD) == 'table' then seen[reg._PRELOAD] = true end; "
            + "local count, found = 0, false; "
            + "local function has_ns(fn) "
            + "  if type(debug.getupvalue) ~= 'function' then return false end; "
            + "  local i = 1; "
            + "  while true do "
            + "    local k, val = debug.getupvalue(fn, i); "
            + "    if not k then return false end; "
            + "    if val == 'expose-window-overview' then return true end; "
            + "    i = i + 1; "
            + "  end; "
            + "end; "
            + "local function scan(v, depth) "
            + "  if found or depth > 5 or count >= 20000 then return end; "
            + "  count = count + 1; "
            + "  local t = type(v); "
            + "  if t == 'function' then "
            + "    local info = type(debug.getinfo) == 'function' and debug.getinfo(v, 'S') or nil; "
            + "    if (info and info.source and info.source:find('workspace%-gesture%.lua', 1, false)) or has_ns(v) then found = true end; "
            + "    return; "
            + "  end; "
            + "  if t == 'table' and not seen[v] then "
            + "    seen[v] = true; "
            + "    for k, val in pairs(v) do "
            + "      scan(k, depth + 1); scan(val, depth + 1); "
            + "      if found or count >= 20000 then return end; "
            + "    end; "
            + "  end; "
            + "end; "
            + "scan(reg, 0); "
            + "assert(found)"
        command: [
            "bash", "-c",
            "if timeout --signal=TERM --kill-after=1 2 hyprctl eval 'assert(type(rawget(_G, \"__omarchy_expose_set_open\")) == \"function\")' >/dev/null 2>&1; then "
                + "echo hook; "
                + "elif timeout --signal=TERM --kill-after=1 2 hyprctl eval \"$1\" >/dev/null 2>&1; then "
                + "echo legacy; "
                + "elif timeout --signal=TERM --kill-after=1 2 hyprctl eval 'assert(type(debug) ~= \"table\" or type(debug.getregistry) ~= \"function\")' >/dev/null 2>&1 "
                + "&& grep -RH --binary-files=without-match 'workspace-gesture\\.lua' \"${XDG_CONFIG_HOME:-$HOME/.config}/hypr\" 2>/dev/null | grep -vqE ':[[:space:]]*--'; then "
                + "echo legacy; "
                + "else "
                + "echo none; "
                + "fi",
            "_",
            workspaceGestureProbe.legacyRegistryLua
        ]
        stdout: SplitParser {
            onRead: function (line) {
                var value = String(line).trim();
                if (value === "hook" || value === "legacy" || value === "none")
                    workspaceGestureProbe.detected = value;
            }
        }
        onExited: {
            root.workspaceGestureMode = workspaceGestureProbe.detected;
            if (root.workspaceGestureMode === "hook")
                root.notifyWorkspaceGesture(root.surfaceMounted, root.canSwipeWorkspaces);
            if (!queued)
                return;
            queued = false;
            root.probeWorkspaceGesture();
        }
    }

    // Let compositor keybinds reach the resident shell without spawning a CLI.
    Connections {
        target: Hyprland
        function onFocusedMonitorChanged() { root.handleDisplayStateChanged(); }
        function onFocusedWorkspaceChanged() { root.handleDisplayStateChanged(); }
        function onActiveToplevelChanged() {
            if (root.opened && root.filteredToplevels.indexOf(Hyprland.activeToplevel) !== -1)
                root.selectedToplevel = Hyprland.activeToplevel;
        }
        function onRawEvent(event) {
            if (event && event.name === "configreloaded") {
                compositorBorders.refresh();
                root.installLayerRule();
                root.notifyWorkspaceGesture(root.surfaceMounted, root.canSwipeWorkspaces);
                root.probeWorkspaceGesture();
                // A reload clears every gesture, and with it the end of one
                // the fingers are still making.
                if (root.gestureTrack)
                    root.endGestureTrack(root.gestureTrack.slot, false);
                root.cancelWorkspaceSwipe();
                root.syncGestures();
            }
            if (event && event.name === "openlayer"
                    && event.data === "expose-window-overview-surface" && root.surfaceMounted)
                root.notifyWorkspaceGesture(true, root.canSwipeWorkspaces);
            if (event && (event.name === "activespecial" || event.name === "activewindowv2"))
                root.handleSpecialRehideEvent(event);
            if (event && event.name === "custom" && event.data === "expose.window-overview:toggle")
                root.toggle();
            if (event && event.name === "custom" && String(event.data).indexOf(Gestures.eventPrefix) === 0)
                root.runGesture(String(event.data).slice(Gestures.eventPrefix.length));
            if (event && event.name === "custom" && String(event.data).indexOf(Gestures.workspaceSwipePrefix) === 0) {
                var swipeStart = Gestures.parseWorkspaceSwipe(String(event.data).slice(Gestures.workspaceSwipePrefix.length));
                if (swipeStart)
                    root.beginWorkspaceSwipe(swipeStart.slot, swipeStart.invert);
            }
            if (event && event.name === "custom" && String(event.data).indexOf(Gestures.omarchyPrefix) === 0) {
                var defined = String(event.data).slice(Gestures.omarchyPrefix.length);
                if (defined !== root.omarchyGestures.join(","))
                    root.omarchyGestures = defined ? defined.split(",") : [];
                root.migrateOmarchyGestureCells();
            }
            if (event && event.name === "custom" && String(event.data).indexOf(Gestures.legacyPrefix) === 0)
                root.adoptLegacyWorkspaceGesture(String(event.data).slice(Gestures.legacyPrefix.length));
            if (event && event.name === "custom" && String(event.data).indexOf(Gestures.updatePrefix) === 0) {
                var update = Gestures.parseUpdate(String(event.data).slice(Gestures.updatePrefix.length));
                if (update) {
                    if (Gestures.isSideSlot(update.slot))
                        root.updateWorkspaceSwipe(update.slot, update.distance, update.time);
                    else
                        root.updateGestureTrack(update.slot, update.distance, update.time);
                }
            }
            if (event && event.name === "custom" && String(event.data).indexOf(Gestures.endPrefix) === 0) {
                var end = Gestures.parseEnd(String(event.data).slice(Gestures.endPrefix.length));
                if (end) {
                    if (Gestures.isSideSlot(end.slot))
                        root.endWorkspaceSwipe(end.slot, end.cancelled, end.time);
                    else
                        root.endGestureTrack(end.slot, end.cancelled, end.time);
                }
            }
            if (event && event.name === "custom" && event.data === "expose.window-overview:activation-ready:" + root.floatingActivationSequence)
                root.finishFloatingActivation();
            if (event && event.name === "fullscreen" && root.hotCornerIgnoreFullscreen)
                Hyprland.refreshToplevels();
        }
    }

    IpcHandler {
        target: "expose"
        function open(): string {
            // Must not be root.toggle(): that makes "open" a duplicate of
            // "toggle", so calling open on an already-open overview closes it.
            // Mirrors close(), which correctly calls dismiss(). An overview
            // showing one app's windows widens to all of them.
            root.openOverview("all-windows");
            return "ok";
        }
        // App windows (macOS Application Windows): the focused app's windows,
        // minimized ones included. Same toggle rules as toggle().
        function toggleApplication(): string {
            root.showOverview("app-windows", "");
            return "ok";
        }
        function openApplication(): string {
            root.openOverview("app-windows");
            return root.overviewMode;
        }
        // App windows for the apps named by app id, focused or not: one id,
        // or several separated by commas, such as "org.gnome.Nautilus,thunar".
        function toggleApp(appIds: string): string {
            if (!WindowModel.appKeysFrom(appIds).length)
                return "expected app ids, separated by commas";
            root.showOverview("app-windows", "", appIds);
            return "ok";
        }
        function openApp(appIds: string): string {
            if (!WindowModel.appKeysFrom(appIds).length)
                return "expected app ids, separated by commas";
            root.openOverview("app-windows", appIds);
            return root.overviewMode;
        }
        // Desktop (macOS Show Desktop): a temporary peek at the desktop that
        // ends when a window is focused or the workspace changes.
        function toggleDesktop(): string {
            root.toggleDesktop();
            return "ok";
        }
        function desktop(mode: string): string {
            if (mode === "show" || mode === "hide")
                root.animationReplay = null;
            if (mode === "show") {
                // A Desktop already waiting for Exposé to close stays queued.
                if (root.desktopAfterDismiss)
                    return showDesktop.phase;
                if (root.opened || root.openingPending)
                    root.toggleDesktop();
                else
                    showDesktop.show();
            } else if (mode === "hide") {
                // A show waiting for Exposé to close is cancelled too.
                root.desktopAfterDismiss = false;
                showDesktop.restore(true);
            } else if (mode === "toggle") {
                root.toggleDesktop();
            } else if (mode !== "state") {
                return "expected show, hide, toggle, or state";
            }
            return showDesktop.phase;
        }
        function close(): string {
            root.dismiss();
            return "ok";
        }
        function toggle(): string {
            root.toggle();
            return "ok";
        }
        function animationDuration(style: string, value: real): string {
            return SettingsSchema.parseIpc("animationStyle", style).error || String(root.setAnimationDuration(style, value));
        }
        function animationDurationIn(style: string, value: real): string {
            return SettingsSchema.parseIpc("animationStyle", style).error || String(root.setAnimationDurationIn(style, value));
        }
        function animationDurationOut(style: string, value: real): string {
            return SettingsSchema.parseIpc("animationStyle", style).error || String(root.setAnimationDurationOut(style, value));
        }
        function slideDirection(direction: string): string {
            if (!root.isSlideDirection(direction))
                return SettingsSchema.expectedOneOf(root.slideDirections);
            return root.setSlideDirection(direction);
        }
        function slideDirectionIn(direction: string): string {
            if (!root.isSlideDirection(direction))
                return SettingsSchema.expectedOneOf(root.slideDirections);
            return root.setSlideDirectionIn(direction);
        }
        function slideDirectionOut(direction: string): string {
            if (!root.isSlideDirection(direction))
                return SettingsSchema.expectedOneOf(root.slideDirections);
            return root.setSlideDirectionOut(direction);
        }
        function previewPlacement(mode: string): string { return root.setSettingFromIpc("previewPlacement", mode); }
        function windowFooterStyle(style: string): string { return root.setSettingFromIpc("windowFooterStyle", style); }
        function selectionStyle(style: string): string { return root.setSettingFromIpc("selectionStyle", style); }
        function livePreviews(mode: string): string { return root.setSettingFromIpc("livePreviews", mode); }
        function animationStyle(style: string): string { return root.setSettingFromIpc("animationStyle", style); }
        function backgroundMode(mode: string): string { return root.setSettingFromIpc("backgroundMode", mode); }
        function backgroundBlur(value: real): string { return root.setSettingFromIpc("backgroundBlur", value); }
        function backgroundDim(value: real): string { return root.setSettingFromIpc("backgroundDim", value); }
        function showFooter(mode: string): string { return root.setSettingFromIpc("showFooter", mode); }
        function closeButton(mode: string): string { return root.setSettingFromIpc("closeButton", mode); }
        function closeButtonSide(side: string): string { return root.setSettingFromIpc("closeButtonSide", side); }
        function initialWorkspaceScope(scope: string): string { return root.setSettingFromIpc("initialWorkspaceScope", scope); }
        function workspaceLabelStyle(style: string): string { return root.setSettingFromIpc("workspaceLabelStyle", style); }
        function specialWorkspaces(mode: string): string { return root.setSettingFromIpc("specialWorkspaces", mode); }
        function workspaceStrip(mode: string): string { return root.setSettingFromIpc("workspaceStrip", mode); }
        function workspaceDrag(mode: string): string { return root.setSettingFromIpc("workspaceDrag", mode); }
        function workspaceStripIcons(mode: string): string { return root.setSettingFromIpc("workspaceStripIcons", mode); }
        function workspaceStripMinimum(value: real): string { return root.setSettingFromIpc("workspaceStripMinimum", value); }
        function reorderWindows(mode: string): string { return root.setSettingFromIpc("reorderWindows", mode); }
        // What the overview is doing now, as JSON, for scripts and live checks.
        // The filter, windows, and selection describe the open overview only.
        function state(): string {
            var open = root.opened;
            var top = open ? root.selection : null;
            return JSON.stringify({
                opened: open,
                opening: root.openingPending,
                mounted: root.surfaceMounted,
                settingsOpen: root.settingsOpen,
                scope: root.workspaceScope,
                filter: open ? root.filterText : "",
                mode: open ? root.overviewMode : null,
                app: open && root.overviewMode === "app-windows" ? root.appKeys.join(",") : null,
                desktop: showDesktop.phase,
                windows: open ? root.filteredToplevels.length : 0,
                selection: top ? root.windowLabel(top) : null,
                selectionAddress: top ? WindowModel.addressFor(top) : null,
                preview: root.previewToplevel !== null
            });
        }
        function get(name: string): string {
            for (var index = 0; index < HotCorners.positions.length; index++)
                if (HotCorners.commandKeyFor(HotCorners.positions[index]) === name)
                    return root.hotCornerCommands[HotCorners.positions[index]];
            if (!Object.prototype.hasOwnProperty.call(SettingsSchema.specs, name))
                return SettingsSchema.expectedOneOf(Object.keys(SettingsSchema.specs));
            var corner = root.cornerForSetting(name);
            if (corner)
                return root.hotCornerActions[corner];
            var value = name === "swipeWorkspacesInOverview" ? root.swipeWorkspacesInOverview : SettingsSchema.read(root.pluginEntry, name);
            return typeof value === "boolean" ? (value ? "on" : "off") : String(value);
        }
        // The overview's own keys. Each answers "closed" unless it is open.
        function move(direction: string): string {
            var step = ({ left: [-1, 0], right: [1, 0], up: [0, -1], down: [0, 1] })[direction];
            if (!step)
                return SettingsSchema.expectedOneOf(["left", "right", "up", "down"]);
            if (!root.opened)
                return "closed";
            root.moveFromIpc(step[0], step[1]);
            return root.selection ? root.windowLabel(root.selection) : "";
        }
        function filter(text: string): string {
            if (!root.opened)
                return "closed";
            root.setFilter(text);
            return String(root.filteredToplevels.length);
        }
        function preview(): string {
            if (!root.opened)
                return "closed";
            root.togglePreview(false);
            return root.previewToplevel ? "on" : "off";
        }
        function activate(): string {
            if (!root.opened)
                return "closed";
            if (root.workspaceSwipe)
                return "busy";
            if (!root.selection)
                return "no selection";
            root.activate(root.selection);
            return "ok";
        }
        function settings(mode: string): string {
            if (mode === "open")
                root.openSettings();
            else if (mode === "close")
                root.closeSettings();
            else if (mode === "toggle")
                root.settingsOpen ? root.closeSettings() : root.openSettings();
            else
                return "expected open, close, or toggle";
            return mode;
        }
        function hotCorner(mode: string): string { return root.setSettingFromIpc("hotCornerEnabled", mode); }
        function hotCornerPosition(position: string): string { return root.setSettingFromIpc("hotCornerPosition", position); }
        // What a corner does: off, all-windows, app-windows, or desktop.
        function hotCornerAction(position: string, action: string): string {
            if (!HotCorners.isPosition(position))
                return SettingsSchema.expectedOneOf(HotCorners.positions);
            if (!HotCorners.isAction(action))
                return SettingsSchema.expectedOneOf(HotCorners.actions);
            return root.setHotCornerAction(position, action);
        }
        // The command a corner runs with the "command" action; "" clears it.
        function hotCornerCommand(position: string, command: string): string {
            if (!HotCorners.isPosition(position))
                return SettingsSchema.expectedOneOf(HotCorners.positions);
            return root.setHotCornerCommand(position, command);
        }
        // Every corner at once, as JSON: { "top-left": "all-windows", ... }.
        function hotCorners(): string { return JSON.stringify(root.hotCornerActions); }
        function hotCornerDelay(value: real): string { return root.setSettingFromIpc("hotCornerDelay", value); }
        function hotCornerAllDisplays(mode: string): string { return root.setSettingFromIpc("hotCornerAllDisplays", mode); }
        function hotCornerIgnoreFullscreen(mode: string): string { return root.setSettingFromIpc("hotCornerIgnoreFullscreen", mode); }
        // What a trackpad gesture does, as a corner does: "4-pinch apps".
        function gesture(slot: string, action: string): string {
            if (!Gestures.isSlot(slot))
                return SettingsSchema.expectedOneOf(Gestures.slots);
            return root.setSettingFromIpc(Gestures.keyFor(slot), action);
        }
        // The command a gesture runs with the "command" action; "" clears it.
        function gestureCommand(slot: string, command: string): string {
            if (!Gestures.isSlot(slot))
                return SettingsSchema.expectedOneOf(Gestures.slots);
            return root.setGestureCommand(slot, command);
        }
        // Every gesture as JSON: { "4-up": { "action": "all-windows", "state": "on" }, ... },
        // where state is on, free (no action), taken (Hyprland gave it to
        // another gesture), failed (the check itself failed), or unknown
        // before the first check. An action of Omarchy's, as omarchy-menu, is
        // one of its default gestures; see Gestures.omarchyHomes.
        function gestures(): string {
            var result = {};
            Gestures.slots.forEach(function (slot) {
                result[slot] = { action: root.gestureActions[slot], state: root.gestureStates[slot] || "unknown" };
            });
            return JSON.stringify(result);
        }
        // The speed of the swipe between workspaces, as a percentage of
        // Hyprland's, whether Omarchy's own swipe rests while Exposé is open,
        // and whether horizontal swipes page workspaces inside the overview.
        function workspaceSwipeSpeed(value: real): string { return root.setSettingFromIpc("workspaceSwipeSpeed", value); }
        function pauseWorkspaceSwipes(mode: string): string { return root.setSettingFromIpc("pauseWorkspaceSwipes", mode); }
        function swipeWorkspacesInOverview(mode: string): string { return root.setSettingFromIpc("swipeWorkspacesInOverview", mode); }
        function moveCursorToWindow(mode: string): string { return root.setSettingFromIpc("moveCursorToWindow", mode); }
        function gestureFollowsFingers(mode: string): string { return root.setSettingFromIpc("gestureFollowsFingers", mode); }
        function minimizeFloatingOnTiledActivation(mode: string): string { return root.setSettingFromIpc("minimizeFloatingOnTiledActivation", mode); }
        function multiMonitorMode(mode: string): string { return root.setSettingFromIpc("multiMonitorMode", mode); }
    }

    component HotCornerTarget: Item {
        id: cornerTarget
        required property bool onTop
        required property bool onLeft
        // Hovered while enabled, with the pointer in either strip, and seen
        // there since the corner was last enabled. A corner cannot observe the
        // pointer while disabled or hidden, so containsMouse can still say
        // "inside" from before: a corner hidden under the overview comes back
        // believing the pointer is still in it. Only an enter or a move counts
        // as seeing the pointer again.
        // The state is updated explicitly rather than bound, because what the
        // corner does when entered can disable it (opening can mount the
        // overview at once); a binding would re-enter itself, loop and stay
        // true. It is set before signalling, so a nested update from inside a
        // handler leaves it consistent.
        readonly property bool hovered: cornerTarget.hoverState
        property bool hoverState: false
        property bool pointerSeen: false
        readonly property bool pointerInside: horizontalTarget.containsMouse || verticalTarget.containsMouse
        signal entered()
        signal exited()

        implicitWidth: root.hotCornerReach
        implicitHeight: root.hotCornerReach

        // The two strips overlap in the corner square, so hovering is tracked
        // across both: sliding from one into the other must not restart the
        // dwell or report a spurious exit.
        function updateHover() {
            var now = cornerTarget.enabled && cornerTarget.pointerInside && cornerTarget.pointerSeen;
            if (now === cornerTarget.hoverState)
                return;
            cornerTarget.hoverState = now;
            if (now) {
                if (root.effectiveHotCornerDelay > 0)
                    dwellTimer.restart();
                else
                    cornerTarget.entered();
            } else {
                dwellTimer.stop();
                cornerTarget.exited();
            }
        }
        function notePointer() {
            if (cornerTarget.pointerSeen || !cornerTarget.enabled)
                return;
            cornerTarget.pointerSeen = true;
            cornerTarget.updateHover();
        }
        onPointerInsideChanged: {
            if (!cornerTarget.pointerInside)
                cornerTarget.pointerSeen = false;
            cornerTarget.updateHover();
        }
        onEnabledChanged: {
            cornerTarget.pointerSeen = false;
            cornerTarget.updateHover();
        }

        Timer {
            id: dwellTimer
            interval: root.effectiveHotCornerDelay
            onTriggered: {
                if (cornerTarget.hovered)
                    cornerTarget.entered();
            }
        }

        MouseArea {
            id: horizontalTarget
            x: 0
            y: cornerTarget.onTop ? 0 : parent.height - height
            width: parent.width
            height: root.hotCornerDepth
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: cornerTarget.notePointer()
            onPositionChanged: cornerTarget.notePointer()
        }

        MouseArea {
            id: verticalTarget
            x: cornerTarget.onLeft ? 0 : parent.width - width
            y: 0
            width: root.hotCornerDepth
            height: parent.height
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: cornerTarget.notePointer()
            onPositionChanged: cornerTarget.notePointer()
        }
    }

    // One small surface per corner that does something, on each display that
    // answers it. Full-screen surfaces take over corner handling while Exposé
    // is mounted, so every corner keeps working with the overview open.
    Variants {
        id: hotCornerInstances
        model: root.hotCornerSurfaces

        PanelWindow { // qmllint disable uncreatable-type
            id: cornerSurface
            required property var modelData
            readonly property bool cornerOnTop: HotCorners.onTop(modelData.position)
            readonly property bool cornerOnLeft: HotCorners.onLeft(modelData.position)
            screen: modelData.screen
            // Keep the corner PanelWindow mapped so opening Exposé never pays
            // a synchronous EGL/render-thread teardown; clearing its input mask
            // and tint makes it completely inert while the overview is active.
            visible: true
            anchors {
                top: cornerSurface.cornerOnTop
                right: !cornerSurface.cornerOnLeft
                bottom: !cornerSurface.cornerOnTop
                left: cornerSurface.cornerOnLeft
            }
            implicitWidth: root.hotCornerReach
            implicitHeight: root.hotCornerReach
            color: root.overviewPointerGrab ? "transparent" : "#02000000"
            mask: root.overviewPointerGrab ? emptyCornerMask : activeCornerMask
            Region { id: emptyCornerMask }
            Region {
                id: activeCornerMask
                Region {
                    x: 0
                    y: cornerSurface.cornerOnTop ? 0 : root.hotCornerReach - root.hotCornerDepth
                    width: root.hotCornerReach
                    height: root.hotCornerDepth
                }
                Region {
                    x: cornerSurface.cornerOnLeft ? 0 : root.hotCornerReach - root.hotCornerDepth
                    y: 0
                    width: root.hotCornerDepth
                    height: root.hotCornerReach
                }
            }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "expose-hot-corner"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.exclusiveZone: -1
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            function cornerHovered() { return closedHotCorner.hovered; }

            HotCornerTarget {
                id: closedHotCorner
                anchors.fill: parent
                enabled: !root.overviewPointerGrab
                onTop: cornerSurface.cornerOnTop
                onLeft: cornerSurface.cornerOnLeft
                onEntered: root.triggerHotCorner(String(cornerSurface.modelData.screen.name || ""), cornerSurface.modelData.position)
                onExited: root.scheduleHotCornerRearm()
            }
        }
    }

    // Active-only marker under the legacy namespace so an older
    // workspace-gesture.lua loaded before Hyprland reloads still pauses
    // workspace swipes while Exposé is open.
    Variants {
        model: root.surfaceMounted && root.workspaceGestureMode === "legacy" && root.effectiveOverviewScreen
            ? [root.effectiveOverviewScreen]
            : []

        PanelWindow { // qmllint disable uncreatable-type
            required property var modelData
            screen: modelData
            visible: true
            implicitWidth: 1
            implicitHeight: 1
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "expose-window-overview"
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.exclusiveZone: -1
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
        }
    }

    // One pre-warmed PanelWindow per display. While closed it stays parked as a
    // 1x1 transparent, click-through Background layer so its QRhi/EGL context
    // and pipeline cache stay warm with negligible VRAM and zero interference
    // with fullscreen apps or workspace gestures. On open it expands to a
    // fullscreen Overlay surface without creating a new graphics context.
    Variants {
        id: surfaceInstances
        model: Quickshell.screens

        PanelWindow { // qmllint disable uncreatable-type
            id: overviewWindow
            required property var modelData
            readonly property bool hasGrid: root.mountedScreens.indexOf(overviewWindow.modelData) !== -1
            readonly property bool hasBackdrop: root.backdropScreens.indexOf(overviewWindow.modelData) !== -1
            readonly property bool surfaceActive: overviewWindow.hasGrid || overviewWindow.hasBackdrop
            readonly property real layoutWidth: overviewWindow.width > 1
                ? overviewWindow.width
                : (overviewWindow.modelData ? overviewWindow.modelData.width : 0)
            readonly property real layoutHeight: overviewWindow.height > 1
                ? overviewWindow.height
                : (overviewWindow.modelData ? overviewWindow.modelData.height : 0)
            readonly property bool surfaceConfigured: overviewWindow.surfaceActive
                && (overviewWindow.modelData && overviewWindow.modelData.width > 1 && overviewWindow.modelData.height > 1
                    ? (overviewWindow.width >= Math.floor(overviewWindow.modelData.width * 0.5)
                        && overviewWindow.height >= Math.floor(overviewWindow.modelData.height * 0.5))
                    : (overviewWindow.width > 0 && overviewWindow.height > 0))
            readonly property var frameTracker: DisplayModel.createFrameTracker()
            readonly property var pointerPickTracker: DisplayModel.createFrameTracker()
            readonly property bool inputGrabActive: overviewWindow.surfaceActive && root.overviewPointerGrab
            property bool configuredFrameDrawn: false
            // One-shot startup warmup on the parked 1x1 surface pre-compiles
            // GLSL programs (MultiEffect mask/blur, BackdropShadow, gradient
            // BorderSurface) and uploads the half-scale wallpaper texture at
            // idle so the first real open avoids cold GPU stalls.
            property bool shaderWarmupDone: false
            property bool shaderWarmupArmed: false
            property bool shaderWarmupSynced: false
            readonly property bool shaderWarming: !overviewWindow.surfaceActive && !overviewWindow.shaderWarmupDone
            property bool backdropWarmupDone: false
            property bool backdropWarmupArmed: false
            property bool backdropWarmupSynced: false
            readonly property bool backdropWarming: !overviewWindow.surfaceActive && !overviewWindow.backdropWarmupDone
                && backdropLoader.active && backdropLoader.item !== null && Boolean(backdropLoader.item.ready) // qmllint disable missing-property
            function triggerWarmupFrame() {
                if (overviewWindow.surfaceActive)
                    return;
                Qt.callLater(function () {
                    if (overviewWindow.surfaceActive || !surfaceWindowProbe.Window.window)
                        return;
                    if (overviewWindow.shaderWarming)
                        overviewWindow.shaderWarmupArmed = true;
                    if (overviewWindow.backdropWarming)
                        overviewWindow.backdropWarmupArmed = true;
                    if (overviewWindow.shaderWarmupArmed || overviewWindow.backdropWarmupArmed)
                        surfaceWindowProbe.Window.window.update();
                });
            }
            onShaderWarmingChanged: {
                if (overviewWindow.shaderWarming)
                    overviewWindow.triggerWarmupFrame();
            }
            onBackdropWarmingChanged: {
                if (overviewWindow.backdropWarming)
                    overviewWindow.triggerWarmupFrame();
            }
            function scheduleFrameDrain(tracker, token) {
                if (token <= 0)
                    return;
                // Two Qt.callLater hops guarantee the second callback runs in a
                // fresh QMetaCallEvent posted strictly behind any pre-change
                // afterSynchronizing signals, even if an earlier callLater batch
                // was already queued.
                Qt.callLater(function () {
                    if (DisplayModel.advanceFrameDrain(tracker, token) !== 2)
                        return;
                    Qt.callLater(function () {
                        if (DisplayModel.advanceFrameDrain(tracker, token) === 3
                                && overviewWindow.surfaceConfigured && surfaceWindowProbe.Window.window)
                            surfaceWindowProbe.Window.window.update();
                    });
                });
            }
            onInputGrabActiveChanged: {
                if (overviewWindow.surfaceConfigured) {
                    var token = DisplayModel.setFrameConfigured(overviewWindow.pointerPickTracker, true);
                    overviewWindow.scheduleFrameDrain(overviewWindow.pointerPickTracker, token);
                } else {
                    DisplayModel.setFrameConfigured(overviewWindow.pointerPickTracker, false);
                }
            }
            onSurfaceActiveChanged: {
                if (overviewWindow.surfaceActive) {
                    overviewWindow.shaderWarmupArmed = false;
                    overviewWindow.shaderWarmupSynced = false;
                    overviewWindow.backdropWarmupArmed = false;
                    overviewWindow.backdropWarmupSynced = false;
                } else {
                    overviewWindow.configuredFrameDrawn = false;
                }
            }
            onSurfaceConfiguredChanged: {
                var token = DisplayModel.setFrameConfigured(overviewWindow.frameTracker, overviewWindow.surfaceConfigured);
                if (!overviewWindow.surfaceConfigured) {
                    DisplayModel.setFrameConfigured(overviewWindow.pointerPickTracker, false);
                    overviewWindow.configuredFrameDrawn = false;
                    return;
                }
                overviewWindow.scheduleFrameDrain(overviewWindow.frameTracker, token);
                if (overviewWindow.acceptsKeyboard && root.opened)
                    Qt.callLater(root.focusKeyboardSurface);
            }

            screen: modelData
            visible: true
            anchors {
                top: overviewWindow.surfaceActive
                right: overviewWindow.surfaceActive
                bottom: overviewWindow.surfaceActive
                left: overviewWindow.surfaceActive
            }
            implicitWidth: 1
            implicitHeight: 1
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "expose-window-overview-surface"
            WlrLayershell.layer: overviewWindow.surfaceActive ? WlrLayer.Overlay : WlrLayer.Background
            WlrLayershell.exclusiveZone: -1
            // Hyprland restricts pointer hit testing to exclusive surfaces too.
            // Every backdrop must participate so clicks on other displays arrive.
            WlrLayershell.keyboardFocus: overviewWindow.surfaceActive && root.opened
                ? WlrKeyboardFocus.Exclusive
                : WlrKeyboardFocus.None
            // Glide draws its previews opaque from the first frame, over their own
            // windows; its backdrop fades instead of the whole overlay.
            HyprlandWindow.opacity: overviewWindow.surfaceConfigured
                ? (root.glideMotion ? 1 : root.motionProgress)
                : 0
            BackgroundEffect.blurRegion: overviewWindow.surfaceConfigured && root.desktopBackgroundBlur > 0 // qmllint disable missing-type
                    && !root.backgroundBlurFailed
                ? backgroundBlurRegion
                : null
            mask: overviewWindow.inputGrabActive ? null : emptySurfaceMask
            Region { id: emptySurfaceMask }
            readonly property bool pointerInside: overviewWindow.inputGrabActive && overviewPointer.hovered
            // The configured corners on this display.
            readonly property var openCorners: root.hotCornerSurfaces.filter(function (corner) {
                return corner.screen === overviewWindow.modelData;
            })
            function cornerHovered() {
                if (!overviewWindow.surfaceActive)
                    return false;
                for (var index = 0; index < openCornerTargets.count; index++) {
                    var target = openCornerTargets.itemAt(index) as HotCornerTarget;
                    if (target && target.hovered)
                        return true;
                }
                return false;
            }

            Region {
                id: backgroundBlurRegion
                item: overviewWindow.contentItem
            }

            // Tiny 8x8 startup warmup torn down after a single parked swap so
            // steady-state VRAM overhead is zero while MultiEffect,
            // BackdropShadow, gradient BorderSurface, and menu font glyphs are
            // already compiled on this window's graphics context.
            Loader {
                id: shaderWarmupLoader
                width: 8
                height: 8
                active: overviewWindow.shaderWarming
                visible: active
                sourceComponent: Item {
                    width: 8
                    height: 8
                    Rectangle {
                        id: warmupMask
                        width: 8
                        height: 8
                        radius: 3
                        color: "black"
                        visible: false
                        layer.enabled: true
                        layer.smooth: true
                    }
                    Rectangle {
                        width: 8
                        height: 8
                        color: "#222222"
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: warmupMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1
                        }
                    }
                    Text {
                        text: "Aa01⌕"
                        textFormat: Text.PlainText
                        color: Commons.Color.menu.text
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                        layer.enabled: true
                        layer.effect: BackdropShadow {}
                    }
                    Ui.BorderSurface {
                        width: 8
                        height: 8
                        radius: 2
                        color: "transparent"
                        borderSpec: {
                            var spec = Border.flat("#ffffff", 2);
                            spec.gradient = Border.resolvedGradient("#ffffffff #888888ff 270deg", "transparent", 1);
                            return spec;
                        }
                    }
                }
            }

            // In Glide it is also the cover that hides the real windows while the
            // overview is open: up before the previews leave them, down only once
            // they have flown back. Kept mounted on the persistent window while
            // wallpaper backdrop mode is active so its half-scale texture and
            // MultiEffect blur pipelines stay warm across cold and warm opens.
            Loader {
                id: backdropLoader
                readonly property bool blurredRegime: root.effectiveBackgroundBlur > 0
                width: overviewWindow.layoutWidth
                height: overviewWindow.layoutHeight
                active: root.wallpaperBackdrop
                visible: overviewWindow.surfaceConfigured || overviewWindow.backdropWarming
                onActiveChanged: {
                    overviewWindow.backdropWarmupArmed = false;
                    overviewWindow.backdropWarmupSynced = false;
                    overviewWindow.backdropWarmupDone = false;
                }
                onBlurredRegimeChanged: {
                    if (!overviewWindow.surfaceActive) {
                        overviewWindow.backdropWarmupArmed = false;
                        overviewWindow.backdropWarmupSynced = false;
                        overviewWindow.backdropWarmupDone = false;
                    }
                }
                sourceComponent: WallpaperBackdrop {
                    source: wallpaperSource.source
                    blur: root.effectiveBackgroundBlur
                    blurStrength: overviewWindow.surfaceActive ? root.glideBackdrop : 1
                    opacity: overviewWindow.surfaceActive ? root.glideCover : 1
                    // The screen's ratio, as the cached copy above uses: the window's can
                    // start at 1 and change once the compositor sends its scale.
                    pixelRatio: overviewWindow.modelData.devicePixelRatio
                    color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 1)
                    onSourceChanged: {
                        if (!overviewWindow.surfaceActive) {
                            overviewWindow.backdropWarmupArmed = false;
                            overviewWindow.backdropWarmupSynced = false;
                            overviewWindow.backdropWarmupDone = false;
                        }
                    }
                }
            }

            Rectangle {
                anchors.fill: parent
                visible: overviewWindow.surfaceConfigured
                color: "black"
                opacity: root.effectiveBackgroundDim / 100 * root.glideCover * root.glideBackdrop
            }

            // Draws for the captures (see captureAsked): once when one asks, and
            // at least every 40 ms while any is live.
            function drawForCaptures() {
                if (surfaceWindowProbe.Window.window)
                    surfaceWindowProbe.Window.window.update();
            }
            Timer {
                id: previewWatchdog
                interval: 40
                repeat: true
                running: overviewWindow.surfaceActive && root.liveCaptures > 0
                onTriggered: overviewWindow.drawForCaptures()
            }
            Connections {
                target: root
                enabled: overviewWindow.surfaceActive
                function onCaptureDrawNeeded() { overviewWindow.drawForCaptures(); }
            }

            // Losing the keyboard means Hyprland has already handed focus back,
            // so the chosen window's focus can be dispatched without waiting for
            // the closing animation. Also tracks when the first fullscreen frame
            // has been presented so Glide starts without waiting extra frames.
            Item {
                id: surfaceWindowProbe
                Window.onWindowChanged: {
                    var token = DisplayModel.resetFrameTracker(overviewWindow.frameTracker);
                    if (token > 0 && overviewWindow.surfaceConfigured)
                        overviewWindow.scheduleFrameDrain(overviewWindow.frameTracker, token);
                    var pickToken = DisplayModel.resetFrameTracker(overviewWindow.pointerPickTracker);
                    if (pickToken > 0 && overviewWindow.surfaceConfigured)
                        overviewWindow.scheduleFrameDrain(overviewWindow.pointerPickTracker, pickToken);
                    if (surfaceWindowProbe.Window.window && (overviewWindow.shaderWarming || overviewWindow.backdropWarming))
                        overviewWindow.triggerWarmupFrame();
                }
                Window.onActiveChanged: {
                    if (overviewWindow.surfaceActive
                            && overviewWindow.modelData === root.effectiveOverviewScreen
                            && !Window.active && (root.pendingActivation || root.pendingWorkspace))
                        root.dispatchPendingActivation();
                }
                Connections {
                    target: surfaceWindowProbe.Window.window
                    function onAfterSynchronizing() {
                        if (overviewWindow.shaderWarmupArmed && overviewWindow.shaderWarming)
                            overviewWindow.shaderWarmupSynced = true;
                        if (overviewWindow.backdropWarmupArmed && overviewWindow.backdropWarming)
                            overviewWindow.backdropWarmupSynced = true;
                        DisplayModel.recordFrameSynchronized(overviewWindow.frameTracker);
                        DisplayModel.recordFrameSynchronized(overviewWindow.pointerPickTracker);
                    }
                    function onFrameSwapped() {
                        if (previewWatchdog.running)
                            previewWatchdog.restart();
                        if (overviewWindow.shaderWarmupSynced && !overviewWindow.shaderWarmupDone) {
                            overviewWindow.shaderWarmupArmed = false;
                            overviewWindow.shaderWarmupSynced = false;
                            overviewWindow.shaderWarmupDone = true;
                        }
                        if (overviewWindow.backdropWarmupSynced && !overviewWindow.backdropWarmupDone) {
                            overviewWindow.backdropWarmupArmed = false;
                            overviewWindow.backdropWarmupSynced = false;
                            overviewWindow.backdropWarmupDone = true;
                        }
                        if (DisplayModel.recordFrameSwapped(overviewWindow.pointerPickTracker)
                                && overviewWindow.surfaceConfigured)
                            root.repickCursorSurface(overviewWindow.inputGrabActive);
                        if (DisplayModel.recordFrameSwapped(overviewWindow.frameTracker)
                                && overviewWindow.surfaceConfigured && !overviewWindow.configuredFrameDrawn) {
                            overviewWindow.configuredFrameDrawn = true;
                            if (backdropLoader.active && backdropLoader.item && backdropLoader.item.ready) // qmllint disable missing-property
                                overviewWindow.backdropWarmupDone = true;
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                // Glide's short wait for the captures shows the desktop as it is;
                // a click then is not meant for the overview.
                enabled: overviewWindow.inputGrabActive && !root.glideGateActive
                onClicked: {
                    if (overviewWindow.swipeActiveHere)
                        return;
                    // A click beside Quick Look closes the preview, on the display
                    // showing it; anywhere else it dismisses the overview.
                    var preview = root.previewToplevel || root.previewExitToplevel;
                    var previewHere = root.multiMonitorMode === "all-monitors"
                        ? root.toplevelsForScreen(String(overviewWindow.modelData.name || "")).indexOf(preview) !== -1
                        : overviewWindow.modelData === root.effectiveOverviewScreen;
                    if (preview && previewHere)
                        root.clearPreview();
                    else
                        root.dismiss();
                }
                onWheel: function (wheel) {
                    wheel.accepted = true;
                    var strip = workspaceStripLoader.item;
                    if (!strip || strip.shownScreenName !== overviewWindow.screenName) // qmllint disable missing-property
                        return;
                    var y = workspaceStripLoader.mapFromItem(this, wheel.x, wheel.y).y;
                    if (y >= 0 && y < workspaceStripLoader.height)
                        root.wheelWorkspaces(wheel.angleDelta.y || wheel.angleDelta.x, overviewWindow.screenName);
                }
            }

            HoverHandler {
                id: overviewPointer
                enabled: overviewWindow.inputGrabActive
                onHoveredChanged: {
                    if (hovered && overviewWindow.inputGrabActive)
                        root.scheduleHotCornerRearm();
                }
                onPointChanged: root.notePointer(overviewWindow, point.scenePosition)
            }

            // Cancel a pending preview return on press anywhere in the
            // overview, passively so the underlying control still gets the
            // click and Settings cannot reopen between press and release.
            Item {
                anchors.fill: parent
                z: 250
                PointHandler {
                    acceptedButtons: Qt.AllButtons
                    enabled: overviewWindow.inputGrabActive && !root.glideGateActive
                        && !root.settingsOpen && root.animationReplay !== null
                    onActiveChanged: {
                        if (active)
                            root.animationReplay = null;
                    }
                }
            }

            Repeater {
                id: openCornerTargets
                model: overviewWindow.openCorners

                HotCornerTarget {
                    required property var modelData
                    width: root.hotCornerReach
                    height: root.hotCornerReach
                    x: onLeft ? 0 : overviewWindow.layoutWidth - width
                    y: onTop ? 0 : overviewWindow.layoutHeight - height
                    z: 100
                    enabled: overviewWindow.inputGrabActive
                    onTop: HotCorners.onTop(modelData.position)
                    onLeft: HotCorners.onLeft(modelData.position)
                    onEntered: root.triggerHotCorner(String(overviewWindow.modelData.name || ""), modelData.position)
                    onExited: root.scheduleHotCornerRearm()
                }
            }

            readonly property string screenName: String(modelData.name || "")
            // The display whose workspaces the strip shows; number keys act on it.
            readonly property string stripScreenName: workspaceStripLoader.item
                ? workspaceStripLoader.item.shownScreenName // qmllint disable missing-property
                : overviewWindow.screenName
            readonly property bool acceptsKeyboard: {
                if (!overviewWindow.hasGrid)
                    return false;
                var wanted = root.effectiveOverviewScreenName;
                if (wanted)
                    return String(modelData.name || "") === wanted;
                return true;
            }
            property alias keyboardItem: keyCatcher
            readonly property alias windowLayout: overviewArea.windowLayout
            // Forwarded events don't bubble through the target's parents.
            // Settings controls (including popups) handle keys before page shortcuts.
            readonly property var keyboardTargets: {
                var focused = keyCatcher.Window.window ? keyCatcher.Window.window.activeFocusItem : null;
                if (root.settingsOpen && focused && focused !== keyCatcher)
                    return [focused, keyCatcher];
                return focused && focused !== keyCatcher ? [keyCatcher, focused] : [keyCatcher];
            }
            // Horizontal workspace paging state for this display's grid.
            readonly property bool swipeActiveHere: root.workspaceSwipe !== null
                && root.workspaceSwipe.gridScreen === overviewWindow.screenName
            readonly property int swipeSide: {
                var swipeRevision = root.workspaceSwipeRevision;
                if (!overviewWindow.swipeActiveHere)
                    return 0;
                var swipe = root.workspaceSwipe;
                if (swipe.phase === "settling" && swipe.targetDir !== 0)
                    return swipe.targetDir;
                if (root.workspaceSwipeProgress < -0.0001 && swipe.leftNeighbor)
                    return -1;
                if (root.workspaceSwipeProgress > 0.0001 && swipe.rightNeighbor)
                    return 1;
                return 0;
            }
            readonly property var adjacentWorkspace: {
                var swipeRevision = root.workspaceSwipeRevision;
                if (!overviewWindow.swipeActiveHere || overviewWindow.swipeSide === 0)
                    return null;
                return overviewWindow.swipeSide < 0
                    ? root.workspaceSwipe.leftNeighbor
                    : root.workspaceSwipe.rightNeighbor;
            }
            readonly property var adjacentToplevels: {
                var revision = root.modelRevision;
                var swipeRevision = root.workspaceSwipeRevision;
                return overviewWindow.adjacentWorkspace
                    ? root.toplevelsForScreen(overviewWindow.screenName, overviewWindow.adjacentWorkspace)
                    : [];
            }
            readonly property var adjacentSlots: WindowModel.byWindow(overviewWindow.adjacentToplevels, function (top, index) { return index; })

            // The grid's windows in order. Reassigned only when they change, as
            // every card looks itself up here: a refresh that moves nothing
            // updates no card. While this grid is paging workspaces, the
            // current page stays pinned to originWorkspace until handoff.
            readonly property var screenToplevelsSource: {
                var revision = root.modelRevision;
                var swipeRevision = root.workspaceSwipeRevision;
                if (!overviewWindow.hasGrid)
                    return [];
                var swipeWorkspace = overviewWindow.swipeActiveHere ? root.workspaceSwipe.originWorkspace : null;
                return root.toplevelsForScreen(String(modelData.name || ""), swipeWorkspace);
            }
            property var screenToplevels: []
            // Each listed window's place in screenToplevels, by WindowModel.keyFor.
            readonly property var screenSlots: WindowModel.byWindow(overviewWindow.screenToplevels, function (top, index) { return index; })

            function syncScreenToplevels() {
                if (!root.toplevelListsEqual(overviewWindow.screenToplevels, overviewWindow.screenToplevelsSource))
                    overviewWindow.screenToplevels = overviewWindow.screenToplevelsSource;
            }

            onScreenToplevelsSourceChanged: overviewWindow.syncScreenToplevels()
            // The grid's cards in desktop coordinates, alongside screenToplevels,
            // so arrow keys can cross from one display's grid to the next.
            function navigationRects() {
                var monitor = root.monitorForScreen(overviewWindow.screenName);
                var origin = overviewArea.mapToItem(keyCatcher, 0, 0);
                var offsetX = (monitor ? monitor.x : 0) + origin.x;
                var offsetY = (monitor ? monitor.y : 0) + origin.y;
                // One entry per listed window, so concatenated grids stay paired
                // with their windows even when a crowded grid has no layout.
                var layout = overviewArea.windowLayout;
                return overviewWindow.screenToplevels.map(function (top, index) {
                    var rect = layout[index];
                    return rect ? Qt.rect(offsetX + rect.x, offsetY + rect.y, rect.width, rect.height) : null;
                });
            }
            // Building a card starts its screencopy capture and layer texture
            // from nothing. Cards are therefore created from every window on this
            // screen and only hidden by the filter, and the list is reassigned
            // solely when its membership changes.
            readonly property var cardToplevelsSource: {
                var revision = root.modelRevision;
                return overviewWindow.hasGrid ? root.toplevelsOnScreen(String(modelData.name || "")) : [];
            }
            property var cardToplevels: []

            function syncCardToplevels() {
                if (root.sameToplevels(overviewWindow.cardToplevels, overviewWindow.cardToplevelsSource))
                    return;
                overviewWindow.cardToplevels = overviewWindow.cardToplevelsSource;
                // The Repeater has its new cards by now. Thumbnails look
                // them up once, not once for each card added or removed.
                overviewWindow.cardsRevision++;
            }

            onCardToplevelsSourceChanged: overviewWindow.syncCardToplevels()
            Component.onCompleted: {
                overviewWindow.syncScreenToplevels();
                overviewWindow.syncCardToplevels();
            }
            // Each window's card by WindowModel.keyFor, kept as the Repeater
            // adds and removes them. It changes in place; cardsRevision tells
            // bindings it did.
            readonly property var cards: ({})
            property int cardsRevision: 0
            // A window's card capture, which its workspace thumbnail draws
            // instead of capturing the window a second time.
            function captureItemFor(top) {
                var revision = overviewWindow.cardsRevision;
                var card = overviewWindow.cards[WindowModel.keyFor(top)];
                // A card outside the layout has no size to draw from.
                return card && card.modelData === top && card.inLayout ? card.captureItem : null; // qmllint disable missing-property
            }
            // Whether any card here has a place on screen to fly home to.
            function anyCardLands() {
                for (var index = 0; index < cardRepeater.count; index++) {
                    var card = cardRepeater.itemAt(index);
                    if (card && card.inLayout && card.glideLandingRect()) // qmllint disable missing-property
                        return true;
                }
                return false;
            }
            readonly property string screenWorkspaceLabel: root.activeWorkspaceLabelForScreen(String(modelData.name || ""))
            readonly property string screenScopeLabel: root.workspaceScopeLabelForScreen(String(modelData.name || ""))
            readonly property string swipeOriginWorkspaceLabel: {
                var swipeRevision = root.workspaceSwipeRevision;
                if (!overviewWindow.swipeActiveHere || !root.workspaceSwipe.originWorkspace)
                    return overviewWindow.screenWorkspaceLabel;
                var workspace = root.workspaceSwipe.originWorkspace;
                return root.formatWorkspaceLabel(String(workspace.name || workspace.id || "—"));
            }
            readonly property string adjacentWorkspaceLabel: {
                var workspace = overviewWindow.adjacentWorkspace;
                if (!workspace)
                    return "—";
                return root.formatWorkspaceLabel(String(workspace.name || workspace.id || "—"));
            }
            function emptyMessageFor(workspaceLabel) {
                if (root.filterText)
                    return root.strings.t("overview.empty.noMatches");
                var app = root.overviewMode === "app-windows";
                if (root.workspaceScope === "current")
                    return app
                        ? root.strings.t("overview.empty.appWorkspace").arg(root.appWindowsName).arg(workspaceLabel)
                        : root.strings.t("overview.empty.workspace").arg(workspaceLabel);
                return app ? root.strings.t("overview.empty.app").arg(root.appWindowsName) : root.strings.t("overview.empty.none");
            }

            function focusSettingsCategory() {
                var settings = settingsLayerLoader.item;
                if (settings)
                    settings.focusSettingsCategory(); // qmllint disable missing-property
            }

            // Keeps focus already on a visible settings control; otherwise the category.
            function focusSettings() {
                var settings = settingsLayerLoader.item;
                if (settings && !settings.holdsFocus()) // qmllint disable missing-property
                    settings.focusSettingsCategory(); // qmllint disable missing-property
            }

            function moveSettingsFocus(forward, wrap) {
                var settings = settingsLayerLoader.item;
                if (settings)
                    settings.moveSettingsFocus(forward, wrap); // qmllint disable missing-property
            }

            function focusFirstSettingsControl() {
                var settings = settingsLayerLoader.item;
                if (settings)
                    settings.focusFirstSettingsControl(); // qmllint disable missing-property
            }

            function moveFooterConfirmationFocus(forward, wrap) {
                var settings = settingsLayerLoader.item;
                if (settings)
                    settings.moveFooterConfirmationFocus(forward, wrap); // qmllint disable missing-property
            }

            onAcceptsKeyboardChanged: {
                if (acceptsKeyboard && root.opened)
                    Qt.callLater(root.focusKeyboardSurface);
                if (acceptsKeyboard && root.settingsOpen)
                    Qt.callLater(overviewWindow.focusSettingsCategory);
            }

            Item {
                anchors.fill: parent
                focus: overviewWindow.surfaceActive && !overviewWindow.acceptsKeyboard
                Keys.forwardTo: root.opened && overviewWindow.surfaceActive ? root.overviewKeyboardTargets : []
            }

            Item {
                id: keyCatcher
                width: overviewWindow.layoutWidth
                height: overviewWindow.layoutHeight
                visible: overviewWindow.hasGrid
                focus: overviewWindow.acceptsKeyboard
                enabled: root.opened && overviewWindow.hasGrid
                scale: root.animationStyle === "zoom"
                    ? 0.82 + 0.18 * root.motionProgress
                    : (root.animationStyle === "slide"
                        ? 0.97 + 0.03 * root.motionProgress
                        : (root.animationStyle === "original"
                            ? 0.96 + 0.04 * root.motionProgress
                            : 1))
                transformOrigin: Item.Center
                transform: Translate {
                    x: overviewWindow.layoutWidth * root.slideOffsetFraction * root.slideVector.x
                    y: overviewWindow.layoutHeight * root.slideOffsetFraction * root.slideVector.y
                }
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function (event) {
                    if (root.settingsOpen
                            && !root.footerHideConfirmationOpen
                            && event.key >= Qt.Key_1
                            && event.key <= Qt.Key_6) {
                        root.settingsCategoryIndex = event.key - Qt.Key_1;
                        Qt.callLater(overviewWindow.focusSettingsCategory);
                        event.accepted = true;
                        return;
                    }
                    if (root.handleSettingsNavigation(event))
                        return;
                    root.handleKey(event);
                }

                ColumnLayout {
                    id: overviewColumn
                    readonly property real notchInset: ScreenLayout.notchInset(root.shell && root.shell.bar, overviewWindow.screenName)
                    anchors.fill: parent
                    anchors.margins: Style.spacing.sm
                    anchors.topMargin: overviewColumn.notchInset > 0 ? overviewColumn.notchInset + Style.space(12) : Style.spacing.sm
                    spacing: Style.spacing.md

                    Ui.BorderSurface {
                        id: searchBar
                        opacity: root.glideChrome
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: Math.min(Style.space(760), overviewWindow.layoutWidth - Style.space(48))
                        Layout.preferredHeight: Style.space(48)
                        radius: Style.cornerRadius
                        color: Commons.Color.menu.background
                        borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.foreground, Style.normalBorderWidth)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Style.spacing.xl
                            anchors.rightMargin: Style.spacing.xl
                            spacing: Style.spacing.md
                            Text {
                                text: "⌕"
                                textFormat: Text.PlainText
                                color: Commons.Color.menu.text
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.heading
                            }
                            Text {
                                Layout.fillWidth: true
                                text: root.filterText || (root.overviewMode === "app-windows"
                                    ? root.strings.t("overview.filter.app").arg(root.appWindowsName)
                                    : root.strings.t("overview.filter.all"))
                                textFormat: Text.PlainText
                                color: Commons.Color.menu.text
                                opacity: root.filterText ? 1 : 0.6
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.heading
                                elide: Text.ElideRight
                            }
                            Text {
                                text: root.strings.tn("overview.windowCount", overviewWindow.screenToplevels.length).arg(overviewWindow.screenToplevels.length)
                                textFormat: Text.PlainText
                                color: Commons.Color.menu.text
                                opacity: 0.55
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.bodySmall
                            }

                            ThemeDivider {
                                vertical: true
                                Layout.preferredWidth: implicitWidth
                                Layout.preferredHeight: Style.space(24)
                            }

                            Text {
                                Layout.maximumWidth: Style.space(176)
                                text: searchBar.width < Style.space(640)
                                    ? (root.workspaceScope === "all" ? root.strings.t("overview.scope.allShort") : root.strings.t("workspace.short").arg(overviewWindow.screenWorkspaceLabel))
                                    : overviewWindow.screenScopeLabel
                                textFormat: Text.PlainText
                                color: Commons.Color.accent
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.bodySmall
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            ThemedControl {
                                Layout.preferredWidth: Style.space(34)
                                Layout.preferredHeight: Style.space(24)
                                radius: Math.max(0, Style.cornerRadius - Style.spacing.sm)
                                color: "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "Tab"
                                    textFormat: Text.PlainText
                                    color: Commons.Color.menu.text
                                    font.family: Style.font.menuFamily
                                    font.pixelSize: Style.font.caption
                                }
                            }
                        }
                    }

                    Loader {
                        id: workspaceStripLoader
                        readonly property real availableWidth: workspaceStripLoader.width > 0
                            ? workspaceStripLoader.width
                            : Math.max(0, overviewWindow.layoutWidth - Style.spacing.sm * 2 - Style.space(64) * 2)
                        readonly property real reservedHeight: {
                            if (!root.workspaceStrip || !overviewWindow.hasGrid)
                                return 0;
                            var display = ScreenLayout.named(root.displays, overviewWindow.screenName)
                                || { width: 0, height: 0 };
                            return WorkspaceModel.stripHeight(
                                workspaceStripLoader.availableWidth,
                                root.stripWorkspacesForScreen(overviewWindow.screenName).length,
                                root.newWorkspaceIdForScreen(overviewWindow.screenName) > 0,
                                display.width,
                                display.height,
                                root.displays.length,
                                Style.spacing.md,
                                Style.space(22),
                                Style.space(24),
                                Style.space(84),
                                Style.space(28));
                        }
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(64)
                        Layout.rightMargin: Style.space(64)
                        Layout.preferredHeight: item ? item.implicitHeight : reservedHeight // qmllint disable missing-property
                        // Reserve the strip's exact height immediately so the
                        // grid never shifts, but defer instantiating its
                        // thumbnails and MultiEffect masks until the first
                        // fullscreen frame has swapped (or immediately when
                        // animations are disabled) so animation frames stay
                        // stutter-free.
                        active: root.workspaceStrip && overviewWindow.hasGrid
                            && (overviewWindow.configuredFrameDrawn || Style.reduceMotion)
                        visible: root.workspaceStrip && overviewWindow.hasGrid
                        opacity: root.glideChrome

                        sourceComponent: WorkspaceStrip {
                            controller: root
                            screenName: overviewWindow.screenName
                            wallpaper: wallpaperSource.source
                            captureItemFor: overviewWindow.captureItemFor
                        }
                    }

                    Item {
                        id: overviewArea
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        // Above the footer hints, which an enlarged preview covers.
                        z: 1
                        // The gap leaves room for a hovered card's lift and outline;
                        // more only shrinks the cards on a short display.
                        readonly property real gap: Style.space(32)
                        // Quick Look can cover the search bar, but must clear the notch.
                        readonly property rect previewBounds: Qt.rect(-overviewColumn.x - overviewArea.x,
                            overviewColumn.notchInset - overviewColumn.y - overviewArea.y,
                            overviewWindow.layoutWidth, overviewWindow.layoutHeight - overviewColumn.notchInset)
                        readonly property var windowRatios: {
                            var revision = root.modelRevision;
                            return overviewWindow.screenToplevels.map(function (top) { return root.aspectRatioFor(top); });
                        }
                        readonly property var windowLayout: GridLayout.computeLayout(
                            overviewArea.windowRatios, width, height, overviewArea.gap, Style.spacing.sm, root.windowFooterHeight)
                        readonly property var adjacentWindowRatios: {
                            var revision = root.modelRevision;
                            return overviewWindow.adjacentToplevels.map(function (top) { return root.aspectRatioFor(top); });
                        }
                        readonly property var adjacentWindowLayout: overviewArea.adjacentWindowRatios.length
                            ? GridLayout.computeLayout(overviewArea.adjacentWindowRatios, width, height, overviewArea.gap, Style.spacing.sm, root.windowFooterHeight)
                            : []

                        // Reactive window-space origin of cardLayer in Glide
                        // (where keyCatcher and cardLayer have identity
                        // transforms), avoiding N x mapToItem calls per frame.
                        readonly property point cardLayerOrigin: Qt.point(overviewColumn.x + overviewArea.x, overviewColumn.y + overviewArea.y)

                        Item {
                            id: cardLayer
                            anchors.fill: parent
                            // The original style grows the whole arrangement out of the
                            // top-left corner. A single transform does that without
                            // resizing any card, so no layout, text elision, or layer
                            // texture is redone per frame.
                            scale: root.animationStyle === "original" && root.motionTarget > 0
                                ? root.motionProgress
                                : 1
                            transformOrigin: Item.TopLeft

                            Repeater {
                                id: cardRepeater
                                // Keeps the cards, and their captures, of the
                                // windows that stay.
                                model: ScriptModel {
                                    values: overviewWindow.cardToplevels
                                }
                                onItemAdded: function (index, item) {
                                    overviewWindow.cards[WindowModel.keyFor(item.modelData)] = item; // qmllint disable missing-property
                                }
                                onItemRemoved: function (index, item) {
                                    var key = WindowModel.keyFor(item.modelData); // qmllint disable missing-property
                                    if (overviewWindow.cards[key] === item)
                                        delete overviewWindow.cards[key];
                                }

                                delegate: WindowCard {
                                    controller: root
                                    screenToplevels: overviewWindow.screenToplevels
                                    screenSlots: overviewWindow.screenSlots
                                    adjacentSlots: overviewWindow.adjacentSlots
                                    adjacentWindowLayout: overviewArea.adjacentWindowLayout
                                    swipeActive: overviewWindow.swipeActiveHere
                                    swipeSide: overviewWindow.swipeSide
                                    swipeProgress: overviewWindow.swipeActiveHere ? root.workspaceSwipeProgress : 0
                                    swipePageWidth: overviewWindow.layoutWidth
                                    acceptsKeyboard: overviewWindow.acceptsKeyboard || root.multiMonitorMode === "all-monitors"
                                    workspaceStrip: workspaceStripLoader.item
                                    screenName: overviewWindow.screenName
                                    windowLayout: overviewArea.windowLayout
                                    previewBounds: overviewArea.previewBounds
                                    cardLayerOrigin: overviewArea.cardLayerOrigin
                                    reorderDropTarget: dragHeld && reorderMarker.placement ? root.reorderTarget : null
                                }
                                }

                            // The marker and drop share one prediction. Pointer motion
                            // within the same target leaves the binding untouched.
                            Rectangle {
                                id: reorderMarker
                                readonly property var placement: root.draggedToplevel && root.reorderTarget
                                    ? GridLayout.reorderMarker(overviewArea.windowRatios, overviewArea.windowLayout,
                                        overviewWindow.screenToplevels.indexOf(root.draggedToplevel),
                                        overviewWindow.screenToplevels.indexOf(root.reorderTarget),
                                        overviewArea.width, overviewArea.height, overviewArea.gap,
                                        Style.spacing.sm, root.windowFooterHeight)
                                    : null
                                readonly property bool horizontal: placement !== null
                                    && (placement.side === "top" || placement.side === "bottom")
                                readonly property real thickness: Style.space(4)
                                visible: placement !== null
                                z: 15
                                radius: thickness / 2
                                color: Commons.Color.accent
                                x: !placement ? 0 : (horizontal
                                    ? placement.rect.x + Style.spacing.sm
                                    : (placement.side === "right"
                                        ? placement.rect.x + placement.rect.width + overviewArea.gap / 2
                                        : placement.rect.x - overviewArea.gap / 2) - thickness / 2)
                                y: !placement ? 0 : (horizontal
                                    ? (placement.side === "bottom"
                                        ? placement.rect.y + placement.rect.height + overviewArea.gap / 2
                                        : placement.rect.y - overviewArea.gap / 2) - thickness / 2
                                    : placement.rect.y + Style.spacing.sm)
                                width: !placement ? 0 : (horizontal ? Math.max(0, placement.rect.width - Style.spacing.sm * 2) : thickness)
                                height: !placement ? 0 : (horizontal ? thickness : Math.max(0, placement.rect.height - Style.spacing.sm * 2))
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: overviewWindow.screenToplevels.length === 0
                            text: overviewWindow.emptyMessageFor(overviewWindow.swipeOriginWorkspaceLabel)
                            textFormat: Text.PlainText
                            color: Commons.Color.menu.text
                            opacity: 0.7
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.display
                            layer.enabled: visible
                            layer.effect: BackdropShadow {}
                            transform: Translate {
                                x: overviewWindow.swipeActiveHere ? root.workspaceSwipeProgress * overviewWindow.layoutWidth : 0
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: overviewWindow.swipeActiveHere && overviewWindow.adjacentWorkspace !== null
                                && overviewWindow.adjacentToplevels.length === 0
                            text: overviewWindow.emptyMessageFor(overviewWindow.adjacentWorkspaceLabel)
                            textFormat: Text.PlainText
                            color: Commons.Color.menu.text
                            opacity: 0.7
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.display
                            layer.enabled: visible
                            layer.effect: BackdropShadow {}
                            transform: Translate {
                                x: overviewWindow.swipeActiveHere && overviewWindow.swipeSide !== 0
                                    ? (root.workspaceSwipeProgress - overviewWindow.swipeSide) * overviewWindow.layoutWidth
                                    : 0
                            }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        // On a narrow display the hints give way, so the
                        // Settings link always fits. Not filling keeps the
                        // row centered when there is room.
                        Layout.fillWidth: false
                        Layout.maximumWidth: overviewColumn.width
                        spacing: Style.spacing.xl
                        visible: root.showFooter && overviewWindow.acceptsKeyboard
                        opacity: root.glideChrome
                        // The hints sit on the backdrop, like the floating card footers.
                        layer.enabled: visible && root.glideChrome > 0
                        layer.effect: BackdropShadow {}

                        Text {
                            Layout.fillWidth: true
                            Layout.maximumWidth: implicitWidth
                            elide: Text.ElideRight
                            text: root.workspaceStrip
                                ? root.strings.t("overview.hintsWithWorkspaces")
                                : root.strings.t("overview.hints")
                            textFormat: Text.PlainText
                            color: Commons.Color.menu.text
                            opacity: 0.55
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.bodySmall
                        }

                        Text {
                            id: settingsControl
                            property bool hovered: false
                            text: root.strings.t("overview.settings")
                            textFormat: Text.PlainText
                            color: settingsControl.hovered ? Style.hoverStateColor(Commons.Color.menu.text, Commons.Color.accent) : Commons.Color.menu.text
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.bodySmall
                            font.bold: true

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: settingsControl.hovered = true
                                onExited: settingsControl.hovered = false
                                onClicked: root.openSettings()
                            }
                        }
                    }
                }

                // Load SettingsView by URL so its QML is compiled on demand
                // rather than at shell startup.
                Loader {
                    id: settingsLayerLoader
                    anchors.fill: parent
                    active: root.settingsOpen && overviewWindow.hasGrid && overviewWindow.acceptsKeyboard
                    z: 200
                    function syncSource() {
                        if (active)
                            setSource(Qt.resolvedUrl("SettingsView.qml"), {
                                controller: root,
                                hostWindow: overviewWindow
                            });
                        else
                            source = "";
                    }
                    onActiveChanged: syncSource()
                    Component.onCompleted: syncSource()
                    onLoaded: {
                        if (overviewWindow.acceptsKeyboard)
                            Qt.callLater(overviewWindow.focusSettingsCategory);
                    }
                }

                // Glide's short wait for the captures shows the desktop as it
                // is, with cards that are not visible yet: a click, scroll or
                // hover then is not meant for the overview. Keys still work.
                MouseArea {
                    anchors.fill: parent
                    z: 300
                    enabled: root.glideGateActive
                    acceptedButtons: Qt.AllButtons
                    hoverEnabled: true
                    onWheel: function (wheel) { wheel.accepted = true; }
                }
            }
        }
    }
}
