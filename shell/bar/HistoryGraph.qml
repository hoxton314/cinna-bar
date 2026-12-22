import QtQuick
import ".."

Canvas {
    id: graph
    required property var samples
    required property color tint
    property real maximum: 100
    property int span: 60000
    onMaximumChanged: requestPaint()
    onSpanChanged: requestPaint()
    height: 72
    onSamplesChanged: requestPaint()
    onTintChanged: requestPaint()
    onPaint: {
        if (height <= 4 || width <= 0) return;
        const c = getContext("2d");
        c.clearRect(0, 0, width, height);
        c.strokeStyle = Theme.grayDark;
        c.lineWidth = 0.5;
        for (let y = 2; y <= height; y += (height - 4) / 4) {
            c.beginPath(); c.moveTo(0, y); c.lineTo(width, y); c.stroke();
        }
        if (!samples.length) return;
        const now = Date.now();
        let x, y, start;
        c.beginPath();
        for (const point of samples) {
            if (now - point.time > span) continue;
            x = width - (now - point.time) * width / span;
            y = height - 2 - point.value * (height - 4) / maximum;
            if (start === undefined) { start = x; c.moveTo(x, y); }
            else c.lineTo(x, y);
        }
        if (start === undefined) return;
        c.strokeStyle = tint;
        c.lineWidth = 2;
        c.stroke();
        c.lineTo(x, height); c.lineTo(start, height); c.closePath();
        c.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, 0.13);
        c.fill();
        c.beginPath(); c.arc(x, y, 3, 0, 2 * Math.PI);
        c.fillStyle = tint; c.fill();
    }
}
