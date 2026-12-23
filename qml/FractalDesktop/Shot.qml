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
    // left where it was on screen when the view went elsewhere
    property bool parked: false

    required property url shader // until the first picture
    property bool busy: false
    readonly property int count: tiles.count
    property real shown: 0 // tiles drawn so far
    property var u: ({}) // what the shader gets, only changed by draw()

    readonly property int columns: 20
    readonly property int rows: 13

    function draw(uniforms, x, y, z, level) {
        shown = 0;
        busy = true;
        cx = x;
        cy = y;
        depth = z;
        quality = level;
        parked = false;
        // an orbit that tiles still use has to stay: a change draws them all again
        const source = "file://" + uniforms.file;
        let free = null, same = null;
        for (let i = 0; i < orbits.count; i++) {
            const image = orbits.itemAt(i);
            if (String(image.source) === source)
                same = image;
            else if (!free && !used(image))
                free = image;
        }
        picture = same ?? free ?? orbits.itemAt(0);
        picture.source = source;
        u = uniforms;
    }

    property Image picture: null
    function used(image) {
        for (let i = 0; i < tiles.count; i++)
            if (tiles.itemAt(i).orbit === image)
                return true;
        return false;
    }
    Repeater {
        id: orbits
        model: 3
        Image {
            visible: false
            cache: false
            smooth: false
        }
    }

    Repeater {
        id: tiles
        model: root.columns * root.rows

        ShaderEffect {
            required property int index
            readonly property int column: index % root.columns
            readonly property int row: Math.floor(index / root.columns)
            // all over the place, so that the slow tiles don't come one after another
            readonly property int rank: index * 97 % count
            readonly property int count: root.columns * root.rows
            readonly property real density: u.density ?? 1
            // whole pixels, so that the picture is shown exactly as drawn
            readonly property int across: Math.ceil((u.width ?? 1) * density / root.columns)
            readonly property int down: Math.ceil((u.height ?? 1) * density / root.rows)

            // Everything about a tile changes when its turn comes, not for all of
            // them at once: that would hold up a frame. They stay visible, out of
            // sight, because a hidden one loses its texture.
            property var u: ({})
            readonly property bool due: rank < root.shown
            onDueChanged: {
                if (due) {
                    orbit = root.picture;
                    u = root.u;
                }
            }
            visible: u.file !== undefined
            // one pixel more, so that no gap shows between two tiles
            width: (across + 1) / density
            height: (down + 1) / density
            x: column * across / density
            y: row * down / density
            blending: false
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: Qt.size(across + 1, down + 1)

            fragmentShader: u.shader ?? root.shader
            property var orbit: null
            readonly property real unit: 1 / (u.viewHeight ?? 1)
            property real pixel: unit / density
            property point origin: Qt.point((u.x ?? 0) + (x - (u.width ?? 0) / 2) * unit, (u.y ?? 0) + (y - (u.height ?? 0) / 2) * unit)
            property size span: Qt.size(width * unit, height * unit)
            property point slope: u.slope ?? Qt.point(0, 0)
            property real heightM: u.heightM ?? 1
            property int heightE: u.heightE ?? 0
            property int slopeE: u.slopeE ?? 0
            property int skip: u.skip ?? 1
            property int size: u.size ?? 2
            property int total: u.total ?? 2
            property int limit: u.limit ?? 0
            property int samples: u.samples ?? 1
            property color c0: u.colors?.[0] ?? "black"
            property color c1: u.colors?.[1] ?? "black"
            property color c2: u.colors?.[2] ?? "black"
            property color c3: u.colors?.[3] ?? "black"
            property color c4: u.colors?.[4] ?? "black"
        }
    }
}
