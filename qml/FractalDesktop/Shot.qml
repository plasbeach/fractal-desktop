// One picture of the fractal, drawn a few tiles at a time so that a slow, deep
// one never holds up the desktop. Each tile is drawn once and then kept.
import QtQuick

Item {
    id: root

    // Where it is: centre in view heights from the reference point, and depth
    property real cx: 0
    property real cy: 0
    property real depth: 0
    property int quality: -1 // -1: nothing in it, 0: while moving, 1: sharp, 2: smoothed

    property url shader
    property bool busy: false
    readonly property int count: tiles.count
    property real shown: 0 // tiles drawn so far
    property var u: ({}) // what the shader gets, only changed by draw()

    readonly property int columns: 12
    readonly property int rows: 8

    function draw(uniforms, x, y, z, level) {
        shown = 0;
        busy = true;
        cx = x;
        cy = y;
        depth = z;
        quality = level;
        picture.source = "file://" + uniforms.file;
        u = uniforms;
    }

    Image {
        id: picture
        visible: false
        cache: false
        smooth: false
    }

    Repeater {
        id: tiles
        model: root.columns * root.rows

        ShaderEffect {
            required property int index
            readonly property int column: index % root.columns
            readonly property int row: Math.floor(index / root.columns)
            // from the middle outwards
            readonly property int rank: {
                const far = i => Math.hypot((i % root.columns + 0.5) / root.columns - 0.5, (Math.floor(i / root.columns) + 0.5) / root.rows - 0.5) * 1000 + i / 1000;
                const mine = far(index);
                let n = 0;
                for (let i = 0; i < root.columns * root.rows; i++)
                    if (far(i) < mine)
                        n++;
                return n;
            }
            readonly property real density: root.u.density ?? 1
            // whole pixels, so that the picture is shown exactly as drawn
            readonly property int across: Math.ceil((root.u.width ?? 1) * density / root.columns)
            readonly property int down: Math.ceil((root.u.height ?? 1) * density / root.rows)

            visible: rank < root.shown
            // one pixel more, so that no gap shows between two tiles
            width: (across + 1) / density
            height: (down + 1) / density
            x: column * across / density
            y: row * down / density
            blending: false
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: Qt.size(across + 1, down + 1)

            fragmentShader: root.shader
            property var orbit: picture
            readonly property real unit: 1 / (root.u.viewHeight ?? 1)
            property real pixel: unit / density
            property point origin: Qt.point((root.u.x ?? 0) + (x - (root.u.width ?? 0) / 2) * unit, (root.u.y ?? 0) + (y - (root.u.height ?? 0) / 2) * unit)
            property size span: Qt.size(width * unit, height * unit)
            property point slope: Qt.point(root.u.slopeX ?? 0, root.u.slopeY ?? 0)
            property real heightM: root.u.heightM ?? 1
            property int heightE: root.u.heightE ?? 0
            property int slopeE: root.u.slopeE ?? 0
            property int skip: root.u.skip ?? 1
            property int size: root.u.size ?? 2
            property int limit: root.u.limit ?? 0
            property int samples: root.u.samples ?? 1
            property color c0: root.u.colors?.[0] ?? "black"
            property color c1: root.u.colors?.[1] ?? "black"
            property color c2: root.u.colors?.[2] ?? "black"
            property color c3: root.u.colors?.[3] ?? "black"
            property color c4: root.u.colors?.[4] ?? "black"
        }
    }
}
