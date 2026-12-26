.pragma library
// Arrow keys in a panel: from one control to the nearest one in that direction.

// Everything Tab stops at, in the same order.
function controls(item) {
    let found = [];
    for (const child of item.children)
        if (child.visible && child.enabled)
            found = found.concat(child.activeFocusOnTab ? [child] : [], controls(child));
    return found;
}

function inside(a, b) {
    return a.x >= b.x && a.y >= b.y && a.x + a.width <= b.x + b.width && a.y + a.height <= b.y + b.height;
}

// How far apart two stretches are, 0 if they overlap.
function gap(a, length, b, other) { return Math.max(0, b - a - length, a - b - other); }

// Index of the next rectangle, or -1. `from` is -1 when nothing has the focus yet.
function next(rects, from, dx, dy) {
    if (from < 0) return dx + dy > 0 ? 0 : rects.length - 1;
    const a = rects[from];
    let best = -1, least = Infinity;
    for (let i = 0; i < rects.length; i++) {
        if (i === from) continue;
        const b = rects[i];
        let cost;
        if (inside(b, a) || inside(a, b)) {
            // The buttons of a row are inside it: right goes in, left comes back out.
            if (dy || inside(b, a) !== dx > 0) continue;
            cost = dx > 0 ? b.x - a.x - 1e6 : 1e6;
        } else {
            const ahead = dx > 0 ? b.x - a.x - a.width : dx < 0 ? a.x - b.x - b.width
                        : dy > 0 ? b.y - a.y - a.height : a.y - b.y - b.height;
            const aside = dx ? gap(a.y, a.height, b.y, b.height) : gap(a.x, a.width, b.x, b.width);
            // Left and right stay in the line. Up and down never skip one.
            if (ahead < -4 || (dx && aside)) continue;
            cost = ahead * 10 + aside + Math.abs(dx ? a.y - b.y : a.x - b.x) / 100;
        }
        if (cost < least) {
            best = i;
            least = cost;
        }
    }
    return best;
}
