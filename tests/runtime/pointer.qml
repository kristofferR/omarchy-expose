import QtQuick
import QtTest

Item {
    id: root
    width: 400
    height: 200
    property var hoveredToplevel: null

// POINTER CODE

    // As on every overview surface.
    HoverHandler {
        id: pointer
        onPointChanged: root.notePointer(root, point.scenePosition)
    }
    SignalSpy { id: reports; target: pointer; signalName: "pointChanged" }
    // A card, reporting the pointer and hovering as WindowCard does.
    MouseArea {
        id: card
        x: 300
        y: 50
        width: 80
        height: 80
        hoverEnabled: true
        readonly property bool underPointer: card.containsMouse
        onUnderPointerChanged: root.notePointerOver(card, card.underPointer)
        readonly property bool hovered: card.underPointer && root.pointedToplevel === card
        property bool wasHovered: false
        onHoveredChanged: {
            if (card.hovered)
                card.wasHovered = true;
        }
    }

    TestCase {
        name: "PointerRest"
        when: windowShown

        function init() {
            card.x = 300;
            mouseMove(root, 100, 90);
            wait(10);
            root.restPointer();
            card.wasHovered = false;
        }

        // Moves the card, and waits for the hover event Qt sends for it.
        function slideCard(x) {
            reports.clear();
            card.x = x;
            tryVerify(function () { return reports.count > 0; });
            wait(10);
        }

        function test_cardSlidingUnderStillPointerIsNotHovered() {
            slideCard(60);
            verify(card.containsMouse);
            compare(card.wasHovered, false);
            mouseMove(root, 104, 90);
            tryCompare(card, "hovered", true);
        }

        function test_cardSlidingUnderAfterTheLastMoveIsNotHovered() {
            mouseMove(root, 104, 90);
            wait(10);
            slideCard(60);
            compare(card.wasHovered, false);
            mouseMove(root, 108, 90);
            tryCompare(card, "hovered", true);
        }

        function test_pointedCardSlidingBackIsNotHovered() {
            slideCard(60);
            mouseMove(root, 104, 90);
            tryCompare(card, "hovered", true);
            slideCard(300);
            card.wasHovered = false;
            slideCard(60);
            compare(card.wasHovered, false);
        }

        function test_leavingTheCardItRestedOnDoesNotHoverIt() {
            slideCard(60);
            mouseMove(root, 250, 90);
            wait(10);
            compare(card.wasHovered, false);
        }

        function test_firstMoveAfterRestingAgainCounts() {
            slideCard(60);
            mouseMove(root, 104, 90);
            tryCompare(card, "hovered", true);
            root.hoveredToplevel = "window";
            root.restPointer();
            compare(root.hoveredToplevel, null);
            compare(card.hovered, false);
            mouseMove(root, 108, 90);
            tryCompare(card, "hovered", true);
        }

        function test_otherDisplayIsAMove() {
            slideCard(60);
            root.notePointer(pointer, Qt.point(100, 90));
            tryCompare(card, "hovered", true);
        }
    }
}
