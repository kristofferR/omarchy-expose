import QtQuick
import QtTest
import "../WorkspaceModel.js" as WorkspaceModel

TestCase {
    name: "WorkspaceModel"

    function test_stripListsThisMonitorsNumberedWorkspacesInOrder() {
        var left = {name: "DP-1"};
        var right = {name: "DP-2"};
        var workspaces = [
            {id: 13, monitor: right},
            {id: 2, monitor: left},
            {id: 11, monitor: right},
            {id: -98, name: "special:minimized", monitor: right},
            {id: 12, monitor: null}
        ];
        compare(WorkspaceModel.stripWorkspaces(workspaces, "DP-2").map(function (workspace) { return workspace.id; }), [11, 13]);
        compare(WorkspaceModel.stripWorkspaces(workspaces, "DP-1").length, 1);
    }

    function test_addedWorkspacesJoinTheStripUntilTheyExist() {
        var monitor = {name: "DP-2"};
        var real = [{id: 1, monitor: monitor}, {id: 3, monitor: monitor}];
        var added = [WorkspaceModel.placeholder(4, "DP-2"), WorkspaceModel.placeholder(3, "DP-2"),
            WorkspaceModel.placeholder(14, "HDMI-A-1")];
        var strip = WorkspaceModel.withPlaceholders(real, added, "DP-2");
        compare(strip.map(function (workspace) { return workspace.id; }), [1, 3, 4]);
        compare(strip[1], real[1]);
        compare(strip[2], added[0]);
    }

    function test_blockComesFromOmarchyStateElseActiveWorkspace() {
        var state = "0\tDP-2\tSamsung LC49G95T\n1\tHDMI-A-1\tDell U2720Q\n";
        compare(WorkspaceModel.blockFor(state, "HDMI-A-1", 3), 1);
        compare(WorkspaceModel.blockFor(state, "DP-2", 14), 0);
        // A monitor Omarchy has not recorded, or no state file at all.
        compare(WorkspaceModel.blockFor(state, "DP-3", 24), 2);
        compare(WorkspaceModel.blockFor("", "DP-3", 0), 0);
        compare(WorkspaceModel.slotId(1, 10), 20);
    }

    function test_newWorkspaceFollowsTheHighestElseFillsAGap() {
        compare(WorkspaceModel.newWorkspaceId([1, 2, 4, 15], 0), 5);
        compare(WorkspaceModel.newWorkspaceId([12], 1), 13);
        compare(WorkspaceModel.newWorkspaceId([], 1), 11);
        compare(WorkspaceModel.newWorkspaceId([1, 2, 3, 4, 6, 7, 8, 9, 10], 0), 5);
        compare(WorkspaceModel.newWorkspaceId([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 0), -1);
    }

    function test_numberRowPicksSlotsOnAnyLayout() {
        compare(WorkspaceModel.slotForKey(Qt.Key_1, 10), 1);
        compare(WorkspaceModel.slotForKey(Qt.Key_0, 19), 10);
        // AZERTY's unshifted number row types symbols at the same positions.
        compare(WorkspaceModel.slotForKey(Qt.Key_Ampersand, 10), 1);
        compare(WorkspaceModel.slotForKey(Qt.Key_7, 0), 7);
        compare(WorkspaceModel.slotForKey(Qt.Key_A, 38), 0);
    }

    function test_thumbnailStacksLikeTheScreen() {
        var tiledRecent = WorkspaceModel.stackLevel({focusHistoryID: 0});
        var tiledOld = WorkspaceModel.stackLevel({focusHistoryID: 4});
        var floatingOld = WorkspaceModel.stackLevel({floating: true, focusHistoryID: 9});
        var fullscreen = WorkspaceModel.stackLevel({fullscreen: 1, focusHistoryID: 20});
        verify(tiledRecent > tiledOld);
        verify(floatingOld > tiledRecent);
        verify(fullscreen > floatingOld);
    }

    function test_thumbnailSkipsHiddenGroupMembers() {
        var tops = [
            {address: "a1", workspace: {id: 3}, lastIpcObject: {}},
            {address: "a2", workspace: {id: 3}, lastIpcObject: {hidden: true}},
            {address: "a3", workspace: {id: 4}, lastIpcObject: {}},
            {address: "a4", workspace: {id: -98, name: "special:scratchpad"}, lastIpcObject: {}}
        ];
        var byWorkspace = WorkspaceModel.windowsByWorkspace(tops);
        compare(byWorkspace[3], [tops[0]]);
        compare(byWorkspace[4], [tops[2]]);
        compare(byWorkspace[-98], undefined);
        // The overview's copy is read in place of a window's own, and a window
        // it does not have yet is shown.
        compare(WorkspaceModel.windowsByWorkspace(tops, {a2: {}})[3], [tops[0], tops[1]]);
        compare(WorkspaceModel.windowsByWorkspace(tops, {a1: {hidden: true}})[3], [tops[1]]);
    }

    function test_stripHeightMatchesDisplayRowAndShrinkingThumbnails() {
        // Single display with plenty of width clamps thumbnails at maxHeight.
        compare(WorkspaceModel.stripHeight(1600, 3, true, 1920, 1080, 1, 12, 22, 24, 84, 28), 84 + 22);
        // Multi-display adds the display selector row height + gap.
        compare(WorkspaceModel.stripHeight(1600, 3, true, 1920, 1080, 2, 12, 22, 24, 84, 28), 28 + 12 + 84 + 22);
        // Very narrow width shrinks thumbnails down to minHeight.
        compare(WorkspaceModel.stripHeight(120, 6, true, 1920, 1080, 1, 12, 22, 24, 84, 28), 24 + 22);
        // Zero workspaces and no add tile keeps maxHeight.
        compare(WorkspaceModel.stripHeight(1600, 0, false, 0, 0, 1, 12, 22, 24, 84, 28), 84 + 22);
    }
    function test_minimumSlotsShowAsPlaceholdersUntilTheyExist() {
        var cache = {};
        var real = [
            {id: 12, name: "12", monitor: {name: "DP-2"}},
            {id: 17, name: "17", monitor: {name: "DP-2"}}
        ];
        var minimum = WorkspaceModel.minimumPlaceholders(5, 1, "DP-2", cache);
        compare(minimum.map(function (w) { return w.id; }), [11, 12, 13, 14, 15]);
        verify(minimum[0].placeholder);
        // The same objects come back, so thumbnails are kept.
        compare(WorkspaceModel.minimumPlaceholders(5, 1, "DP-2", cache)[2], minimum[2]);
        // Existing workspaces win, and a slot added with + is not listed twice.
        var added = [WorkspaceModel.placeholder(13, "DP-2")];
        var strip = WorkspaceModel.withPlaceholders(real, minimum.concat(added), "DP-2");
        compare(strip.map(function (w) { return w.id; }), [11, 12, 13, 14, 15, 17]);
        compare(strip[1], real[0]);
        // 0 shows nothing extra, and the count stays within a block.
        compare(WorkspaceModel.minimumPlaceholders(0, 0, "DP-2", cache).length, 0);
        compare(WorkspaceModel.minimumPlaceholders(25, 0, "DP-2", cache).length, 10);
    }

    function test_stripApproachRisesSmoothlyToTheStrip() {
        compare(WorkspaceModel.stripApproach(500, 100, 200), 0);
        compare(WorkspaceModel.stripApproach(300, 100, 200), 0);
        compare(WorkspaceModel.stripApproach(200, 100, 200), 0.5);
        compare(WorkspaceModel.stripApproach(100, 100, 200), 1);
        compare(WorkspaceModel.stripApproach(40, 100, 200), 1);
        verify(WorkspaceModel.stripApproach(150, 100, 200) > 0.5);
    }
}
