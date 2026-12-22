// The Mandelbrot set, filling this item. Hold the left button to dive in where
// you point, the right one to come back up; the wheel does both, a middle
// click goes back to the start.
//
// orbit.py does the exact numbers, fractal.frag the drawing, Shot.qml holds one
// drawn picture. While you move, the last picture is stretched every frame and
// a new one is drawn behind it, so the motion stays smooth however long a
// picture takes. Nothing at all runs once the last one is finished.
import QtQuick
import Quickshell.Io

Item {
    id: root

    // Dark background, three main colours, highlights
    property list<color> colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]
    property real speed: 1 // how many times per second the picture doubles
    property bool interactive: true
    property string stateFile: "" // remembers the place, if set
    property url shader: Qt.resolvedUrl("fractal.frag.qsb")

    readonly property bool moving: held !== 0 || Math.abs(velocity) > 0.02 || Math.abs(wheel) > 0.01 || lost
    readonly property bool idle: !moving && !working

    // Back to the whole set
    function home() {
        held = 0;
        velocity = 0;
        wheel = 0;
        lost = false;
        jump(beginning);
    }

    readonly property real viewHeight: 2.7 // at depth 0, as in orbit.py
    readonly property real homeX: -0.7
    readonly property real deepest: 940 // where ordinary numbers end: 10^283

    // ── Where we are. Lengths are in view heights, from the reference point ──
    property real depth: 0 // zoomed 2^depth times
    property real cx: 0 // centre of the view
    property real cy: 0
    property var orbit: null // last answer of orbit.py; its `z` is where it was asked
    property var target: null // the spot we are diving to

    property int held: 0
    property real velocity: 0
    property real wheel: 0 // doublings the wheel still has to give
    property real px: 0 // pointer, from the centre of the view
    property real py: 0

    property bool stale: false // colours or size changed
    property bool working: false
    property bool lost: false // all the way up, but not back in the middle yet
    property real budget: 6 // tiles in one frame
    property Item front: a
    readonly property Item back: front === a ? b : a

    clip: true

    onColorsChanged: restyle.restart()
    onWidthChanged: restyle.restart()
    onHeightChanged: restyle.restart()
    Timer {
        id: restyle // once, after the last change
        interval: 200
        onTriggered: {
            root.stale = true;
            root.working = root.orbit !== null;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.colors[0]
    }
    component Placed: Shot {
        readonly property real zoom: Math.pow(2, root.depth - depth)
        shader: root.shader
        visible: quality >= 0 && zoom < 1e4
        width: u.width ?? 1
        height: u.height ?? 1
        z: root.front === this ? 1 : 0
        scale: zoom
        x: root.width / 2 + (cx * zoom - root.cx) * root.height - width / 2
        y: root.height / 2 + (cy * zoom - root.cy) * root.height - height / 2
    }
    Placed { id: a }
    Placed { id: b }

    // ── The exact numbers ───────────────────────────────────────────────
    property var asked: null
    property int questions: 0

    // Move the reference point by (dx, dy); `find` also looks for a target there
    function ask(dx, dy, find) {
        const from = orbit ?? saved;
        send({ re: from.re, im: from.im, bits: from.bits, dx: dx, dy: dy, z: depth, find: find, px: px, py: py });
    }
    function jump(to) {
        orbit = null;
        target = null;
        a.quality = b.quality = -1;
        a.busy = b.busy = false;
        a.shown = b.shown = 0;
        depth = to.z;
        cx = 0;
        cy = 0;
        send({ re: to.re, im: to.im, bits: to.bits, dx: to.x, dy: to.y, z: to.z, find: false, jump: true });
    }
    function send(question) {
        question.id = ++questions;
        asked = question;
        if (helper.running)
            helper.write(JSON.stringify(question) + "\n");
        else
            helper.running = true;
        rest.restart();
    }

    function answer(text) {
        const reply = JSON.parse(text);
        const q = asked;
        if (reply.id !== q?.id) // overtaken by a jump
            return;
        asked = null;
        reply.z = q.z;
        if (!q.jump) { // everything on screen is now measured from the new point
            const shift = shot => {
                const k = Math.pow(2, shot.depth - q.z);
                shot.cx -= q.dx * k;
                shot.cy -= q.dy * k;
            };
            shift(a);
            shift(b);
            const k = Math.pow(2, depth - q.z);
            cx -= q.dx * k;
            cy -= q.dy * k;
        }
        if (reply.target) {
            const k = Math.pow(2, depth - q.z);
            target = { x: reply.target[0] * k, y: reply.target[1] * k, z: q.z, px: q.px, py: q.py };
        } else {
            target = null;
        }
        orbit = reply;
        working = true;
    }

    Process {
        id: helper
        command: ["python3", decodeURIComponent(String(Qt.resolvedUrl("orbit.py")).replace(/^file:\/\//, ""))]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root.answer(line)
        }
        onStarted: write(JSON.stringify(root.asked) + "\n")
        onExited: {
            if (root.asked?.jump)
                running = true;
            else
                root.asked = null;
        }
    }
    Timer {
        id: rest // the helper isn't needed for long
        interval: 30000
        onTriggered: {
            if (root.idle && !root.asked)
                helper.running = false;
            else
                restart();
        }
    }

    // ── Every frame while something happens ─────────────────────────────
    FrameAnimation {
        running: root.moving || root.working
        onTriggered: {
            const dt = Math.min(frameTime, 0.1);
            if (root.orbit)
                root.travel(dt);
            root.draw(frameTime);
        }
    }

    function travel(dt) {
        const soft = rate => 1 - Math.exp(-dt * rate);
        velocity += (held * speed - velocity) * soft(6);
        const turn = wheel * soft(9);
        wheel -= turn;
        if (!moving) {
            velocity = 0;
            wheel = 0;
            return;
        }
        const next = Math.max(0, Math.min(deepest, depth + velocity * dt + turn));
        const k = Math.pow(2, next - depth);
        depth = next;
        if (target)
            target = Object.assign({}, target, { x: target.x * k, y: target.y * k });

        if (k > 1 && target && held > 0) {
            // keep the target still on screen while it slides under the pointer
            const tx = target.x / k - cx, ty = target.y / k - cy;
            cx = target.x - (tx + (px - tx) * soft(1.5));
            cy = target.y - (ty + (py - ty) * soft(1.5));
        } else {
            cx = (cx + px) * k - px;
            cy = (cy + py) * k - py;
        }
        // coming up, end with the whole set in the middle
        if ((k < 1 || lost) && depth < 3) {
            const h = viewHeight * Math.pow(2, -depth);
            cx += ((homeX - orbit.x) / h - cx) * soft(2);
            cy += (-orbit.y / h - cy) * soft(2);
            lost = depth === 0 && Math.hypot((homeX - orbit.x) / h - cx, orbit.y / h + cy) > 0.002;
        } else {
            lost = false;
        }

        if (asked)
            return;
        const off = target ? Math.hypot(target.x - cx - px, target.y - cy - py) : 0;
        if (held > 0 && (!target || depth - target.z > 1.5 || (off > 0.12 && Math.hypot(px - target.px, py - target.py) > 0.05))) {
            ask(cx + px, cy + py, true);
        } else if (Math.hypot(cx, cy) > 1.5 || depth > orbit.z + 2 || depth < orbit.z - 30) {
            ask(cx, cy, false);
        }
    }

    function draw(took) {
        const shot = back;
        if (shot.busy) {
            if (shot.shown >= shot.count) { // the last tiles are on screen
                shot.busy = false;
                front = shot;
            } else {
                budget = took > 0.024 ? Math.max(1, budget * 0.7) : Math.min(shot.count, budget * 1.15);
                shot.shown = Math.min(shot.count, shot.shown + Math.max(1, Math.floor(budget / (shot.u.samples ** 2))));
                if (shot.quality === 0 || !moving)
                    return;
            }
        }
        if (!orbit || asked?.jump)
            return;

        const same = front.quality >= 0 && !stale && front.depth === depth && Math.abs(front.cx - cx) < 1e-9 && Math.abs(front.cy - cy) < 1e-9;
        if (moving) {
            if (!same)
                start(0);
        } else if (!same || front.quality < 1) {
            save();
            start(1);
        } else if (front.quality < 2) {
            start(2);
        } else {
            working = false;
        }
    }

    function start(quality) {
        const screenDensity = Screen.devicePixelRatio;
        // coming up, draw what is about to come into view as well
        const extent = quality === 0 && velocity + wheel < 0 ? 1.5 : 1;
        const whole = Math.floor(depth);
        // furthest pixel from the reference point
        const reach = Math.hypot(Math.abs(cx) + width / height / 2 * extent, Math.abs(cy) + extent / 2) * viewHeight;
        const row = Math.floor(whole - Math.log2(reach)) - orbit.from;
        const jump = orbit.skip[Math.max(0, Math.min(orbit.skip.length - 1, row))];
        stale = false;
        working = true;
        back.draw({
            file: orbit.file,
            size: orbit.size,
            limit: orbit.limit,
            skip: jump[0],
            slopeX: jump[1],
            slopeY: jump[2],
            slopeE: jump[3],
            x: cx,
            y: cy,
            width: width * extent,
            height: height * extent,
            viewHeight: height,
            heightM: viewHeight * Math.pow(2, whole - depth),
            heightE: -whole,
            density: screenDensity * (quality === 0 ? 0.6 : 1),
            samples: quality === 2 ? 2 : 1,
            colors: Array.from(colors)
        }, cx, cy, depth, quality);
    }

    // ── The mouse ───────────────────────────────────────────────────────
    function point(x, y) {
        px = (x - width / 2) / height;
        py = (y - height / 2) / height;
    }
    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: event => {
            root.point(event.x, event.y);
            if (event.button === Qt.MiddleButton) {
                root.home();
                return;
            }
            root.target = null;
            root.held = event.button === Qt.LeftButton ? 1 : -1;
        }
        onPositionChanged: event => root.point(event.x, event.y)
        onReleased: root.held = 0
        onCanceled: root.held = 0
        onWheel: event => {
            root.point(event.x, event.y);
            root.wheel += event.angleDelta.y / 120 * 0.4 * (event.inverted ? -1 : 1);
        }
    }

    // ── Remember the place ──────────────────────────────────────────────
    readonly property var beginning: ({ re: "0", im: "0", bits: 0, x: homeX / viewHeight, y: 0, z: 0 })
    property var saved: beginning
    FileView {
        id: place
        path: root.stateFile
        blockLoading: true
        printErrors: false
    }
    function save() {
        if (stateFile)
            place.setText(JSON.stringify({ re: orbit.re, im: orbit.im, bits: orbit.bits, x: cx, y: cy, z: depth }) + "\n");
    }
    Component.onCompleted: {
        if (stateFile) {
            try {
                const last = JSON.parse(place.text());
                if (/^-?\d+$/.test(last.re) && /^-?\d+$/.test(last.im) && [last.bits, last.x, last.y, last.z].every(Number.isFinite))
                    saved = last;
            } catch (e) {}
        }
        jump(saved);
    }
}
