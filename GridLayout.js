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

// Largest scale in [0, cap] where sum_i max_j (s * k + c) + extra <= budget.
// Each group's max is convex, non-decreasing, and piecewise-linear in s, so
// solving along the active supporting line at s converges to the exact root.
function maxLinearScale(groups, extra, budget, cap) {
    var scale = cap;
    if (!isFinite(scale)) {
        var minSlope = 0;
        var minConstant = extra;
        for (var a = 0; a < groups.length; a++) {
            var bs = groups[a];
            var minK = bs[0].k;
            var minC = bs[0].c;
            for (var b = 1; b < bs.length; b++) {
                if (bs[b].k < minK)
                    minK = bs[b].k;
                if (bs[b].c < minC)
                    minC = bs[b].c;
            }
            minSlope += minK;
            minConstant += minC;
        }
        if (minConstant >= budget || !(minSlope > 0))
            return 0;
        scale = (budget - minConstant) / minSlope;
    }
    var maxSteps = 2;
    for (var groupIndex = 0; groupIndex < groups.length; groupIndex++)
        maxSteps += groups[groupIndex].length - 1;
    for (var step = 0; step < maxSteps; step++) {
        var slope = 0;
        var constant = extra;
        for (var i = 0; i < groups.length; i++) {
            var branches = groups[i];
            var best = branches[0];
            var bestValue = scale * best.k + best.c;
            for (var j = 1; j < branches.length; j++) {
                var value = scale * branches[j].k + branches[j].c;
                if (value > bestValue || (value === bestValue && branches[j].k < best.k)) {
                    best = branches[j];
                    bestValue = value;
                }
            }
            slope += best.k;
            constant += best.c;
        }
        if (constant >= budget || !(slope > 0))
            return 0;
        var next = (budget - constant) / slope;
        if (next >= scale - 1e-9)
            return Math.min(scale, next);
        scale = next;
    }
    return Math.max(0, scale);
}

// A slot placed in a row: one or more vertical tiers of side-by-side cards.
// Ordinary cards are single-tier slots; a wide strip can sit in a lower tier
// underneath adjacent shorter cards.
function makeSlot(tiers, padding, gap, chromeHeight) {
    var widthBranches = [];
    var totalHeight = 0;
    for (var t = 0; t < tiers.length; t++) {
        var tier = tiers[t];
        var width = 0;
        var height = 0;
        for (var i = 0; i < tier.length; i++) {
            width += tier[i].width;
            height = Math.max(height, tier[i].height);
        }
        var fixed = tier.length * padding * 2 + Math.max(0, tier.length - 1) * gap;
        widthBranches.push({ k: width, c: fixed });
        totalHeight += height;
    }
    return {
        tiers: tiers,
        widthBranches: widthBranches,
        heightBranch: {
            k: totalHeight,
            c: tiers.length * chromeHeight + Math.max(0, tiers.length - 1) * gap
        }
    };
}

function slotWidthAt(slot, scale) {
    var width = 0;
    for (var i = 0; i < slot.widthBranches.length; i++)
        width = Math.max(width, scale * slot.widthBranches[i].k + slot.widthBranches[i].c);
    return width;
}

function slotHeightAt(slot, scale) {
    return scale * slot.heightBranch.k + slot.heightBranch.c;
}

// Packs wide horizontal strips (ratio >= 3) beneath adjacent shorter cards,
// keeping list contiguity. `mask` selects per-strip (bitmask) or uniform
// (boolean) `keepShortest`, capping additional neighbors at the shortest
// neighbor's height so a taller second neighbor does not inflate the stack.
// Returns null if no strip can be stacked.
function buildStackedSlots(entries, padding, gap, chromeHeight, stripIndices, mask) {
    var owner = [];
    for (var init = 0; init < entries.length; init++)
        owner.push(-1);
    var merged = {};

    for (var stripPos = 0; stripPos < stripIndices.length; stripPos++) {
        var idx = stripIndices[stripPos];
        var strip = entries[idx];
        var keepShortest = typeof mask === "boolean" ? mask : ((mask & (1 << stripPos)) !== 0);
        // Allow up to 1.25x strip width so two 16:9 / 16:10 cards fit above a
        // full-envelope strip while keeping the top tier balanced over it.
        var budgetWidth = strip.width * 1.25;
        var left = idx - 1;
        var right = idx + 1;
        var topWidth = 0;
        var maxHeight = 1.1;
        var picked = [];
        function canPick(candidateIndex) {
            if (candidateIndex < 0 || candidateIndex >= entries.length
                    || owner[candidateIndex] !== -1 || entries[candidateIndex].ratio >= 3)
                return false;
            var candidate = entries[candidateIndex];
            // Keep tall portrait cards in their own full-height column, and
            // honor the shortest-neighbor height cap when requested.
            if (candidate.height >= maxHeight + (keepShortest && picked.length > 0 ? 1e-9 : 0))
                return false;
            return topWidth + candidate.width <= budgetWidth;
        }
        while (true) {
            var okLeft = canPick(left);
            var okRight = canPick(right);
            if (!okLeft && !okRight)
                break;
            var take = okLeft && (!okRight || entries[left].height <= entries[right].height) ? left : right;
            owner[take] = idx;
            topWidth += entries[take].width;
            if (keepShortest && picked.length === 0)
                maxHeight = entries[take].height;
            picked.push(take);
            if (take === left)
                left--;
            else
                right++;
        }
        if (picked.length > 0) {
            picked.sort(function (a, b) { return a - b; });
            var topTier = [];
            for (var p = 0; p < picked.length; p++)
                topTier.push(entries[picked[p]]);
            merged[idx] = [topTier, [strip]];
        }
    }

    var slots = [];
    var stacked = false;
    for (var slotIndex = 0; slotIndex < entries.length; slotIndex++) {
        if (owner[slotIndex] !== -1)
            continue;
        var tiers = merged[slotIndex] || [[entries[slotIndex]]];
        if (tiers.length > 1)
            stacked = true;
        slots.push(makeSlot(tiers, padding, gap, chromeHeight));
    }
    return stacked ? slots : null;
}

// For every row count up to maxRows, the slots split, in order, into the rows
// that fit the width at the largest scale: rowsByCount[r] holds r rows. A row
// of n slots spends their fixed paddings and n - 1 gaps before previews get any
// width, so many small slots in a row can leave them none. Rows keep the list
// order, so the grid reads left to right and top to bottom in the order the
// windows are listed. Ties fill the upper rows first.
function orderedRows(slots, maxRows, width, gap) {
    var count = slots.length;
    var singleK = [0];
    var singleC = [0];
    var multiIndices = [];
    for (var index = 0; index < count; index++) {
        var branches = slots[index].widthBranches;
        if (branches.length === 1) {
            singleK.push(singleK[index] + branches[0].k);
            singleC.push(singleC[index] + branches[0].c);
        } else {
            singleK.push(singleK[index]);
            singleC.push(singleC[index]);
            multiIndices.push(index);
        }
    }

    // The exact scale at which the slots from `first` up to `last` fill the
    // width, or 0 when their paddings and gaps leave the previews none.
    function rowScale(first, last) {
        var countInRow = last - first;
        var rowGap = (countInRow - 1) * gap;
        var k = singleK[last] - singleK[first];
        var c = singleC[last] - singleC[first];
        if (multiIndices.length === 0)
            return Math.max(0, (width - c - rowGap) / k);
        var groups = [];
        for (var m = 0; m < multiIndices.length; m++) {
            var mi = multiIndices[m];
            if (mi >= last)
                break;
            if (mi >= first)
                groups.push(slots[mi].widthBranches);
        }
        if (groups.length === 0)
            return Math.max(0, (width - c - rowGap) / k);
        if (k > 0 || c > 0)
            groups.push([{ k: k, c: c }]);
        return maxLinearScale(groups, rowGap, width, Infinity);
    }

    // largest[r][i]: the largest scale at which the first i slots fit in r
    // rows, the last of which starts at split[r][i].
    var largest = [[Number.MAX_VALUE]];
    var split = [[]];

    // The scale of the first `last` slots in `row` rows when the last row
    // starts at `start`: the rows above lose scale as start moves right, and
    // the last row gains it.
    function splitScale(row, start, last) {
        return Math.min(largest[row - 1][start], rowScale(start, last));
    }

    for (var row = 1; row <= maxRows; row++) {
        largest.push([]);
        split.push([]);
        // The best start is where the scale stops rising. One more slot only
        // moves it right, so each row count is a single pass. Ties move on,
        // so the upper rows fill first; widths summed in a different order
        // differ in the last bits. The first row starts at the first slot.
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
            rows.unshift({ slots: slots.slice(begin, stop) });
            stop = begin;
        }
        rowsByCount[rowCount] = rows;
    }
    return rowsByCount;
}

// The largest scale <= cap at which the rows fit the area: each row within its
// width, and the rows and the gaps between them within its height.
function fittingScale(rows, width, height, gap, cap) {
    var heightGroups = [];
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        var rowSlots = rows[rowIndex].slots;
        var branches = [];
        for (var slotIndex = 0; slotIndex < rowSlots.length; slotIndex++)
            branches.push(rowSlots[slotIndex].heightBranch);
        heightGroups.push(branches);
    }
    var scale = maxLinearScale(heightGroups, Math.max(0, rows.length - 1) * gap, height, cap);
    if (!(scale > 0))
        return 0;
    for (var r = 0; r < rows.length; r++) {
        var slots = rows[r].slots;
        var widthGroups = [];
        for (var s = 0; s < slots.length; s++)
            widthGroups.push(slots[s].widthBranches);
        scale = maxLinearScale(widthGroups, Math.max(0, slots.length - 1) * gap, width, scale);
        if (!(scale > 0))
            return 0;
    }
    return scale;
}

// Places the rows, centred, at a scale at which they fit.
function composeRows(rows, scale, width, height, gap, padding, chromeHeight) {
    var measuredRows = [];
    var totalHeight = 0;
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        var rowSlots = rows[rowIndex].slots;
        var placedSlots = [];
        var totalWidth = Math.max(0, rowSlots.length - 1) * gap;
        var rowHeight = 0;
        for (var slotIndex = 0; slotIndex < rowSlots.length; slotIndex++) {
            var slot = rowSlots[slotIndex];
            var placedSlot = {
                slot: slot,
                width: slotWidthAt(slot, scale),
                height: slotHeightAt(slot, scale)
            };
            placedSlots.push(placedSlot);
            totalWidth += placedSlot.width;
            rowHeight = Math.max(rowHeight, placedSlot.height);
        }
        measuredRows.push({ slots: placedSlots, width: totalWidth, height: rowHeight });
        totalHeight += rowHeight;
    }
    totalHeight += Math.max(0, measuredRows.length - 1) * gap;

    var verticalGap = measuredRows.length > 1 ? gap : 0;
    var y = (height - totalHeight) / 2;
    var result = [];
    for (var outputRow = 0; outputRow < measuredRows.length; outputRow++) {
        var row = measuredRows[outputRow];
        var horizontalGap = row.slots.length > 1 ? gap : 0;
        var x = (width - row.width) / 2;
        for (var s = 0; s < row.slots.length; s++) {
            var placed = row.slots[s];
            var tiers = placed.slot.tiers;
            var slotAlign = tiers.length === 1 ? ((tiers[0][0].index + outputRow) % 3) / 2 : 0.5;
            var tierY = y + (row.height - placed.height) * slotAlign;
            for (var tierIndex = 0; tierIndex < tiers.length; tierIndex++) {
                var tier = tiers[tierIndex];
                var tierWidth = Math.max(0, tier.length - 1) * gap;
                var tierHeight = 0;
                var cards = [];
                for (var cardIndex = 0; cardIndex < tier.length; cardIndex++) {
                    var entry = tier[cardIndex];
                    var card = {
                        index: entry.index,
                        width: scale * entry.width + padding * 2,
                        height: scale * entry.height + chromeHeight
                    };
                    cards.push(card);
                    tierWidth += card.width;
                    tierHeight = Math.max(tierHeight, card.height);
                }
                var cardX = x + (placed.width - tierWidth) / 2;
                // Cards above a stacked strip rest evenly on the gap above it.
                var cardAlign = tierIndex < tiers.length - 1 ? 1 : 0;
                for (var c = 0; c < cards.length; c++) {
                    var placedCard = cards[c];
                    result[placedCard.index] = {
                        x: cardX,
                        y: tierY + (tierHeight - placedCard.height) * cardAlign,
                        width: placedCard.width,
                        height: placedCard.height
                    };
                    cardX += placedCard.width + gap;
                }
                tierY += tierHeight + gap;
            }
            x += placed.width + horizontalGap;
        }
        y += row.height + verticalGap;
    }
    return result;
}

// Card rectangles for windows of the given aspect ratios, indexed like ratios
// and placed in that order. Every row count that fits is tried and the largest
// cards win; when wide horizontal strips are present, a row-level stacked
// arrangement is also evaluated and chosen when it enlarges the cards or
// tightens the row at equal scale.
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
        entries.push({ index: index, ratio: ratios[index], width: natural.width, height: natural.height });
    }
    var stripIndices = [];
    for (var stripCandidate = 0; stripCandidate < count; stripCandidate++) {
        if (entries[stripCandidate].ratio < 3)
            continue;
        var hasLeft = stripCandidate > 0 && entries[stripCandidate - 1].ratio < 3 && entries[stripCandidate - 1].height < 1.1;
        var hasRight = stripCandidate + 1 < count && entries[stripCandidate + 1].ratio < 3 && entries[stripCandidate + 1].height < 1.1;
        if (hasLeft || hasRight)
            stripIndices.push(stripCandidate);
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

    function solve(slots) {
        var maxRows = Math.max(1, Math.min(slots.length, Math.floor((availableHeight + gap) / (chromeHeight + gap))));
        var rowsByCount = orderedRows(slots, maxRows, availableWidth, gap);
        var best = null;
        var bestScale = 0;
        for (var rowCount = 1; rowCount <= maxRows; rowCount++) {
            // Scales step down to a 4096th of high: more rows must make the cards
            // a whole step larger to win, and a grid that fits only below the
            // first step lays out nothing.
            var fitting = fittingScale(rowsByCount[rowCount], availableWidth, availableHeight, gap, high);
            var scale = Math.min(4095, Math.floor(fitting / high * 4096)) * high / 4096;
            if (scale > bestScale) {
                best = rowsByCount[rowCount];
                bestScale = scale;
            }
        }
        if (!best)
            return null;
        var maxRowWidth = 0;
        for (var r = 0; r < best.length; r++) {
            var rowSlots = best[r].slots;
            var rowWidth = Math.max(0, rowSlots.length - 1) * gap;
            for (var s = 0; s < rowSlots.length; s++)
                rowWidth += slotWidthAt(rowSlots[s], bestScale);
            maxRowWidth = Math.max(maxRowWidth, rowWidth);
        }
        return { rows: best, scale: bestScale, maxRowWidth: maxRowWidth };
    }

    function isBetter(candidate, current) {
        if (!candidate)
            return false;
        if (!current || candidate.scale > current.scale + 1e-6)
            return true;
        return Math.abs(candidate.scale - current.scale) <= 1e-6
            && candidate.maxRowWidth < current.maxRowWidth - 1e-6;
    }

    var flatSlots = [];
    for (var flatIndex = 0; flatIndex < entries.length; flatIndex++)
        flatSlots.push(makeSlot([[entries[flatIndex]]], padding, gap, chromeHeight));
    var chosen = solve(flatSlots);

    if (stripIndices.length > 0 && entries.length >= 2) {
        var masks = stripIndices.length <= 4 ? [] : [false, true];
        if (stripIndices.length <= 4) {
            for (var mask = 0; mask < (1 << stripIndices.length); mask++)
                masks.push(mask);
        }
        for (var maskIndex = 0; maskIndex < masks.length; maskIndex++) {
            var candidateSlots = buildStackedSlots(entries, padding, gap, chromeHeight, stripIndices, masks[maskIndex]);
            if (!candidateSlots)
                continue;
            var stacked = solve(candidateSlots);
            if (isBetter(stacked, chosen))
                chosen = stacked;
        }
    }

    if (!chosen)
        return [];
    var layout = composeRows(chosen.rows, chosen.scale, availableWidth, availableHeight, gap, padding, chromeHeight);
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

// Where a dragged card lands when dropped onto targetIndex: returns null when
// reordering leaves every window in the same rectangle (e.g. dropping a wide
// strip onto a card already stacked above it), otherwise { side, rect } naming
// which edge of target's current rectangle the drop marker belongs on.
function reorderMarker(ratios, currentLayout, draggedIndex, targetIndex, width, height, gap, padding, footerHeight) {
    if (!currentLayout || draggedIndex < 0 || targetIndex < 0
            || draggedIndex === targetIndex
            || draggedIndex >= ratios.length || targetIndex >= ratios.length)
        return null;
    var hasStrip = false;
    for (var check = 0; check < ratios.length; check++) {
        if (ratios[check] >= 3) {
            hasStrip = true;
            break;
        }
    }
    if (!hasStrip)
        return { side: draggedIndex < targetIndex ? "right" : "left", rect: currentLayout[targetIndex] };
    var order = [];
    for (var i = 0; i < ratios.length; i++)
        order.push(i);
    var moved = order.splice(draggedIndex, 1)[0];
    order.splice(targetIndex, 0, moved);
    var nextRatios = [];
    for (var j = 0; j < order.length; j++)
        nextRatios.push(ratios[order[j]]);
    var nextLayout = computeLayout(nextRatios, width, height, gap, padding, footerHeight);
    if (nextLayout.length !== currentLayout.length)
        return null;
    var changed = false;
    var draggedNext = null;
    var targetNext = null;
    for (var k = 0; k < order.length; k++) {
        var originalIndex = order[k];
        var before = currentLayout[originalIndex];
        var after = nextLayout[k];
        if (originalIndex === draggedIndex)
            draggedNext = after;
        if (originalIndex === targetIndex)
            targetNext = after;
        if (!before || !after
                || Math.abs(after.x - before.x) > 0.5
                || Math.abs(after.y - before.y) > 0.5
                || Math.abs(after.width - before.width) > 0.5
                || Math.abs(after.height - before.height) > 0.5)
            changed = true;
    }
    if (!changed || !draggedNext || !targetNext)
        return null;
    var draggedRect = currentLayout[draggedIndex];
    var targetRect = currentLayout[targetIndex];
    var draggedCenterBefore = draggedRect.y + draggedRect.height / 2;
    var targetCenterBefore = targetRect.y + targetRect.height / 2;
    var draggedCenterAfter = draggedNext.y + draggedNext.height / 2;
    var horizontalOverlap = draggedNext.x < targetNext.x + targetNext.width - 0.5
        && targetNext.x < draggedNext.x + draggedNext.width - 0.5;
    var side;
    var rect = targetRect;
    if (horizontalOverlap && draggedNext.y >= targetNext.y + targetNext.height - 0.5) {
        side = "bottom";
        if (draggedCenterBefore <= targetCenterBefore + 0.5 || draggedCenterAfter <= targetCenterBefore + 0.5)
            rect = { x: draggedNext.x, y: targetNext.y, width: draggedNext.width, height: targetNext.height };
    } else if (horizontalOverlap && draggedNext.y + draggedNext.height <= targetNext.y + 0.5) {
        side = "top";
        if (draggedCenterBefore >= targetCenterBefore - 0.5 || draggedCenterAfter >= targetCenterBefore - 0.5)
            rect = { x: draggedNext.x, y: targetNext.y, width: draggedNext.width, height: targetNext.height };
    } else if (centredBeside(targetNext, draggedNext) || centredBeside(draggedNext, targetNext)) {
        side = draggedNext.x + draggedNext.width / 2 >= targetNext.x + targetNext.width / 2 ? "right" : "left";
    } else {
        side = draggedIndex < targetIndex ? "right" : "left";
    }
    return { side: side, rect: rect };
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
