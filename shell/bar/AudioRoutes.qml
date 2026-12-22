import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: watcher
    required property bool opened
    required property var nodes
    // Port availability can change without adding or removing a node.
    property var selectableIds: []
    onOpenedChanged: if (opened) refresh.restart(); else selectableIds = []
    onNodesChanged: {
        if (opened) refresh.restart();
        else selectableIds = [];
    }
    Process {
        running: watcher.opened
        command: ["env", "LC_ALL=C", "pactl", "subscribe"]
        stdout: SplitParser {
            onRead: line => {
                if (line.includes(" on card #")) refresh.restart();
            }
        }
    }
    Timer {
        id: refresh
        interval: 80
        onTriggered: {
            if (!watcher.opened) return;
            if (routes.running) restart();
            else routes.running = true;
        }
    }
    Process {
        id: routes
        command: ["python3", Quickshell.shellPath("scripts/audio-routes.py")]
        stdout: StdioCollector {
            onStreamFinished: if (watcher.opened)
                watcher.selectableIds = text.trim() ? JSON.parse(text) : []
        }
    }

}
