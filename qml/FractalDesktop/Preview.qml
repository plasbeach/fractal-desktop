// Small still picture of a whole fractal, to choose one. Much lighter than a
// Fractal: drawn once, and again only when its colours or size change.
import QtQuick

ShaderEffect {
    id: root

    property string kind: "mandelbrot"
    property list<color> colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]

    readonly property var fractal: Kinds.all[kind] ?? Kinds.all.mandelbrot
    readonly property real density: Screen.devicePixelRatio

    blending: false
    layer.enabled: true
    layer.smooth: true
    layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * density)), Math.max(1, Math.ceil(height * density)))

    fragmentShader: Qt.resolvedUrl("preview.qsb")
    property real pixel: fractal.view[2] / Math.max(1, height * density)
    property point centre: Qt.point(fractal.view[0], fractal.view[1])
    property size span: Qt.size(fractal.view[2] * width / Math.max(1, height), fractal.view[2])
    property point seed: fractal.seed ? Qt.point(fractal.seed[0], fractal.seed[1]) : Qt.point(0, 0)
    property int julia: fractal.seed ? 1 : 0
    property int power: fractal.power
    property color c0: colors[0]
    property color c1: colors[1]
    property color c2: colors[2]
    property color c3: colors[3]
    property color c4: colors[4]
}
