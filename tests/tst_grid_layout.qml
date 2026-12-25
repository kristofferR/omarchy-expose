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

    function test_landscapeCardsStayLevelBesideATallWindow() {
        var ratios = [744 / 469, 1651 / 619, 893 / 469, 364 / 1102, 2029 / 1102];
        var rects = GridLayout.computeLayout(ratios, 4088, 960, 32, 4, footer);
        compare(rects.length, ratios.length);
        for (var i = 0; i < rects.length; i++)
            fuzzyCompare(rects[i].y + rects[i].height / 2, 480, 0.001);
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
        fuzzyCompare(previewRatio(hairline), 0.0001, 0.000001);
    }

    // A wide horizontal strip stacks beneath adjacent shorter cards inside the
    // row, leaving taller cards beside the stack at full height.
    function test_wideStripStacksBelowShorterNeighboursInSameRow() {
        var ratios = [777 / 958, 1718 / 130, 927 / 958, 297 / 1102, 2029 / 1102];
        var ultrawide = GridLayout.computeLayout(ratios, 4080, 962, 32, padding, footer);
        compare(ultrawide.length, ratios.length);
        for (var i = 0; i < ultrawide.length; i++) {
            verify(ultrawide[i].x >= 0 && ultrawide[i].y >= 0
                && ultrawide[i].x + ultrawide[i].width <= 4080 + 0.001
                && ultrawide[i].y + ultrawide[i].height <= 962 + 0.001, "card " + i + " inside ultrawide");
            fuzzyCompare(previewRatio(ultrawide[i]), ratios[i], 0.01);
            for (var j = i + 1; j < ultrawide.length; j++)
                verify(!overlaps(ultrawide[i], ultrawide[j]), "cards " + i + " and " + j + " overlap");
        }
        // Cards 0 and 2 sit side by side above the wide strip (1), and tall card 3 stays beside them.
        verify(ultrawide[0].y + ultrawide[0].height < ultrawide[1].y, "card 0 sits above strip 1");
        verify(ultrawide[2].y + ultrawide[2].height < ultrawide[1].y, "card 2 sits above strip 1");
        verify(ultrawide[0].x + ultrawide[0].width < ultrawide[2].x, "card 0 sits left of card 2");
        verify(ultrawide[1].x + ultrawide[1].width < ultrawide[3].x, "tall card 3 stays beside the stack");
        // Arrow navigation reaches the stacked strip and its neighbours cleanly.
        compare(GridLayout.neighbourIndex(ultrawide, 0, 0, 1), 1);
        compare(GridLayout.neighbourIndex(ultrawide, 2, 0, 1), 1);
        verify(GridLayout.neighbourIndex(ultrawide, 1, 0, -1) === 0 || GridLayout.neighbourIndex(ultrawide, 1, 0, -1) === 2);
        compare(GridLayout.neighbourIndex(ultrawide, 1, 1, 0), 3);

        // On a 16:9 display the stack also enlarges every normal window.
        var standard = GridLayout.computeLayout(ratios, 1900, 850, 32, padding, footer);
        verify(standard[4].width > 550, "normal card enlarged by row-level stacking: " + standard[4].width);
    }

    function test_stripsChooseTheirNeighboursIndependently() {
        // Single-neighbor stacking wins when adding a taller neighbor would inflate height.
        var singleNeighbor = GridLayout.computeLayout([1.6, 13, 0.8, 1.6, 0.8], 4080, 850, 32, padding, footer);
        verify(singleNeighbor[0].y + singleNeighbor[0].height < singleNeighbor[1].y, "card 0 stacks above strip 1");
        verify(singleNeighbor[1].x + singleNeighbor[1].width < singleNeighbor[2].x, "taller card 2 stays beside stack");
        verify(singleNeighbor[0].width > 850, "single-neighbor stack beats flat scale: " + singleNeighbor[0].width);

        // Only the thinner strip has room for the taller middle card.
        var perStrip = GridLayout.computeLayout([4, 1.25, 0.7, 1, 13], 1900, 850, 32, padding, footer);
        verify(perStrip[1].y + perStrip[1].height < perStrip[0].y, "card 1 stacks alone above strip 0");
        verify(perStrip[2].y + perStrip[2].height < perStrip[4].y && perStrip[3].y + perStrip[3].height < perStrip[4].y,
            "cards 2 and 3 stack above strip 4");
        verify(perStrip[0].width > 900, "per-strip stacking enlarges cards: " + perStrip[0].width);

        // A useful stack can coexist with strips that stay flat.
        var unstackableStrips = GridLayout.computeLayout([3, 1.6, 0.8, 1.8, 13, 3, 3, 3], 1280, 950, 32, padding, footer);
        verify(unstackableStrips[4].width > 480);

        // Both strips could take a neighbour, but only the second should.
        var mixed = GridLayout.computeLayout([3, 1.6, 0.4, 13, 1.6], 4080, 962, 32, padding, footer);
        verify(mixed[0].x + mixed[0].width < mixed[1].x);
        fuzzyCompare(mixed[4].y + mixed[4].height + 32, mixed[3].y, 0.001);
        verify(mixed[1].width > 830);

        // Exact tier widths in row splitting find stacked multi-row splits.
        var multiRowStack = GridLayout.computeLayout([4, 0.8, 0.8, 0.4, 13], 1900, 1046, 32, padding, footer);
        verify(multiRowStack[1].y + multiRowStack[1].height < multiRowStack[0].y, "cards 1 and 2 stack above strip 0");
        verify(multiRowStack[4].width > 1000, "exact row splitting finds larger stacked scale: " + multiRowStack[4].width);
    }

    function test_reorderMarkerFollowsStackedCards() {
        var ratios = [777 / 958, 1718 / 130, 927 / 958, 297 / 1102, 2029 / 1102];
        var ultrawide = GridLayout.computeLayout(ratios, 4080, 962, 32, padding, footer);
        // Dropping strip 1 onto cards already stacked above it is a no-op; dropping
        // it onto card 4 signals a bottom stack, and swapping 0 onto 2 signals right.
        compare(GridLayout.reorderMarker(ratios, ultrawide, 1, 0, 4080, 962, 32, padding, footer), null);
        compare(GridLayout.reorderMarker(ratios, ultrawide, 1, 2, 4080, 962, 32, padding, footer), null);
        compare(GridLayout.reorderMarker(ratios, ultrawide, 1, 4, 4080, 962, 32, padding, footer).side, "bottom");
        compare(GridLayout.reorderMarker(ratios, ultrawide, 0, 2, 4080, 962, 32, padding, footer).side, "right");
        // When dropping onto a strip flips the strip to the top row, the marker
        // anchors at the new seam above the landing card instead of the bottom edge.
        var flipRatios = [0.8, 13, 0.8];
        var flipLayout = GridLayout.computeLayout(flipRatios, 1900, 850, 32, padding, footer);
        var flipMarker = GridLayout.reorderMarker(flipRatios, flipLayout, 0, 1, 1900, 850, 32, padding, footer);
        compare(flipMarker.side, "bottom");
        verify(flipMarker.rect.y + flipMarker.rect.height < 250, "marker follows flipped top strip: " + (flipMarker.rect.y + flipMarker.rect.height));
        var flipRatios2 = [0.8, 4, 0.4, 1.6];
        var flipLayout2 = GridLayout.computeLayout(flipRatios2, 1280, 750, 32, padding, footer);
        var flipMarker2 = GridLayout.reorderMarker(flipRatios2, flipLayout2, 0, 1, 1280, 750, 32, padding, footer);
        compare(flipMarker2.side, "bottom");
        verify(flipMarker2.rect.y + flipMarker2.rect.height < 300, "marker detects vertical order flip: " + (flipMarker2.rect.y + flipMarker2.rect.height));
        var levelRatios = [0.4, 8, 0.4, 4];
        var levelLayout = GridLayout.computeLayout(levelRatios, 1900, 950, 32, padding, footer);
        var levelMarker = GridLayout.reorderMarker(levelRatios, levelLayout, 0, 1, 1900, 950, 32, padding, footer);
        compare(levelMarker.side, "bottom");
        verify(levelMarker.rect.y + levelMarker.rect.height < 200, "marker anchors on recomputed seam when centers start equal: " + (levelMarker.rect.y + levelMarker.rect.height));
        var epsRatios = [0.3, 12, 0.4, 0.4];
        var epsLayout = GridLayout.computeLayout(epsRatios, 1280, 750, 32, padding, footer);
        var epsMarker = GridLayout.reorderMarker(epsRatios, epsLayout, 0, 1, 1280, 750, 32, padding, footer);
        compare(epsMarker.side, "bottom");
        verify(epsMarker.rect.y < 100, "nearly level centers use the new gap");
    }

    function test_reorderMarkerAvoidsUnrelatedCards() {
        var ratios = [13, 3, 1.6, 0.27];
        var layout = GridLayout.computeLayout(ratios, 1900, 850, 32, padding, footer);
        var marker = GridLayout.reorderMarker(ratios, layout, 0, 2, 1900, 850, 32, padding, footer);
        compare(marker.side, "bottom");
        compare(marker.rect, layout[2], "the future gap crosses card 1, so mark card 2's current edge");
    }

    // Flat rows win whenever stacking would shrink the cards or only tall cards sit beside the strip.
    function test_wideStripStaysFlatWhenStackingDoesNotHelp() {
        var pair = GridLayout.computeLayout([1718 / 130, 1.6], 4080, 962, 32, padding, footer);
        verify(pair[0].x + pair[0].width < pair[1].x, "pair stays side by side when flat is larger");
        // Even a sub-percent scale drop keeps the flat layout.
        var tightPair = GridLayout.computeLayout([13, 1.6], 1280, 515, 32, padding, footer);
        verify(tightPair[0].x + tightPair[0].width < tightPair[1].x, "no scale shrinkage allowed for stacking");
        var flankedByTall = GridLayout.computeLayout([297 / 1102, 1718 / 130, 297 / 1102], 1900, 850, 32, padding, footer);
        verify(flankedByTall[0].x + flankedByTall[0].width < flankedByTall[1].x
            && flankedByTall[1].x + flankedByTall[1].width < flankedByTall[2].x,
            "tall cards stay beside the strip rather than stacking on top");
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
