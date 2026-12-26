.pragma library
// Positions of the monitors in the Displays panel. Rows are plain objects as
// returned by scripts/displays.py. Every function returns new ones.

function size(row) {
    // "preferred" has no size, so assume the most common one.
    const [width, height] = (/^\d+x\d+/.exec(row.mode)?.[0] ?? "1920x1080").split("x").map(Number);
    // Odd transforms are 90 and 270 degree rotations.
    const turned = row.transform % 2;
    return { x: Math.round((turned ? height : width) / row.scale), y: Math.round((turned ? width : height) / row.scale) };
}

// Close gaps, so that the pointer can reach every monitor, and start at 0x0.
function compact(rows) {
    for (const axis of ["x", "y"]) {
        let edge = 0, shift = 0;
        for (const row of rows.filter(r => r.enabled).sort((a, b) => a[axis] - b[axis])) {
            row[axis] += shift;
            if (row[axis] > edge || (edge === 0 && row[axis] < 0)) {
                shift += edge - row[axis];
                row[axis] = edge;
            }
            edge = Math.max(edge, row[axis] + size(row)[axis]);
        }
    }
    return rows;
}

// `row` used to take up `old`. Push away what its new size would cover.
function grow(rows, row, old) {
    const now = size(row);
    for (const axis of ["x", "y"]) {
        const edge = row[axis] + old[axis], delta = now[axis] - old[axis];
        if (delta > 0)
            for (const other of rows)
                if (other !== row && other.enabled && other[axis] >= edge) other[axis] += delta;
    }
}

// Side by side, none above another.
function isRow(rows) {
    let edge = -Infinity;
    return rows.filter(r => r.enabled).sort((a, b) => a.x - b.x).every(r => {
        const free = r.x >= edge;
        edge = r.x + size(r).x;
        return free;
    });
}

// A single row in the order of the list.
function line(rows) {
    let x = 0;
    for (const row of rows) {
        if (!row.enabled) continue;
        row.x = x;
        x += size(row).x;
    }
    return compact(rows);
}

function change(rows, index, changes) {
    rows = rows.map(r => Object.assign({}, r));
    const row = rows[index], before = size(row), single = isRow(rows), appears = changes.enabled && !row.enabled;
    Object.assign(row, changes);
    if (appears) {
        const others = rows.filter(r => r.enabled && r !== row);
        row.x = Math.max(0, ...others.map(r => r.x + size(r).x));
        row.y = Math.min(...others.map(r => r.y), Infinity);
        if (row.y === Infinity) row.y = 0;
    } else if (row.enabled) {
        grow(rows, row, before);
    }
    return single ? line(rows) : compact(rows);
}

// Swap with the previous monitor in the list, on the desktop too.
function moveUp(rows, index) {
    rows = rows.map(r => Object.assign({}, r));
    const single = isRow(rows), row = rows[index], other = rows[index - 1];
    rows[index] = other;
    rows[index - 1] = row;
    if (single) return line(rows);
    if (row.enabled && other.enabled) {
        [row.x, row.y, other.x, other.y] = [other.x, other.y, row.x, row.y];
        grow(rows, row, size(other));
        grow(rows, other, size(row));
    }
    return compact(rows);
}

// A saved layout for the monitors connected now: without the missing ones, and
// with new ones at the end.
function fit(saved, connected) {
    const find = (rows, name) => rows.find(r => r.name === name);
    let rows = saved.filter(s => find(connected, s.name))
        .map(s => Object.assign({}, s, { modes: find(connected, s.name).modes, model: find(connected, s.name).model }));
    const missing = rows.length < saved.length;
    for (const now of connected) {
        const index = rows.findIndex(r => r.name === now.name);
        const old = find(saved, now.name);
        if (index < 0) {
            rows.push(Object.assign({}, now, { enabled: false }));
            if (now.enabled) rows = change(rows, rows.length - 1, { enabled: true });
        } else if (old.model !== now.model && !now.modes.includes(old.mode)) {
            // Another monitor on the same port.
            rows = change(rows, index, { mode: now.mode, scale: now.scale });
        }
    }
    if (!rows.some(r => r.enabled))
        rows.forEach((r, i) => rows = change(rows, i, { enabled: true }));
    return missing ? compact(rows) : rows;
}
