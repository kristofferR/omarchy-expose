import QtQuick
import QtTest
import "../GridLayout.js" as GridLayout

TestCase {
    name: "GridLayout"

    readonly property int areaWidth: 1600
    readonly property int areaHeight: 900
    readonly property int gap: 64
    readonly property int padding: 8
    readonly property int footer: 40

    function layoutFor(ratios) {
        return GridLayout.computeLayout(ratios, areaWidth, areaHeight, gap, padding, footer);
    }

    function inside(rect) {
        return rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= areaWidth + 0.001 && rect.y + rect.height <= areaHeight + 0.001;
    }

    function overlaps(a, b) {
        return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
    }

    // The preview area left after padding and footer keeps the window's shape.
    function previewRatio(rect) {
        return (rect.width - padding * 2) / (rect.height - footer - padding * 3);
    }

    function test_noWindowsOrNoSpaceLaysOutNothing() {
        compare(layoutFor([]).length, 0);
        compare(GridLayout.computeLayout([1.6], 0, areaHeight, gap, padding, footer).length, 0);
        compare(GridLayout.computeLayout([1.6], areaWidth, -5, gap, padding, footer).length, 0);
    }

    function test_oneWindowFitsAndKeepsItsShape() {
        var rects = layoutFor([1.6]);
        compare(rects.length, 1);
        verify(inside(rects[0]));
        fuzzyCompare(previewRatio(rects[0]), 1.6, 0.01);
    }

    function test_manyWindowsFitWithoutOverlapAndKeepTheirShapes() {
        var ratios = [1.6, 0.6, 2.4, 1.0, 1.33];
        var rects = layoutFor(ratios);
        compare(rects.length, ratios.length);
        for (var i = 0; i < rects.length; i++) {
            verify(inside(rects[i]), "card " + i + " inside the area");
            fuzzyCompare(previewRatio(rects[i]), ratios[i], 0.01);
            for (var j = i + 1; j < rects.length; j++)
                verify(!overlaps(rects[i], rects[j]), "cards " + i + " and " + j + " overlap");
        }
    }

    // A wide, short area allows few rows, so each row holds several cards and
    // its width is the binding limit.
    function test_crowdedRowsStayInsideAndKeepTheirGap() {
        var ratios = [1, 1, 1, 1, 1, 1];
        var rects = GridLayout.computeLayout(ratios, areaWidth, 300, gap, padding, footer);
        compare(rects.length, ratios.length);
        for (var i = 0; i < rects.length; i++) {
            verify(rects[i].x >= 0 && rects[i].x + rects[i].width <= areaWidth + 0.001, "card " + i + " within the width");
            for (var j = 0; j < rects.length; j++) {
                var a = rects[i], b = rects[j];
                var sameRow = a.y < b.y + b.height && b.y < a.y + a.height;
                if (i !== j && sameRow && a.x < b.x)
                    verify(b.x - (a.x + a.width) >= gap - 0.001, "cards " + i + " and " + j + " keep the gap");
            }
        }
    }

    function rowCount(rects) {
        var tops = {};
        rects.forEach(function (rect) { tops[Math.round(rect.y)] = true; });
        return Object.keys(tops).length;
    }

    // Each card's title band and padding make it taller than its preview, so
    // fewer rows than the previews alone suggest can hold larger cards.
    function test_fewerLargerRowsWinWhenTheyFit() {
        var rects = layoutFor([1.6, 1.6, 1.6, 1.6, 1.6, 1.6, 1.6, 1.6]);
        compare(rowCount(rects), 2);
        verify(rects[0].width > 330, "cards " + rects[0].width + " wide");
    }

    // The most rows the area allows can be the best: one card per row.
    function test_narrowTallAreaStacksOneColumn() {
        compare(rowCount(GridLayout.computeLayout([1, 1, 1, 1, 1, 1], 400, 3000, gap, padding, footer)), 6);
    }

    function test_crowdedAreaAllowsSubpixelPreviewHeight() {
        var ratios = [];
        for (var i = 0; i < 50; i++)
            ratios.push(1.6);
        var rects = GridLayout.computeLayout(ratios, 704, areaHeight, gap, padding, footer);
        compare(rects.length, ratios.length);
        compare(rowCount(rects), 7);
        for (var j = 0; j < rects.length; j++) {
            verify(rects[j].width > padding * 2);
            verify(rects[j].height > footer + padding * 3);
            verify(rects[j].x >= 0 && rects[j].x + rects[j].width <= 704);
            verify(rects[j].y >= 0 && rects[j].y + rects[j].height <= areaHeight);
            for (var k = j + 1; k < rects.length; k++)
                verify(!overlaps(rects[j], rects[k]));
        }
    }

    // Cards keep their list order: left to right, then the next row down.
    function test_cardsReadInListOrder() {
        var rects = GridLayout.computeLayout([1, 1, 1, 1], 900, 900, gap, padding, footer);
        compare(rowCount(rects), 2);
        verify(rects[0].y === rects[1].y && rects[0].x < rects[1].x, "0 and 1 share the top row");
        verify(rects[2].y === rects[3].y && rects[2].x < rects[3].x, "2 and 3 share the next row");
        verify(rects[2].y > rects[0].y, "2 is below 0");
    }

    // An uneven split fills the upper rows first.
    function test_upperRowsFillFirst() {
        var rects = GridLayout.computeLayout([1.6, 1.6, 1.6], 900, 900, gap, padding, footer);
        compare(rowCount(rects), 2);
        compare(rects[0].y, rects[1].y);
        verify(rects[2].y > rects[0].y);
    }

    // Two rows would make these cards a fraction of a pixel wider, too little
    // to give up the single row.
    function test_nearTieKeepsFewerRows() {
        compare(rowCount(GridLayout.computeLayout([1.66, 1.66, 1.66], 1792, 854, 32, 8, 40)), 1);
    }

    // Each card's padding and the gaps between cards take width before any
    // preview does. Fourteen narrow cards in one row would leave them none,
    // though the same cards fit in order over two rows.
    function test_crowdedMixedShapesStillFit() {
        var ratios = [];
        for (var narrow = 0; narrow < 14; narrow++)
            ratios.push(0.45);
        for (var wide = 0; wide < 7; wide++)
            ratios.push(4);
        var rects = GridLayout.computeLayout(ratios, 640, 300, 32, padding, footer);
        compare(rects.length, ratios.length);
        for (var index = 0; index < rects.length; index++)
            verify(rects[index].x >= 0 && rects[index].x + rects[index].width <= 640 + 0.001, "card " + index + " within the width");
    }

    // Skinny windows beyond [0.45, 4] keep their exact shape without adding
    // letterbox padding or shrinking normal cards beside them.
    function test_skinnyWindowsKeepExactShapeWithoutCrushingNeighbours() {
        var ratios = [1718 / 130, 297 / 1102, 1.6, 1.6];
        var rects = layoutFor(ratios);
        compare(rects.length, ratios.length);
        for (var i = 0; i < rects.length; i++) {
            verify(inside(rects[i]), "card " + i + " inside the area");
            fuzzyCompare(previewRatio(rects[i]), ratios[i], 0.01);
            for (var j = i + 1; j < rects.length; j++)
                verify(!overlaps(rects[i], rects[j]), "cards " + i + " and " + j + " overlap");
        }
        // Extreme ratios stay bounded to the [0.45, 4] envelope, so a normal
        // sibling still gets a full-sized card instead of being crushed.
        var extremeTall = GridLayout.computeLayout([0.05, 1.6, 1.6], 1900, 850, 32, padding, footer);
        fuzzyCompare(previewRatio(extremeTall[0]), 0.05, 0.001);
        verify(extremeTall[1].width > 700, "normal sibling stays large next to tall strip: " + extremeTall[1].width);
        var extremeWide = GridLayout.computeLayout([50, 1.6, 1.6], 1900, 850, 32, padding, footer);
        fuzzyCompare(previewRatio(extremeWide[0]), 50, 0.1);
        verify(extremeWide[1].width > 800, "normal sibling stays large next to wide strip: " + extremeWide[1].width);
    }

    function test_quickLookKeepsSkinnyShapesInsideBounds() {
        var display = { x: 0, y: 0, width: areaWidth, height: areaHeight };
        var wide = GridLayout.previewRect(1718 / 130, true, null, display, padding, footer);
        verify(inside(wide));
        fuzzyCompare(previewRatio(wide), 1718 / 130, 0.01);
        var tall = GridLayout.previewRect(297 / 1102, true, null, display, padding, footer);
        verify(inside(tall));
        fuzzyCompare(previewRatio(tall), 297 / 1102, 0.01);
        var hairline = GridLayout.previewRect(0.0001, true, null, display, padding, footer);
        verify(inside(hairline));
    }

    function test_indexAtFindsTheCardUnderAPoint() {
        compare(GridLayout.indexAt(grid, 50, 50), 0);
        compare(GridLayout.indexAt(grid, 250, 250), 3);
        compare(GridLayout.indexAt(grid, 150, 50), -1);
        compare(GridLayout.indexAt([], 0, 0), -1);
    }

    function test_twoWideWindowsSitSideBySide() {
        compare(rowCount(layoutFor([2, 2])), 1);
    }

    // A tall, narrow area favours one column; the cards must still fit its width.
    function test_tallAreaStillFitsTheWidth() {
        var rects = GridLayout.computeLayout([1, 1, 1, 1, 1, 1], areaWidth, 3000, gap, padding, footer);
        compare(rects.length, 6);
        for (var i = 0; i < rects.length; i++)
            verify(rects[i].x >= 0 && rects[i].x + rects[i].width <= areaWidth + 0.001, "card " + i + " within the width");
    }

    function test_quickLookCentersOrStaysOnItsCard() {
        var source = { x: 100, y: 100, width: 300, height: 200 };
        var area = { x: 0, y: 0, width: areaWidth, height: areaHeight };
        var centered = GridLayout.previewRect(1.6, true, source, area, padding, footer);
        fuzzyCompare(centered.x + centered.width / 2, areaWidth / 2, 0.5);
        fuzzyCompare(centered.y + centered.height / 2, areaHeight / 2, 0.5);
        var inPlace = GridLayout.previewRect(1.6, false, source, area, padding, footer);
        verify(inPlace.x + inPlace.width / 2 < areaWidth / 2, "in place stays toward its card");
        verify(inPlace.x >= padding && inPlace.y >= padding, "in place stays on screen");
    }

    // On an ultrawide the grid already fills the height under the search bar
    // and strip, so Quick Look grows over them, within the display.
    function test_quickLookGrowsPastTheGridWithinTheDisplay() {
        var display = { x: 0, y: -180, width: 4096, height: 1152 };
        var source = { x: 2900, y: 100, width: 1130, height: 640 };
        var rect = GridLayout.previewRect(1.78, false, source, display, padding, footer);
        verify(rect.height > 1000, "preview " + rect.height + " tall");
        verify(rect.y < 0, "reaches above the grid");
        verify(rect.y >= display.y + padding && rect.y + rect.height <= display.y + display.height - padding, "stays on the display");
        verify(rect.x + rect.width <= display.width - padding, "stays inside the right edge");
    }

    // Two by two: 0 1 / 2 3.
    readonly property var grid: [
        { x: 0, y: 0, width: 100, height: 100 }, { x: 200, y: 0, width: 100, height: 100 },
        { x: 0, y: 200, width: 100, height: 100 }, { x: 200, y: 200, width: 100, height: 100 }
    ]

    function test_neighbourFollowsArrowDirection() {
        compare(GridLayout.neighbourIndex(grid, 0, 1, 0), 1);
        compare(GridLayout.neighbourIndex(grid, 0, 0, 1), 2);
        compare(GridLayout.neighbourIndex(grid, 3, -1, 0), 2);
        compare(GridLayout.neighbourIndex(grid, 3, 0, -1), 1);
    }

    // One row of uneven cards: 0 is tall, 1 is short and top-aligned, so its
    // centre sits higher. Neither is above or below the other.
    readonly property var unevenRow: [
        { x: 0, y: 0, width: 100, height: 200 }, { x: 120, y: 0, width: 100, height: 80 }
    ]

    function test_upAndDownStayOffCardsInTheSameRow() {
        compare(GridLayout.neighbourIndex(unevenRow, 0, 0, -1), -1);
        compare(GridLayout.neighbourIndex(unevenRow, 1, 0, 1), -1);
        compare(GridLayout.neighbourIndex(unevenRow, 0, 1, 0), 1);
    }

    function test_noNeighbourBeyondTheEdge() {
        compare(GridLayout.neighbourIndex(grid, 0, -1, 0), -1);
        compare(GridLayout.neighbourIndex(grid, 0, 0, -1), -1);
        compare(GridLayout.neighbourIndex([], 0, 1, 0), -1);
    }
}
