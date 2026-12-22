pragma Singleton

// Colours and metrics from the "theme" settings. The defaults, in Config.qml,
// are the Tokyo Night palette.
import QtQuick

QtObject {
    readonly property var values: Config.settings.theme

    readonly property color background:     values.background
    readonly property color foreground:     values.foreground
    readonly property color bright:         values.bright
    readonly property color accent:         values.accent

    readonly property color cyan:           values.cyan
    readonly property color green:          values.green
    readonly property color yellow:         values.yellow
    readonly property color orange:         values.orange
    readonly property color red:            values.red
    readonly property color purple:         values.purple
    readonly property color gray:           values.gray
    readonly property color grayDark:       values.grayDark

    readonly property color pill:           values.pill
    readonly property color pillActive:     values.pillActive
    readonly property color pillActiveText: values.pillActiveText
    readonly property color divider:        gray

    readonly property int barHeight:        values.barHeight
    readonly property int pillHeight:       barHeight - 8
    readonly property int radius:           values.radius
    readonly property string fontFamily:    values.fontFamily
    readonly property int fontSize:         values.fontSize
}
