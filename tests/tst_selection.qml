import QtQuick
import QtTest
import "../WindowModel.js" as WindowModel

TestCase {
    name: "Selection"

    readonly property var a: ({title: "a"})
    readonly property var b: ({title: "b"})
    readonly property var c: ({title: "c"})

    function test_emptyListSelectsNothing() {
        compare(WindowModel.selectionFor([], a, b), null);
    }

    function test_singleWindowIsSelectedWhateverWasChosen() {
        compare(WindowModel.selectionFor([a], null, null), a);
    }

    function test_chosenWindowWinsWhileListed() {
        compare(WindowModel.selectionFor([a, b, c], c, a), c);
    }

    function test_unlistedChoiceFallsBackToOrigin() {
        compare(WindowModel.selectionFor([a, b], c, b), b);
    }

    function test_unlistedChoiceAndOriginFallBackToFirst() {
        compare(WindowModel.selectionFor([b, c], a, a), b);
    }

    // Closing a window listed before the chosen one must not move the
    // selection onto its neighbour, as a stored index did.
    function test_closingAnEarlierWindowKeepsTheChoice() {
        compare(WindowModel.selectionFor([b, c], c, null), c);
    }

    function test_closingTheChosenWindowSelectsTheOneInItsPlace() {
        compare(WindowModel.successorFor([a, b, c], [a, c], b), c);
    }

    function test_closingTheLastChosenWindowSelectsTheNewLast() {
        compare(WindowModel.successorFor([a, b, c], [a, b], c), b);
    }

    function test_closingAnotherWindowKeepsTheChoice() {
        compare(WindowModel.successorFor([a, b, c], [b, c], c), c);
    }

    function test_minimizedFloatsDoNotGlideBack() {
        var workspace = {id: 11, name: "11"};
        var tile = {workspace: workspace, floating: false, pid: 10};
        var floater = {workspace: workspace, floating: true, pid: 20};
        verify(WindowModel.willMinimizeForTiledActivation(floater, tile, -1));
        floater.pinned = true;
        verify(!WindowModel.willMinimizeForTiledActivation(floater, tile, -1));
        floater.pinned = false;
        floater.pid = 10;
        verify(!WindowModel.willMinimizeForTiledActivation(floater, tile, -1));
        floater.pid = 20;
        floater.class = "Xdg-desktop-portal-gtk";
        verify(!WindowModel.willMinimizeForTiledActivation(floater, tile, -1));
        floater.class = "terminal";
        floater.workspace = {id: 12, name: "12"};
        verify(!WindowModel.willMinimizeForTiledActivation(floater, tile, -1));
        tile.workspace = {name: "special:minimized"};
        verify(WindowModel.willMinimizeForTiledActivation(floater, tile, 12));
        tile.floating = true;
        verify(!WindowModel.willMinimizeForTiledActivation(floater, tile, 12));
    }

    function test_nothingLeftSelectsNothing() {
        compare(WindowModel.successorFor([a], [], a), null);
        compare(WindowModel.successorFor([a, b], [b], null), null);
    }
}
