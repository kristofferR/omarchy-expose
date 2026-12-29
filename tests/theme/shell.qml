import QtQuick
import QtQuick.Layouts
import QtTest as Test
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "Gestures.js" as Gestures
ShellRoot {
    id: test
    property int phase: 0
    WindowBorders { id: windowBorders }
    Test.TestEvent { id: pointer }
    // The plugin's catalogs, in the language check-theme-runtime pins.
    Commons.Translations { id: catalogStrings; directory: Qt.resolvedUrl("i18n") }
    // Wraps every key in «», so text that does not come from the catalogs
    // stands out. %1 and %2 stay, for the arguments the views fill in.
    QtObject {
        id: markedStrings
        function t(key, fallback) { return "«" + key + " %1 %2»"; }
        function tn(key, count, fallback) { return "«" + key + " %1»"; }
    }
    QtObject {
        id: controller
        readonly property alias windowBorders: windowBorders
        property var strings: catalogStrings
        property var manifest: ({ version: "7.1.0" })
        property int settingsCategoryIndex: 0
        property bool settingsOpen: true
        property bool footerHideConfirmationOpen: false
        property bool footerHideAcknowledged: false
        property bool showFooter: true
        property string backgroundMode: "desktop"
        property int effectiveBackgroundBlur: 4
        property int effectiveBackgroundDim: 6
        property bool hotCornerEnabled: false
        property bool hotCornerAllDisplays: false
        property bool hotCornerIgnoreFullscreen: false
        // Three-finger swipe up is taken, and four-finger pinch runs a command.
        // Omarchy's gestures are loaded: its console, menu and three-finger
        // swipe run at home, four fingers down and to the sides are Exposé's
        // in their place, the menu is on three-finger spread too, and a
        // gesture of the user's own is on three-finger pinch.
        property var gestureActions: ({"3-up": "omarchy-console", "4-up": "all-windows", "3-down": "omarchy-menu", "4-down": "app-windows", "3-side": "omarchy-switch-workspace", "4-side": "workspaces", "3-pinch": "off", "4-pinch": "command", "3-spread": "omarchy-menu", "4-spread": "desktop"})
        property var gestureCommands: ({"4-pinch": "omarchy-launch-browser"})
        property var gestureStates: ({"3-up": "taken", "4-up": "on", "3-down": "taken", "4-down": "on", "3-side": "taken", "4-side": "on", "3-pinch": "taken", "4-pinch": "on", "3-spread": "on", "4-spread": "on"})
        property var omarchyGestures: ["3-down", "3-left", "3-right", "3-up", "4-down", "4-left", "4-right"]
        function gestureCell(slot) {
            return Gestures.cell(slot, gestureActions[slot] || "off", gestureStates[slot] || "");
        }
        property var hotCornerActions: ({"top-left": "all-windows", "top-right": "command", "bottom-left": "app-windows", "bottom-right": "desktop"})
        property var hotCornerCommands: ({"top-left": "", "top-right": "omarchy-launch-browser", "bottom-left": "", "bottom-right": ""})
        property int hotCornerDelayPreview: -1
        property int hotCornerDelay: 0
        readonly property int effectiveHotCornerDelay: hotCornerDelayPreview >= 0 ? hotCornerDelayPreview : hotCornerDelay
        property bool pauseWorkspaceSwipes: true
        property bool swipeWorkspacesInOverview: false
        property bool workspaceSwipeGeometryLocked: false
        property string workspaceSwipeGridScreen: ""
        property bool workspaceSwipeChosen: true
        property int workspaceSwipeSpeedPreview: -1
        property int workspaceSwipeSpeed: 50
        readonly property int effectiveWorkspaceSwipeSpeed: workspaceSwipeSpeedPreview >= 0 ? workspaceSwipeSpeedPreview : workspaceSwipeSpeed
        property bool moveCursorToWindow: true
        property bool gestureFollowsFingers: true
        property bool minimizeFloatingOnTiledActivation: false
        property bool closeButton: false
        property string closeButtonSide: "right"
        property string multiMonitorMode: "mirrored"
        property string initialWorkspaceScope: "all"
        property string workspaceLabelStyle: "full"
        property bool specialWorkspaces: true
        property bool workspaceStrip: false
        property bool workspaceDrag: true
        property bool workspaceStripIcons: false
        property int workspaceStripMinimum: 0
        property bool reorderWindows: true
        property bool separateTiming: false
        property string previewPlacement: "in-place"
        property string windowFooterStyle: "floating"
        property string selectionStyle: "outline"
        property bool livePreviews: true
        property string animationStyle: "original"
        property string animationDurationPreviewStyle: ""
        property int animationInDurationPreview: -1
        property int animationOutDurationPreview: -1
        property var slideDirection: ({"in":"left", "out":"left"})
        property var previewToplevel: null
        property var previewExitToplevel: null
        property var selection: null
        property var selectedToplevel: null
        property var hoveredToplevel: null
        property var pointedToplevel: null
        function notePointerOver(top, over) {}
        property var originToplevel: null
        property var closingDeadToplevels: []
        property bool opened: false
        property bool surfaceMounted: false
        property int windowFooterHeight: 40
        property bool motionSettled: true
        property real motionProgress: 1
        property int motionEpoch: 0
        property bool glideMotion: false
        property bool glideGateActive: false
        property var glideLandingTop: null
        function glideStartRectFor(model, screenName) { return null; }
        function glideCaptureWaiting(waiting) {}
        property int previewAnimationDuration: 190
        property int previewAnimationEasing: Easing.OutQuart
        property int previewFadeDuration: 130
        function animationTimingFor(style) { return {"in":190,"out":190,separate:separateTiming}; }
        function focusSettingsItem(item) { item.forceActiveFocus(); return true; }
        function setSetting(name, value) { controller[name] = value; return value; }
        function setHotCornerAction(position, action) {
            var next = Object.assign({}, controller.hotCornerActions);
            next[position] = action;
            controller.hotCornerActions = next;
            return action;
        }
        function setGestureCommand(slot, command) {
            var next = Object.assign({}, controller.gestureCommands);
            next[slot] = command;
            controller.gestureCommands = next;
            return command;
        }
        function setHotCornerCommand(position, command) {
            var next = Object.assign({}, controller.hotCornerCommands);
            next[position] = command;
            controller.hotCornerCommands = next;
            return command;
        }
        function animationInDurationFor(style) { return 190; }
        function animationOutDurationFor(style) { return 190; }
        function aspectRatioFor(model) { return 1.8; }
        function captureSourceFor(model) { return null; }
        function previewRectFor(model, rect) { return rect; }
        function workspaceName(model) { return "1"; }
        function iconFor(model) { return ""; }
        // Two displays for the workspace strip: "left" has workspaces 1 and 2,
        // "right" has 11. Moves the strip asks for are recorded.
        property var displays: [
            { name: "left", x: 0, y: 0, width: 1920, height: 1080 },
            { name: "right", x: 1920, y: 0, width: 1080, height: 1920 }
        ]
        readonly property var stripWorkspaces: ({ left: [{ id: 1, name: "1" }, { id: 2, name: "2" }], right: [{ id: 11, name: "11" }] })
        property var allToplevels: []
        property int modelRevision: 0
        property var moves: []
        property bool dragToWorkspaces: true
        property var draggedToplevel: null
        property var reorderTarget: null
        function stripWorkspacesForScreen(name) { return stripWorkspaces[name] || []; }
        function activeWorkspaceIdForScreen(name) { return name === "right" ? 11 : 1; }
        function newWorkspaceIdForScreen(name) { return name === "right" ? 12 : 3; }
        function toplevelListsEqual(left, right) { return left.length === right.length && left.every(function (item, index) { return item === right[index]; }); }
        function formatWorkspaceLabel(name) { return name; }
        function moveToWorkspace(top, target, screenName) { moves.push(target + " on " + screenName); }
    }
    Window {
        id: window
        visible: true
        width: 1240
        height: 1040
        color: Commons.Color.menu.background
        Rectangle {
            id: canvas
            color: Commons.Color.menu.background
            anchors.fill: parent
            Row {
                id: samples
                x: 40; y: 30; spacing: 20
                ThemedControl { id: normal; width: 200; height: 65; Text { anchors.centerIn: parent; text: "Normal"; color: parent.stateColor } }
                ThemedControl { id: hover; hovered: true; width: 200; height: 65; Text { anchors.centerIn: parent; text: "Hover"; color: parent.stateColor } }
                ThemedControl { id: focus; focused: true; width: 200; height: 65; Text { anchors.centerIn: parent; text: "Focus"; color: parent.stateColor } }
                ThemedControl { id: selected; selected: true; width: 200; height: 65; Text { anchors.centerIn: parent; text: "Selected"; color: parent.stateColor } }
                ThemeDivider { id: divider; vertical: true; width: implicitWidth; height: 65 }
            }
            SettingsView {
                id: settings
                y: 100
                width: parent.width
                height: 800
                controller: controller
                hostWindow: QtObject {
                    property bool acceptsKeyboard: false
                    function focusFirstSettingsControl() {}
                }
            }
            WorkspaceStrip {
                id: strip
                visible: false
                x: 40; y: 30
                width: parent.width - 80
                height: implicitHeight
                controller: controller
                screenName: "left"
                wallpaper: ""
                captureItemFor: function (top) { return null; }
            }
            WindowCard {
                id: card
                modelData: ({address: "a1", title: "Window preview", lastIpcObject: {class: "example"}, workspace: {id:1,name:"1"}})
                controller: controller
                screenToplevels: [modelData]
                screenSlots: ({a1: 0})
                acceptsKeyboard: false
                windowLayout: [Qt.rect(960, 25, 240, 160)]
                previewBounds: Qt.rect(0, 0, 1240, 1040)
            }
        }
    }
    function checkBorderless(item) {
        if ("borderSpec" in item) require(Border.isNone(item.borderSpec), "borderless view component " + item);
        if ("narrow" in item) require(Math.abs(Qt.color(item.borderSpec.color).a - 0.3) < 0.01, "menu alpha applied once without an explicit border color");
        for (var i = 0; i < item.children.length; i++) checkBorderless(item.children[i]);
    }
    function prepareSettingsPage(index) {
        controller.settingsCategoryIndex = index % 6;
        controller.hotCornerEnabled = true;
        controller.animationStyle = "slide";
        controller.separateTiming = true;
        window.width = index < 6 ? 1240 : (index < 12 ? 680 : 480);
        window.height = index < 6 ? 1040 : 760;
        samples.visible = false;
        controller.closingDeadToplevels = [card.modelData];
    }
    TextMetrics { id: labelProbe }
    // A toggle's state label ends before its switch, in either state.
    function checkToggleLabels(item, index) {
        if (!item.visible)
            return;
        if (typeof item.toggled === "function" && typeof item.checked === "boolean") {
            var label = item.children[0], track = item.children[1];
            labelProbe.font = label.font;
            var states = [controller.strings.t("settings.on"), controller.strings.t("settings.off")];
            for (var s = 0; s < states.length; s++) {
                labelProbe.text = states[s];
                require(label.x + labelProbe.advanceWidth <= track.x, "toggle label \"" + states[s] + "\" clears its switch on page " + index);
            }
        }
        for (var i = 0; i < item.children.length; i++)
            checkToggleLabels(item.children[i], index);
    }
    // A wheel notch moves a page at once and as far as Omarchy's lists, and
    // stops at the page's ends.
    function checkSettingsWheel(item, index) {
        var page = item.parent;
        while (!(page instanceof Flickable)) page = page.parent;
        var bottom = Math.max(0, page.contentHeight - page.height);
        var notch = Style.space(40) * 3;
        var wheel = function (delta) {
            pointer.mouseWheel(page, page.width / 2, page.height / 2, Qt.NoButton, Qt.NoModifier, 0, delta, -1);
        };
        page.contentY = 0;
        wheel(-120);
        require(Math.abs(page.contentY - Math.min(bottom, notch)) < 1, "a wheel notch scrolls page " + index + " by " + notch + ", not " + page.contentY);
        wheel(-120 * 100);
        require(Math.abs(page.contentY - bottom) < 1, "the wheel stops at the bottom of page " + index);
        wheel(120 * 100);
        require(page.contentY === 0, "the wheel stops at the top of page " + index);
    }
    function checkSettingsPage(index) {
        checkToggleLabels(settings, index);
        var items = settings.settingsFocusItems();
        // Page 3 skips the strip controls while the strip is off.
        // Page 4: category, enable, four corner actions, top right's command,
        // all displays, ignore fullscreen, delay, then nine gesture actions
        // (three-finger pinch is in use), four-finger pinch's command, swipe
        // between workspaces in Exposé, the pause of Omarchy's workspace
        // swipe, and the swipe speed.
        // Page 5 ends with the gestures-follow-fingers toggle.
        // The wide layout ends every page with the sidebar's three links.
        var links = index < 6 ? 3 : 0;
        var expectedCounts = [5, 8, 3, 5, 23, 9];
        require(items.length === expectedCounts[index % 6] + links, "focusable controls on page " + index);
        settings.focusSettingsCategory();
        require(items[0].activeFocus, "category focus on page " + index);
        require(settings.holdsFocus(), "settings report their own focus on page " + index);
        if (index === 0) {
            canvas.forceActiveFocus();
            require(!settings.holdsFocus(), "focus outside settings is not theirs");
            settings.focusSettingsCategory();
        }
        for (var i = 1; i < items.length; i++) {
            settings.moveSettingsFocus(true, false);
            require(items[i].activeFocus, "forward focus on page " + index + " control " + i);
            var page = items[i].parent;
            while (page && !(page instanceof Flickable)) page = page.parent;
            if (i >= items.length - links) {
                var link = items[i].mapToItem(settings, 0, 0), category = items[0].mapToItem(settings, 0, 0);
                require(page === null && link.x >= category.x && link.x + items[i].width <= category.x + items[0].width,
                    "link fits the sidebar on page " + index);
                continue;
            }
            require(page !== null, "control belongs to a scrollable page");
            var point = items[i].mapToItem(page, 0, 0);
            require(point.y >= -1 && point.y + items[i].height <= page.height + 1, "focused control is visible on page " + index);
            require(point.x >= -1 && point.x + items[i].width <= page.width + 1, "control fits page width " + index);
        }
        checkSettingsWheel(items[1], index);
        settings.moveSettingsFocus(true, true);
        require(items[0].activeFocus, "Tab wraps to the category on page " + index);
        settings.moveSettingsFocus(false, true);
        require(items[items.length - 1].activeFocus, "Backtab wraps to the last control on page " + index);
        if (index % 6 === 3) {
            controller.workspaceStrip = true;
            var minimum = settings.settingsFocusItems()[7];
            minimum.edited(5);
            require(minimum.value === 5 && controller.workspaceStripMinimum === 0, "preview slots without saving");
            minimum.canceled();
            require(minimum.value === 0, "cancel restores the saved minimum");
            minimum.commitKeyboardValue(7);
            require(controller.workspaceStripMinimum === 7, "commit the minimum");
            controller.workspaceStripMinimum = 0;
            controller.workspaceStrip = false;
        }
        if (index % 6 === 4) {
            controller.hotCornerEnabled = false;
            require(settings.settingsFocusItems().length === 15 + links, "disabled hot corner controls are skipped, gestures stay");
            controller.hotCornerEnabled = true;
            // The speed belongs to the swipe between workspaces.
            controller.workspaceSwipeChosen = false;
            require(settings.settingsFocusItems().length === 22 + links, "the swipe speed is skipped without a swipe to set");
            controller.workspaceSwipeChosen = true;
        }
        if (index % 6 === 5) {
            controller.separateTiming = false;
            require(settings.settingsFocusItems().length === 7 + links, "linked Slide hides separate controls");
            controller.animationStyle = "original";
            require(settings.settingsFocusItems().length === 6 + links, "non-Slide hides directions");
            controller.animationStyle = "slide";
            controller.separateTiming = true;
        }
        settings.focusFirstSettingsControl();
    }
    // A point of the strip over a drop target: a display's name, a workspace
    // id, or "new".
    function stripPoint(wanted) {
        for (var y = 4; y < strip.height; y += 8) {
            for (var x = 0; x < strip.width; x += 8) {
                if ((strip.displayAt(strip, x, y) || strip.targetAt(strip, x, y)) === wanted)
                    return Qt.point(x, y);
            }
        }
        require(false, "the strip has a drop target for " + wanted);
    }
    function dragOverStrip(wanted) {
        var point = stripPoint(wanted);
        strip.dragTo(strip, point.x, point.y);
    }
    function prepareStrip() {
        window.width = 1240;
        settings.visible = false;
        strip.visible = true;
        controller.settingsOpen = false;
        card.workspaceStrip = strip;
        controller.closingDeadToplevels = [];
        card.screenToplevels = [card.modelData, {address: "a2"}];
        card.windowLayout = [Qt.rect(960, 230, 240, 160), Qt.rect(680, 230, 240, 160)];
    }
    function checkStripDrops() {
        var top = card.modelData;
        require(strip.shownScreenName === "left" && strip.workspaces.length === 2, "the strip opens on its own display");
        dragOverStrip("right");
        require(strip.dropDisplay === "right" && strip.dropTarget === null, "a display tile is a drop target");
        strip.endDrag(top);
        require(controller.moves.join() === "11 on right", "a drop on a display moves to its active workspace");
        require(strip.shownScreenName === "left", "a quick drop leaves the strip on its display");
        dragOverStrip(2);
        require(strip.dropTarget === 2 && strip.dropDisplay === "", "a workspace is a drop target");
        strip.endDrag(null);
        require(controller.moves.length === 1 && strip.dropTarget === null, "a cancelled drag moves nothing");
        // Drag across the top row, then up to the display selector.
        pointer.mousePress(canvas, 1080, 300, Qt.LeftButton, Qt.NoModifier, 5);
        pointer.mouseMove(canvas, 800, 231, 5, Qt.LeftButton, Qt.NoModifier);
        require(controller.reorderTarget && card.dragScale === card.pickupScale, "no shrinking over a reorder target");
        pointer.mouseMove(canvas, 800, 229, 5, Qt.LeftButton, Qt.NoModifier);
        require(!controller.reorderTarget && Math.abs(card.dragScale - card.pickupScale) < 0.01,
            "crossing the reorder edge keeps the current pickup frame");
        pointer.mouseMove(canvas, 600, (231 + strip.y + strip.height) / 2, 5, Qt.LeftButton, Qt.NoModifier);
        require(Math.abs(card.stripApproach - 0.5) < 0.02 && card.dragScale < card.pickupScale, "shrink immediately halfway to the strip");
        var point = stripPoint("right");
        pointer.mouseMove(strip, point.x, point.y, 5, Qt.LeftButton, Qt.NoModifier);
        require(strip.dropDisplay === "right" && card.stripApproach === 1, "a fast drag reaches the strip at full shrink");
    }
    function checkStripHold() {
        var top = card.modelData;
        require(strip.shownScreenName === "right" && strip.workspaces.length === 1, "holding a card over a display shows its workspaces");
        require(Math.abs(card.width * card.dragScale - Style.space(96)) < 0.01, "portrait thumbnails keep the drag readable");
        var point = stripPoint(11);
        pointer.mouseRelease(strip, point.x, point.y, Qt.LeftButton, Qt.NoModifier, 5);
        require(!card.dragging && card.stripApproach === 0, "release clears the strip approach");
        dragOverStrip("new");
        strip.endDrag(top);
        require(controller.moves.slice(1).join() === "11 on right,new on right", "drops land on the shown display");
        controller.displays = controller.displays.slice(0, 1);
        require(strip.shownScreenName === "left" && strip.displayRowHeight === 0, "an unplugged display hands the strip back, without a display row");
    }
    property var savedCardRect: Qt.rect(0, 0, 1, 1)
    property int latchedGlideW: 0
    // A card in Glide's flight, without a capture frame: it grows in place,
    // faded, with its titles hidden, and is untouched once landed.
    function startGlideCardCheck() {
        controller.glideMotion = true;
        controller.motionSettled = false;
        controller.motionProgress = 0.5;
        controller.motionEpoch++;
        require(card.glideRect !== null, "Glide places a card in flight");
        require(Math.abs(card.glideRect.width - card.glideFinal.width * 0.95) < 0.01, "a window off screen grows in place");
        require(card.glideChrome === 0 && card.opacity < 1, "titles and an off-screen card wait while in flight");
        controller.motionProgress = 1;
        controller.motionSettled = true;
        require(card.glideRect === null && card.glideChrome === 1 && card.opacity === 1, "a landed card is left as it was");
        // Latch physical texture pixels during flight, retain them on settle,
        // then enlarge the card (as filtering does) for the next layout polish.
        controller.opened = true;
        controller.motionSettled = false;
        controller.motionProgress = 0.5;
        card.glideStart = { x: 0, y: 0, width: 1200, height: 800 };
        card.syncGlideTextureSize();
        latchedGlideW = card.glideTextureSize.width;
        require(latchedGlideW > 0 && card.glideTextureSize.height > 0, "Glide latches physical texture pixels in flight");
        controller.motionProgress = 1;
        controller.motionSettled = true;
        require(card.glideTextureSize.width === latchedGlideW && card.effectiveGlideTextureSize.width === latchedGlideW,
            "settled Glide card retains latched pixel size for close");
        savedCardRect = card.packedRect;
        var frame = card.captureItem.parent;
        require(Math.abs(frame.width - Math.round(frame.width)) > 0.01
            || Math.abs(frame.height - Math.round(frame.height)) > 0.01,
            "previewFrame has a fractional dimension for capture alignment check");
        var modes = ["mirrored", "all-monitors"];
        for (var m = 0; m < modes.length; m++) {
            controller.multiMonitorMode = modes[m];
            var tl = card.captureItem.mapToItem(frame, 0, 0);
            var br = card.captureItem.mapToItem(frame, card.captureItem.width, card.captureItem.height);
            require(Math.abs(tl.x) < 0.001 && Math.abs(tl.y) < 0.001
                && Math.abs(br.x - frame.width) < 0.001 && Math.abs(br.y - frame.height) < 0.001,
                "capture fills fractional previewFrame exactly in " + modes[m] + " mode");
        }
        controller.multiMonitorMode = "mirrored";
        controller.opened = false;
        controller.motionSettled = false;
        card.glideStart = { x: 0, y: 0, width: 1200, height: 800 };
        controller.motionProgress = 0.0005;
        require(!card.glideHidden && card.opacity === 1, "closing Glide card stays visible until progress reaches 0");
        controller.motionProgress = 0;
        require(card.glideHidden && card.opacity === 0, "closing Glide card hides once progress reaches 0");
        controller.opened = true;
        controller.motionProgress = 1;
        controller.motionSettled = true;
        card.packedRect = Qt.rect(0, 0, 1600, 1000);
    }
    function checkGlideCard() {
        require(card.effectiveGlideTextureSize.width === 0 && card.effectiveGlideTextureSize.height === 0,
            "enlarging a settled card (e.g. via filter) drops the latched size instead of multiplying it");
        card.packedRect = savedCardRect;
        controller.previewToplevel = card.modelData;
        require(card.effectiveGlideTextureSize.width === 0 && card.effectiveGlideTextureSize.height === 0,
            "Quick Look uses natural layer resolution rather than latched Glide pixels");
        controller.previewToplevel = null;
        controller.glideMotion = false;
        require(card.glideTextureSize.width === 0 && card.glideTextureSize.height === 0,
            "leaving Glide while open clears latched texture pixels");
        controller.closingDeadToplevels = [card.modelData];
        require(card.closingDead === true && card.visible === false, "a window destroyed during close marks and hides only its card");
        controller.closingDeadToplevels = [];
        require(!card.closingDead && card.visible, "clearing closingDeadToplevels restores the card");
        card.glideStart = null;
        controller.opened = false;
    }
    function checkWorkspaceSwipeCard() {
        var origRect = Qt.rect(960, 25, 240, 160);
        var nextRect = Qt.rect(100, 50, 400, 300);
        var savedSlots = card.screenSlots;
        var savedLayout = card.windowLayout;
        card.screenName = "left";
        controller.workspaceSwipeGridScreen = "left";
        controller.workspaceSwipeGeometryLocked = true;
        card.swipePageWidth = 1000;
        card.swipeActive = true;
        card.swipeSide = -1;
        card.swipeProgress = -0.5;
        // 1. Outgoing card on current page translates left by p * W.
        card.screenSlots = ({ a1: 0 });
        card.windowLayout = [origRect];
        card.adjacentSlots = ({});
        card.adjacentWindowLayout = [];
        require(card.inLayout === true && card.swipeSlot === -1 && card.visible === true, "outgoing swipe card stays inLayout and visible");
        require(Math.abs(card.swipeTranslateX - (-500)) < 0.001, "outgoing swipe card translates by p * W");
        // 2. Incoming card keeps inLayout false (no WorkspaceStrip capture churn),
        //    takes adjacent rect with geometry Behavior disabled, and slides in from +W.
        card.screenSlots = ({});
        card.adjacentSlots = ({ a1: 0 });
        card.adjacentWindowLayout = [nextRect];
        require(card.inLayout === false && card.swipeSlot === 0 && card.swipeVisible === true && card.visible === true, "incoming swipe card is visible without flipping inLayout");
        require(Math.abs(card.x - nextRect.x) < 0.001 && Math.abs(card.width - nextRect.width) < 0.001, "incoming swipe card snaps to adjacent rect while locked");
        require(Math.abs(card.swipeTranslateX - 500) < 0.001, "incoming swipe card translates by (p - swipeSide) * W");
        // 3. Pinned window present on both pages interpolates its rect with zero translate.
        card.screenSlots = ({ a1: 0 });
        card.windowLayout = [origRect];
        card.adjacentSlots = ({ a1: 0 });
        card.adjacentWindowLayout = [nextRect];
        require(card.inLayout === true && card.swipeSlot === 0 && card.visible === true, "pinned swipe card sees both slots");
        require(Math.abs(card.swipeTranslateX) < 0.001, "pinned swipe card stays stationary in translate");
        require(Math.abs(card.x - 530) < 0.001 && Math.abs(card.width - 320) < 0.001, "pinned swipe card interpolates rect at p = -0.5");
        // Clean up.
        card.swipeActive = false;
        card.swipeSide = 0;
        card.swipeProgress = 0;
        card.adjacentSlots = ({});
        card.adjacentWindowLayout = [];
        card.screenSlots = savedSlots;
        card.windowLayout = savedLayout;
        card.screenName = "";
        controller.workspaceSwipeGeometryLocked = false;
        controller.workspaceSwipeGridScreen = "";
    }
    // Visible text of item and its children that did not come from the
    // catalogs: anything without «» other than numbers, units, and symbols,
    // and other than the window's own title and app, which are data.
    function untranslatedText(item, found) {
        if (!item.visible)
            return found;
        var texts = [];
        if ("textFormat" in item && typeof item.text === "string")
            texts.push(item.text);
        if (typeof item.placeholderText === "string")
            texts.push(item.placeholderText);
        for (var t = 0; t < texts.length; t++) {
            var text = texts[t].trim();
            if (text && text.indexOf("«") === -1 && !/^[\d\s.,%+–·✓▾✕⌕←↑↓→-]*(px|ms)?$/.test(text)
                    && ["Window preview", "example", "omarchy-launch-browser"].indexOf(text) === -1)
                found.push(text);
        }
        for (var i = 0; i < item.children.length; i++)
            untranslatedText(item.children[i], found);
        return found;
    }
    // Every view reads its text from the catalogs, and the pinned language's
    // catalog is the one loaded.
    function checkTranslations() {
        var language = Quickshell.env("EXPOSE_TEST_LANGUAGE");
        require(catalogStrings.language === language, "the check runs in " + language);
        require(catalogStrings.t("settings.title") !== "settings.title", "the " + language + " catalog loads");
        controller.strings = markedStrings;
        window.width = 1240;
        window.height = 1040;
        settings.visible = true;
        for (var index = 0; index < 6; index++) {
            controller.settingsCategoryIndex = index;
            var found = untranslatedText(settings, []).concat(untranslatedText(card, []));
            require(found.length === 0, "text outside the catalogs on settings page " + index + ": " + JSON.stringify(found));
        }
        controller.footerHideConfirmationOpen = true;
        var dialog = untranslatedText(settings, []);
        require(dialog.length === 0, "text outside the catalogs in the hide footer dialog: " + JSON.stringify(dialog));
        controller.footerHideConfirmationOpen = false;
        controller.strings = catalogStrings;
    }
    function finish() {
        checkGlideCard();
        checkTranslations();
        console.log("PASS: real shell theme tokens, views, compositor window borders, gradients, per-side widths, alpha, zero borders, live reload, settings layout and focus navigation, workspace strip drops, translations");
        Qt.quit();
    }
    function require(condition, message) {
        if (!condition) { console.error("FAIL: " + message); Qt.quit(); throw Error(message); }
    }
    function compositorBorders(width, active, inactive) {
        windowBorders.applySnapshot([
            JSON.stringify({option: "general:border_size", int: width}),
            JSON.stringify({option: "general:col.active_border", gradient: active}),
            JSON.stringify({option: "general:col.inactive_border", gradient: inactive})
        ].join("\n\n"));
    }
    Timer {
        id: testTimer
        interval: 350
        running: true
        repeat: true
        onTriggered: {
            if (test.phase === 0) {
                Commons.Color.loadUserShell("");
                Commons.Color.loadShell('[menu]\nbackground = "#18202b"\ntext = "#eff5ff"\nborder = "#ff6600 #44bbff 45deg"\nborder-width = "2 4 6 8"\nborder-alpha = 0.7\nscrim = "#101a20"\nscrim-alpha = 0.2\n[controls]\nnormal-color = "#b6dfff"\nnormal-fill-alpha = 0.12\nnormal-border = "#ff000080 #00ff0080 90deg"\nnormal-border-width = "1 2 3 4"\nnormal-border-width-left = 0\nnormal-border-alpha = 0.5\nhover-cursor-border-width = 0\nfocus-border-width = 0\nselected-border-width = 0\n[font]\nbase-size = 14\n[spacing]\ncontrol-height = 35\n');
                Style.cornerRadius = 12;
                compositorBorders(2, "ff4a9a68 ff44bbff 45deg", "aa595959 0deg");
                test.phase++;
            } else if (test.phase === 1) {
                require(normal.borderTop === 1 && normal.borderRight === 2 && normal.borderBottom === 3 && normal.borderLeft === 0, "per-side widths");
                require(normal.usesOverlayBorder && normal.borderSpec.gradient.enabled, "gradient renderer");
                require(Math.abs(normal.color.a - 0.12) < 0.01, "normal fill alpha");
                require(Math.abs(Qt.color(normal.borderSpec.gradient.colors[0]).a - 0.25) < 0.01, "border alpha");
                require(Border.isNone(hover.borderSpec) && Border.isNone(focus.borderSpec) && Border.isNone(selected.borderSpec), "zero state widths");
                require(card.outlineSpec.widths.left === 2, "idle window keeps compositor width");
                require(Math.abs(Qt.color(card.outlineSpec.color).a - 170 / 255) < 0.01, "inactive compositor alpha");
                require(card.color.a === 0 && Border.isNone(card.borderSpec), "floating footer leaves the card surface transparent");
                card.hovered = true;
                require(card.outlineSpec.widths.left === 2 && card.outlineSpec.gradient.enabled, "hover uses active compositor gradient without doubling width");
                require(card.outlineSpec.gradient.angle === 45 && Qt.color(card.outlineSpec.gradient.colors[0]).r === Qt.color("#4a9a68").r, "ARGB conversion and angle");
                card.hovered = false;
                controller.selection = card.modelData;
                card.acceptsKeyboard = true;
                require(card.outlineSpec.widths.top === 2 && card.outlineSpec.gradient.enabled, "keyboard selection keeps window border despite zero control borders");
                controller.selectionStyle = "lift";
                require(card.lifted && card.outlineSpec.widths.top === 3 && card.outlineSpec.gradient.enabled, "Lift rings and raises the selection");
                controller.selection = null;
                card.hovered = true;
                require(!card.lifted, "Lift does not raise a hovered window");
                require(!card.outlineSpec.gradient.enabled && card.outlineSpec.widths.top === 2, "Lift leaves a hovered window with the inactive border");
                card.hovered = false;
                controller.selection = card.modelData;
                controller.selectionStyle = "outline";
                windowBorders.applySnapshot("not json");
                compositorBorders(-1, "ff000000", "ff000000");
                compositorBorders(4, "invalid", "ff000000");
                require(card.outlineSpec.widths.top === 2, "invalid queries preserve last compositor state");
                require(normal.radius === 12 && Style.font.baseSize === 14 && Style.spacing.controlHeight === 35, "radius font and spacing");
                if (Quickshell.env("EXPOSE_THEME_OUTPUT_DIR"))
                    canvas.grabToImage(function(result) { result.saveToFile(Quickshell.env("EXPOSE_THEME_OUTPUT_DIR") + "/theme-dark.png"); });
                test.phase++;
            } else if (test.phase === 2) {
                Commons.Color.loadShell('[menu]\nbackground = "#f1f5fa"\ntext = "#172331"\nborder-width = 0\nborder-alpha = 0.3\n[controls]\nnormal-border-width = 0\nhover-cursor-border-width = 0\nfocus-border-width = 0\nselected-border-width = 0\nnormal-color = "#172331"\nnormal-fill-alpha = 0\nhover-cursor-color = "#365ca0"\nhover-cursor-fill-alpha = 0.1\nfocus-color = "#365ca0"\nfocus-fill-alpha = 0.1\nselected-color = "#1a6380"\nselected-fill-alpha = 0.15\n');
                Style.cornerRadius = 0;
                test.phase++;
            } else if (test.phase === 3) {
                require(normal.border.width === 0 && !normal.usesOverlayBorder, "borderless normal");
                require(card.outlineSpec.widths.top === 2, "borderless controls do not remove window borders");
                require(divider.width === 0, "borderless divider");
                require(normal.radius === 0 && normal.color.a === 0, "square transparent controls");
                checkBorderless(settings);
                checkBorderless(samples);
                compositorBorders(0, "0 0deg", "0 0deg");
                require(Border.isNone(card.outlineSpec) && Qt.color(card.outlineSpec.color).a === 0, "compositor zero width and transparent colors are respected");
                compositorBorders(3, "ff224466 0deg", "aa595959 0deg");
                require(card.outlineSpec.widths.top === 3 && !card.outlineSpec.gradient.enabled, "live compositor change replaces prior gradient and width");
                if (Quickshell.env("EXPOSE_THEME_OUTPUT_DIR"))
                    canvas.grabToImage(function(result) { result.saveToFile(Quickshell.env("EXPOSE_THEME_OUTPUT_DIR") + "/theme-light.png"); });
                test.phase++;
            } else if (test.phase === 4) {
                checkWorkspaceSwipeCard();
                prepareSettingsPage(0);
                test.phase++;
            } else if (test.phase >= 5 && test.phase <= 22) {
                var index = test.phase - 5;
                checkSettingsPage(index);
                if (Quickshell.env("EXPOSE_THEME_OUTPUT_DIR")) {
                    var path = Quickshell.env("EXPOSE_THEME_OUTPUT_DIR") + "/settings-" + index + ".png";
                    testTimer.stop();
                    canvas.grabToImage(function(result) {
                        result.saveToFile(path);
                        if (index < 17) prepareSettingsPage(index + 1);
                        testTimer.start();
                    });
                } else if (index < 17) {
                    prepareSettingsPage(index + 1);
                }
                test.phase++;
            } else if (test.phase === 23) {
                prepareStrip();
                test.phase++;
            } else if (test.phase === 24) {
                checkStripDrops();
                test.phase++;
            } else if (test.phase === 25) {
                // The hold takes longer than one tick.
                test.phase++;
            } else if (test.phase === 26) {
                checkStripHold();
                startGlideCardCheck();
                test.phase++;
            } else if (test.phase === 27) {
                finish();
            }
        }
    }
}
