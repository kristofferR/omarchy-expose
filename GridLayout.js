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

// The ordinary grid is also the lower bound for stacking. For each row count
// maximise the scale within the width, then check the height of that split.
function flatGrid(cards, width, height, gap, margin, chrome, unit) {
    var count = cards.length;
    var prefix = [0];
    for (var i = 0; i < count; i++)
        prefix.push(prefix[i] + cards[i].natural.width);

    // previous[first] fits the rows above. Moving first right gives them
    // less room and the last row more. The best split only moves right as
    // we add cards, so each row count takes a single pass.
    var previous = [Infinity];
    var splits = [[]];
    function fit(first, end) {
        var room = width + gap - (end - first) * (margin + gap);
        return Math.min(previous[first], Math.max(0, room / (prefix[end] - prefix[first])));
    }

    var best = { step: 0, count: 0 };
    for (var r = 1; r <= count && r * (chrome + gap) < height + gap; r++) {
        var scales = [];
        splits.push([]);
        var start = r - 1;
        for (var last = r; last <= count; last++) {
            // Ties fill the upper rows first.
            while (r > 1 && start + 1 < last && fit(start + 1, last) >= fit(start, last) - 1e-9)
                start++;
            scales[last] = fit(start, last);
            splits[r][last] = start;
        }
        previous = scales;
        var tallest = 0;
        var end = count;
        for (var row = r; row > 0; row--) {
            var first = splits[row][end];
            var peak = 0;
            for (var j = first; j < end; j++)
                peak = Math.max(peak, cards[j].natural.height);
            tallest += peak;
            end = first;
        }
        var vertical = (height + gap - r * (chrome + gap)) / tallest;
        var step = Math.min(4095, Math.floor(Math.min(scales[count], vertical) / unit));
        if (step > best.step)
            best = { step: step, count: r };
    }
    var rows = [];
    var widest = 0;
    var stop = count;
    for (var b = best.count; b > 0; b--) {
        var from = splits[b][stop];
        rows.unshift(cards.slice(from, stop));
        var previews = (prefix[stop] - prefix[from]) * best.step * unit;
        widest = Math.max(widest, previews + (stop - from) * (margin + gap) - gap);
        stop = from;
    }
    return { step: best.step, rows: rows, width: widest };
}

function isStrip(ratio) {
    return ratio >= 3;
}

// Each stack covers a contiguous run with one strip. Tall neighbours keep
// their own column. Allow a pair of landscape cards to overhang a little.
function stackOptions(cards) {
    var stacks = [];
    var maxWidth = naturalSize(4).width;
    for (var first = 0; first < cards.length; first++) {
        var strip = null;
        var above = [];
        var width = 0;
        var height = 0;
        for (var i = first; i < cards.length; i++) {
            var card = cards[i];
            if (card.isStrip) {
                if (strip)
                    break;
                strip = card;
            } else {
                if (card.natural.height >= 1.1)
                    break;
                above.push(card);
                width += card.natural.width;
                height = Math.max(height, card.natural.height);
            }
            if (width > (strip ? strip.natural.width : maxWidth) * 1.25)
                break;
            if (strip && above.length)
                stacks.push({ first: first, end: i + 1, strip: strip, above: above.slice(), natural: { width: width, height: height } });
        }
    }
    return stacks;
}

function measure(cards, stacks, scale, gap, margin, chrome) {
    for (var i = 0; i < cards.length; i++) {
        var card = cards[i];
        card.width = scale * card.natural.width + margin;
        card.height = scale * card.natural.height + chrome;
    }
    for (var j = 0; j < stacks.length; j++) {
        var stack = stacks[j];
        stack.topWidth = scale * stack.natural.width + stack.above.length * (margin + gap) - gap;
        stack.width = Math.max(stack.topWidth, stack.strip.width);
        stack.height = scale * stack.natural.height + chrome + gap + stack.strip.height;
    }
}

// All candidates here cover the same prefix. If one uses no more width,
// starts its last row no lower and ends no lower, it fits every continuation
// of the other. Keep just the candidates that still have an advantage.
function keepCandidate(candidates, prev, slot, width, top, bottom) {
    for (var i = candidates.length - 1; i >= 0; i--) {
        var old = candidates[i];
        if (old.width <= width && old.top <= top && old.bottom <= bottom)
            return;
        if (width <= old.width && top <= old.top && bottom <= old.bottom)
            candidates.splice(i, 1);
    }
    candidates.push({ prev: prev, slot: slot, width: width, top: top, bottom: bottom });
}

// At a fixed scale, extend the current row or start a new one after the
// shortest prefix. A slot consumes either one card or a whole stack.
function pack(options, width, height, gap) {
    var states = [[]];
    for (var i = 0; i < options.length; i++)
        states.push([]);
    states[0].push({ width: -gap, top: 0, bottom: 0 });

    function extend(prev, slot, top, used, bottom) {
        var w = used + gap + slot.width;
        var y = Math.max(bottom, top + slot.height);
        if (w <= width && y <= height)
            keepCandidate(states[slot.end], prev, slot, w, top, y);
    }

    // Bound work on crowded grids. Rank partial grids by area, charging
    // full width for finished rows and only the used width for the last.
    function byArea(a, b) {
        return (a.top - b.top) * width + a.width * (a.bottom - a.top) - b.width * (b.bottom - b.top);
    }

    // Share the search budget across the grid, keeping at least eight
    // alternatives per position even with hundreds of windows.
    var maxCandidates = Math.max(8, Math.ceil(1024 / options.length));
    for (var index = 0; index < options.length; index++) {
        var current = states[index];
        if (current.length > maxCandidates) {
            current.sort(byArea);
            current.length = maxCandidates;
        }
        var choices = options[index];
        var shortest = null;
        for (var c = 0; c < current.length; c++) {
            var row = current[c];
            if (!shortest || row.bottom < shortest.bottom)
                shortest = row;
            for (var j = 0; j < choices.length; j++)
                extend(row, choices[j], row.top, row.width, row.bottom);
        }
        if (index && shortest) {
            for (var k = 0; k < choices.length; k++)
                extend(shortest, choices[k], shortest.bottom + gap, -gap, 0);
        }
    }
    var finals = states[options.length];
    var best = null;
    for (var f = 0; f < finals.length; f++)
        if (!best || finals[f].bottom < best.bottom)
            best = finals[f];
    return best;
}

// Starting from the flat grid, search the same 4096 scale steps. At equal
// scale a stack must narrow the widest row to displace the flat grid.
function improveGrid(grid, cards, stacks, width, height, gap, margin, chrome, unit) {
    var options = cards.map(function (card) { return [card]; });
    for (var i = 0; i < stacks.length; i++)
        options[stacks[i].first].push(stacks[i]);

    var best = null;
    var upper = 4096;
    while (upper > grid.step + 1) {
        var mid = Math.floor((grid.step + upper) / 2);
        measure(cards, stacks, mid * unit, gap, margin, chrome);
        var candidate = pack(options, width, height, gap);
        if (candidate) {
            best = candidate;
            grid.step = mid;
        } else {
            upper = mid;
        }
    }
    if (!best && grid.step) {
        measure(cards, stacks, grid.step * unit, gap, margin, chrome);
        best = pack(options, grid.width - 1e-6, height, gap);
    }
    if (!best)
        return;
    grid.rows = [];
    while (best.slot) {
        var row = [];
        var top = best.top;
        while (best.slot && best.top === top) {
            row.unshift(best.slot);
            best = best.prev;
        }
        grid.rows.unshift(row);
    }
}

// Centre each row. Cards above a strip share a baseline just above it.
function compose(rows, width, height, gap) {
    var total = -gap;
    for (var r = 0; r < rows.length; r++) {
        var row = rows[r];
        row.width = -gap;
        row.height = 0;
        for (var i = 0; i < row.length; i++) {
            row.width += gap + row[i].width;
            row.height = Math.max(row.height, row[i].height);
        }
        total += gap + row.height;
    }
    var result = [];
    function place(card, x, y) {
        result[card.index] = { x: x, y: y, width: card.width, height: card.height };
    }
    var y = (height - total) / 2;
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        var line = rows[rowIndex];
        var x = (width - line.width) / 2;
        for (var col = 0; col < line.length; col++) {
            var slot = line[col];
            var space = line.height - slot.height;
            if (slot.strip) {
                var strip = slot.strip;
                var stripY = y + space / 2 + slot.height - strip.height;
                place(strip, x + (slot.width - strip.width) / 2, stripY);
                var left = x + (slot.width - slot.topWidth) / 2;
                for (var t = 0; t < slot.above.length; t++) {
                    var card = slot.above[t];
                    place(card, left, stripY - gap - card.height);
                    left += card.width + gap;
                }
            } else {
                place(slot, x, y + space * ((slot.index + rowIndex) % 3) / 2);
            }
            x += slot.width + gap;
        }
        y += line.height + gap;
    }
    return result;
}

// Card rectangles indexed like ratios, inset half a gap on every edge.
function computeLayout(ratios, width, height, gap, padding, footerHeight) {
    if (!ratios.length || width <= 0 || height <= 0)
        return [];
    var areaWidth = width - gap;
    var areaHeight = height - gap;
    var margin = padding * 2;
    var chrome = margin + (footerHeight > 0 ? footerHeight + padding : 0);
    if (areaWidth <= margin || areaHeight <= chrome)
        return [];

    var high = Math.min(areaWidth, areaHeight);
    var cards = [];
    for (var i = 0; i < ratios.length; i++) {
        var size = naturalSize(ratios[i]);
        cards.push({ index: i, end: i + 1, isStrip: isStrip(ratios[i]), natural: size });
        high = Math.min(high, (areaWidth - margin) / size.width, (areaHeight - chrome) / size.height);
    }

    var unit = Math.max(1, high) / 4096;
    var grid = flatGrid(cards, areaWidth, areaHeight, gap, margin, chrome, unit);
    var stacks = ratios.some(isStrip) ? stackOptions(cards) : [];
    if (stacks.length)
        improveGrid(grid, cards, stacks, areaWidth, areaHeight, gap, margin, chrome, unit);
    measure(cards, stacks, grid.step * unit, gap, margin, chrome);
    return compose(grid.rows, width, height, gap);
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
    var previewHeight = Math.min(maxPreviewHeight, maxPreviewWidth / ratio);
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

// Predict only on grids with strips, where a drop can change rows or leave
// every card exactly where it was. Compare in the original window order.
function reorderMarker(ratios, layout, from, to, width, height, gap, padding, footerHeight) {
    if (!layout || !layout[from] || !layout[to] || from === to)
        return null;
    var target = layout[to];
    var side = from < to ? "right" : "left";
    if (!ratios.some(isStrip))
        return { side: side, rect: target };

    var moved = ratios.slice();
    moved.splice(from, 1);
    moved.splice(to, 0, ratios[from]);
    var next = computeLayout(moved, width, height, gap, padding, footerHeight);
    if (next.length !== layout.length)
        return null;
    var landing = next.splice(to, 1)[0];
    next.splice(from, 0, landing);
    if (next.every(function (rect, i) {
        var before = layout[i];
        return Math.abs(rect.x - before.x) <= 0.5 && Math.abs(rect.y - before.y) <= 0.5
            && Math.abs(rect.width - before.width) <= 0.5 && Math.abs(rect.height - before.height) <= 0.5;
    }))
        return null;

    var neighbour = next[to];
    var overlap = landing.x < neighbour.x + neighbour.width - 0.5
        && neighbour.x < landing.x + landing.width - 0.5;
    if (overlap) {
        // Follow a vertical flip to the new gap only if it's already clear.
        // Otherwise mark the hovered card's edge until the grid moves.
        var below = landing.y > neighbour.y;
        var center = target.y + target.height / 2;
        var before = layout[from].y + layout[from].height / 2;
        var after = landing.y + landing.height / 2;
        var flips = below ? Math.min(before, after) <= center + 0.5 : Math.max(before, after) >= center - 0.5;
        var gapTop = below ? neighbour.y + neighbour.height : neighbour.y - gap;
        if (flips && !layout.some(function (card, i) {
            return i !== from && card.x < landing.x + landing.width && card.x + card.width > landing.x
                && card.y < gapTop + gap && card.y + card.height > gapTop;
        }))
            target = { x: landing.x, y: neighbour.y, width: landing.width, height: neighbour.height };
        side = below ? "bottom" : "top";
    } else if (centredBeside(neighbour, landing) || centredBeside(landing, neighbour)) {
        side = landing.x > neighbour.x ? "right" : "left";
    }
    return { side: side, rect: target };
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
