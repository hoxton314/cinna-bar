// Text in a panel. Plain, because names of networks and devices come from strangers.
import QtQuick
import ".."

Text {
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 3
    color: Theme.foreground
    textFormat: Text.PlainText
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}
