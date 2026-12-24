.pragma library

// Window grid geometry: lays cards out in rows in list order, places Quick
// Look, and finds the card under a point or beside a card for arrow keys.
// Pure: callers pass aspect ratios.

// Natural preview dimensions before scaling. Within [0.45, 4], cards share
// roughly equal area; beyond that range, the preview keeps its exact aspect
// ratio within the same width and height envelope so skinny windows neither
// add letterbox padding nor crowd out normal windows.
function naturalSize(ratio) {
    var clamped = Math.max(0.45, Math.min(4, ratio));
    var weight = Math.max(0.72, Math.min(1.28, Math.sqrt(clamped / 1.6)));
    var width = Math.sqrt(weight * clamped);
    var height = Math.sqrt(weight / clamped);
    if (ratio > clamped)
        height = width / ratio;
    else if (ratio < clamped)
        width = height * ratio;
    return { width: width, height: height };
}

// For every row count up to maxRows, the cards split, in order, into the rows
// that fit the width at the largest scale: rowsByCount[r] holds r rows. A row
// of n cards spends n paddings and n - 1 gaps before its previews get any
// width, so many small cards in a row can leave them none. Rows keep the list
// order, so the grid reads left to right and top to bottom in the order the
// windows are listed. Ties fill the upper rows first.
function orderedRows(entries, maxRows, width, gap, padding) {
    var count = entries.length;
    var prefix = [0];
    for (var index = 0; index < count; index++)
        prefix.push(prefix[index] + entries[index].width);

    // The scale at which the cards from `first` up to `last` fill the width,
    // or 0 when their paddings and gaps leave the previews none.
    function rowScale(first, last) {
        var cards = last - first;
        return Math.max(0, (width - cards * padding * 2 - (cards - 1) * gap) / (prefix[last] - prefix[first]));
    }

    // largest[r][i]: the largest scale at which the first i cards fit in r
    // rows, the last of which starts at split[r][i].
    var largest = [[Number.MAX_VALUE]];
    var split = [[]];

    // The scale of the first `last` cards in `row` rows when the last row
    // starts at `start`: the rows above lose scale as start moves right, and
    // the last row gains it.
    function splitScale(row, start, last) {
        return Math.min(largest[row - 1][start], rowScale(start, last));
    }

    for (var row = 1; row <= maxRows; row++) {
        largest.push([]);
        split.push([]);
        // The best start is where the scale stops rising. One more card only
        // moves it right, so each row count is a single pass. Ties move on,
        // so the upper rows fill first; widths summed in a different order
        // differ in the last bits. The first row starts at the first card.
        var start = row - 1;
        for (var last = row; last <= count; last++) {
            while (row > 1 && start + 1 < last
                    && splitScale(row, start + 1, last) >= splitScale(row, start, last) - 1e-9)
                start++;
            largest[row][last] = splitScale(row, start, last);
            split[row][last] = start;
        }
    }

    var rowsByCount = [];
    for (var rowCount = 1; rowCount <= maxRows; rowCount++) {
        var rows = [];
        var stop = count;
        for (var back = rowCount; back >= 1; back--) {
            var begin = split[back][stop];
            rows.unshift({ entries: entries.slice(begin, stop) });
            stop = begin;
        }
        rowsByCount[rowCount] = rows;
    }
    return rowsByCount;
}

// The largest scale at which the rows fit the area: each row within its
// width, and the rows and the gaps between them within its height. Every card
// is chromeHeight, its padding and title band, taller than its preview.
function fittingScale(rows, width, height, gap, padding, chromeHeight) {
    var scale = Number.MAX_VALUE;
    var tallestPreviews = 0;
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        var entries = rows[rowIndex].entries;
        var natural = 0;
        var tallest = 0;
        for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
            natural += entries[entryIndex].width;
            tallest = Math.max(tallest, entries[entryIndex].height);
        }
        var cards = entries.length;
        scale = Math.min(scale, (width - cards * padding * 2 - (cards - 1) * gap) / natural);
        tallestPreviews += tallest;
    }
    return Math.min(scale, (height - rows.length * chromeHeight - (rows.length - 1) * gap) / tallestPreviews);
}

// Places the rows, centred, at a scale at which they fit.
function composeRows(rows, scale, width, height, gap, padding, chromeHeight) {
    var measuredRows = [];
    var totalHeight = 0;
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        var entries = rows[rowIndex].entries;
        var cards = [];
        var totalWidth = Math.max(0, entries.length - 1) * gap;
        var rowHeight = 0;
        for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
            var entry = entries[entryIndex];
            var card = {
                index: entry.index,
                width: scale * entry.width + padding * 2,
                height: scale * entry.height + chromeHeight
            };
            cards.push(card);
            totalWidth += card.width;
            rowHeight = Math.max(rowHeight, card.height);
        }
        measuredRows.push({ cards: cards, width: totalWidth, height: rowHeight });
        totalHeight += rowHeight;
    }
    totalHeight += Math.max(0, measuredRows.length - 1) * gap;

    var verticalGap = measuredRows.length > 1 ? gap : 0;
    var y = (height - totalHeight) / 2;
    var result = [];
    for (var outputRow = 0; outputRow < measuredRows.length; outputRow++) {
        var row = measuredRows[outputRow];
        var horizontalGap = row.cards.length > 1 ? gap : 0;
        var x = (width - row.width) / 2;
        for (var cardIndex = 0; cardIndex < row.cards.length; cardIndex++) {
            var placed = row.cards[cardIndex];
            var align = ((placed.index + outputRow) % 3) / 2;
            result[placed.index] = {
                x: x,
                y: y + (row.height - placed.height) * align,
                width: placed.width,
                height: placed.height
            };
            x += placed.width + horizontalGap;
        }
        y += row.height + verticalGap;
    }
    return result;
}

// Card rectangles for windows of the given aspect ratios, indexed like ratios
// and placed in that order. Every row count that fits is tried and the largest
// cards win: a card's title band and padding make it taller than its preview,
// so no estimate from the previews' shapes alone can rule a row count out.
function computeLayout(ratios, width, height, gap, padding, footerHeight) {
    var count = ratios.length;
    if (!count || width <= 0 || height <= 0)
        return [];

    var edgeInset = gap / 2;
    var availableWidth = Math.max(1, width - edgeInset * 2);
    var availableHeight = Math.max(1, height - edgeInset * 2);
    var entries = [];
    for (var index = 0; index < count; index++) {
        var natural = naturalSize(ratios[index]);
        entries.push({ index: index, width: natural.width, height: natural.height });
    }

    var chromeHeight = footerHeight + padding * 2 + (footerHeight > 0 ? padding : 0);
    // The largest scale, at most the area's shorter side, at which every card
    // fits alone.
    var high = Math.min(availableWidth, availableHeight);
    for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
        var entry = entries[entryIndex];
        high = Math.min(high,
            (availableWidth - padding * 2) / entry.width,
            (availableHeight - chromeHeight) / entry.height);
    }
    high = Math.max(1, high);

    var maxRows = Math.max(1, Math.min(count, Math.floor((availableHeight + gap) / (chromeHeight + gap))));
    var rowsByCount = orderedRows(entries, maxRows, availableWidth, gap, padding);
    var best = null;
    var bestScale = 0;
    for (var rowCount = 1; rowCount <= maxRows; rowCount++) {
        // Scales step down to a 4096th of high: more rows must make the cards
        // a whole step larger to win, and a grid that fits only below the
        // first step lays out nothing.
        var fitting = fittingScale(rowsByCount[rowCount], availableWidth, availableHeight, gap, padding, chromeHeight);
        var scale = Math.min(4095, Math.floor(fitting / high * 4096)) * high / 4096;
        if (scale > bestScale) {
            best = rowsByCount[rowCount];
            bestScale = scale;
        }
    }
    if (!best)
        return [];
    var layout = composeRows(best, bestScale, availableWidth, availableHeight, gap, padding, chromeHeight);
    for (var resultIndex = 0; resultIndex < layout.length; resultIndex++) {
        layout[resultIndex].x += edgeInset;
        layout[resultIndex].y += edgeInset;
    }
    return layout;
}

// The enlarged Quick Look card within bounds, the display in the grid's
// coordinates: centred on the display, or on sourceRect in place. It floats
// over the search bar and strip too, so a window can grow when the grid
// already fills the display's height, as on an ultrawide.
function previewRect(ratio, centered, sourceRect, bounds, padding, footerHeight) {
    var maxWidth = bounds.width * 0.9;
    var maxHeight = bounds.height * 0.9;
    var footerSpacing = footerHeight > 0 ? padding : 0;
    var maxPreviewWidth = Math.max(1, maxWidth - padding * 2);
    var maxPreviewHeight = Math.max(1, maxHeight - footerHeight - padding * 2 - footerSpacing);
    var previewWidth = Math.min(maxPreviewWidth, maxPreviewHeight * ratio);
    var previewHeight = Math.min(maxPreviewHeight, previewWidth / ratio);
    previewWidth = Math.max(1, previewWidth);
    previewHeight = Math.max(1, previewHeight);
    var cardWidth = previewWidth + padding * 2;
    var cardHeight = previewHeight + footerHeight + padding * 2 + footerSpacing;
    var centerX = bounds.x + bounds.width / 2;
    var centerY = bounds.y + bounds.height / 2;
    if (!centered && sourceRect) {
        centerX = sourceRect.x + sourceRect.width / 2;
        centerY = sourceRect.y + sourceRect.height / 2;
    }
    return {
        x: Math.max(bounds.x + padding, Math.min(bounds.x + bounds.width - cardWidth - padding, centerX - cardWidth / 2)),
        y: Math.max(bounds.y + padding, Math.min(bounds.y + bounds.height - cardHeight - padding, centerY - cardHeight / 2)),
        width: cardWidth,
        height: cardHeight
    };
}

// Index of the card containing the point, or -1.
function indexAt(layout, x, y) {
    for (var index = 0; index < (layout || []).length; index++) {
        var rect = layout[index];
        if (rect && x >= rect.x && x < rect.x + rect.width && y >= rect.y && y < rect.y + rect.height)
            return index;
    }
    return -1;
}

// Whether b's centre lies within a's vertical span.
function centredBeside(a, b) {
    var centreY = b.y + b.height / 2;
    return centreY >= a.y && centreY <= a.y + a.height;
}

// Index of the nearest card from currentIndex in direction (dx, dy), or -1.
// Rows align cards of different heights to the top, middle, or bottom, so Up
// and Down skip a card that shares the current card's row (either centre
// inside the other's vertical span) even when its centre is higher or lower.
function neighbourIndex(layout, currentIndex, dx, dy) {
    if (!layout || !layout[currentIndex])
        return -1;
    var current = layout[currentIndex];
    var currentX = current.x + current.width / 2;
    var currentY = current.y + current.height / 2;
    var bestIndex = -1;
    var bestScore = Number.MAX_VALUE;
    for (var index = 0; index < layout.length; index++) {
        if (index === currentIndex || !layout[index])
            continue;
        var candidate = layout[index];
        var deltaX = candidate.x + candidate.width / 2 - currentX;
        var deltaY = candidate.y + candidate.height / 2 - currentY;
        var primary = dx !== 0 ? deltaX * dx : deltaY * dy;
        if (primary <= 0 || (dy !== 0 && (centredBeside(current, candidate) || centredBeside(candidate, current))))
            continue;
        var cross = dx !== 0 ? Math.abs(deltaY) : Math.abs(deltaX);
        var score = primary + cross * cross / Math.max(1, primary) * 2;
        if (score < bestScore) {
            bestScore = score;
            bestIndex = index;
        }
    }
    return bestIndex;
}
