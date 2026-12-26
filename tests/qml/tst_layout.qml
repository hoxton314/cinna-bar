// Run by qmltestrunner, see tests/test_qml.py.
import QtQuick
import QtTest
import "../../shell/bar/DisplayLayout.js" as Layout

TestCase {
    name: "DisplayLayout"

    function monitor(name, x, y, more) {
        return Object.assign({ name: name, model: name, enabled: true, x: x, y: y, mode: "2560x1440@60", scale: 1,
                               transform: 0, modes: ["2560x1440@60", "1920x1080@60"] }, more);
    }
    function places(rows) { return rows.map(r => r.enabled ? r.name + " " + r.x + "," + r.y : r.name + " off").join(" | "); }

    function test_size() {
        compare(Layout.size(monitor("A", 0, 0, { scale: 1.25 })), { x: 2048, y: 1152 });
        compare(Layout.size(monitor("A", 0, 0, { transform: 3 })), { x: 1440, y: 2560 });
        compare(Layout.size(monitor("A", 0, 0, { mode: "preferred" })), { x: 1920, y: 1080 });
    }
    function test_row() {
        const row = [monitor("A", 0, 0), monitor("B", 2560, 0), monitor("C", 5120, 200)];
        compare(places(Layout.change(row, 0, { scale: 2 })), "A 0,0 | B 1280,0 | C 3840,200");
        compare(places(Layout.change(row, 1, { enabled: false })), "A 0,0 | B off | C 2560,200");
        compare(places(Layout.moveUp(row, 1)), "B 0,0 | A 2560,0 | C 5120,200");
        compare(places(row), "A 0,0 | B 2560,0 | C 5120,200", "the old rows are left alone");
    }
    function test_stack() {
        const stack = [monitor("A", 0, 0), monitor("B", 0, 1440)];
        compare(places(Layout.change(stack, 0, { scale: 1.25 })), "A 0,0 | B 0,1152");
        compare(places(Layout.change(stack, 0, { transform: 1 })), "A 0,0 | B 0,2560");
        compare(places(Layout.moveUp(stack, 1)), "B 0,0 | A 0,1440");
    }
    function test_enable() {
        const rows = [monitor("A", 0, 0), monitor("B", 0, 0, { enabled: false })];
        compare(places(Layout.change(rows, 1, { enabled: true })), "A 0,0 | B 2560,0");
    }
    function test_fit() {
        const saved = [monitor("A", 0, 0), monitor("B", 2560, 0)];
        compare(places(Layout.fit(saved, saved)), "A 0,0 | B 2560,0");
        compare(places(Layout.fit(saved, [monitor("B", 0, 0)])), "B 0,0", "without an unplugged monitor");
        compare(places(Layout.fit(saved, saved.concat(monitor("C", 0, 0)))), "A 0,0 | B 2560,0 | C 5120,0");
        const off = [monitor("A", 0, 0), monitor("B", 0, 0, { enabled: false })];
        compare(places(Layout.fit(off, [monitor("B", 0, 0)])), "B 0,0", "never without a picture");
        const other = monitor("B", 0, 0, { model: "New", mode: "1920x1080@60", modes: ["1920x1080@60"] });
        compare(Layout.fit(saved, [monitor("A", 0, 0), other])[1].mode, "1920x1080@60", "another monitor on the port");
    }
}
