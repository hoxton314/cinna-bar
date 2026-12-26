// Run by qmltestrunner, see tests/test_qml.py.
import QtQuick
import QtTest
import "../../shell/bar/PanelFocus.js" as Focus

Item {
    Item {
        id: tree
        Item { id: one; activeFocusOnTab: true }
        Column {
            Item { id: two; activeFocusOnTab: true; Item { id: three; activeFocusOnTab: true } }
            Item { visible: false; Item { activeFocusOnTab: true } }
            Item { enabled: false; activeFocusOnTab: true }
        }
    }
    TestCase {
        name: "PanelFocus"

        //   [title          switch]     0
        //   [a] [b] [c]                 1 2 3
        //   [row        [d] [e]   ]     4, with 5 and 6 inside
        //                    [far]      7
        readonly property var panel: [
            { x: 340, y: 0, width: 40, height: 20 },
            { x: 0, y: 30, width: 50, height: 20 }, { x: 60, y: 30, width: 50, height: 20 }, { x: 120, y: 30, width: 50, height: 20 },
            { x: 0, y: 60, width: 380, height: 40 }, { x: 240, y: 70, width: 50, height: 20 }, { x: 300, y: 70, width: 50, height: 20 },
            { x: 320, y: 110, width: 60, height: 20 }
        ]
        function test_next_data() {
            const left = [-1, 0], right = [1, 0], up = [0, -1], down = [0, 1];
            return [["first", -1, down, 0], ["last", -1, up, 7], ["to a line without anything below", 0, down, 3],
                    ["along", 1, right, 2], ["back", 2, left, 1], ["stays at the end", 3, right, -1], ["into the list", 2, down, 4],
                    ["to the buttons of a row", 4, right, 5], ["between them", 5, right, 6], ["and back", 6, left, 5],
                    ["out of the row", 5, left, 4], ["down from a button", 5, down, 7], ["up from a button", 6, up, 3],
                    ["up to the row", 7, up, 4], ["top", 0, up, -1], ["bottom", 7, down, -1]]
                .map(row => ({ tag: row[0], from: row[1], step: row[2], to: row[3] }));
        }
        function test_next(row) { compare(Focus.next(panel, row.from, row.step[0], row.step[1]), row.to); }

        function test_controls() {
            const found = Focus.controls(tree);
            compare(found.length, 3);
            for (let i = 0; i < 3; i++) verify(found[i] === [one, two, three][i]);
        }
    }
}
