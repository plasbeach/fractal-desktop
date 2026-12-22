// A fractal filling this item. Hold the left button to dive in where you point,
// the right one to come back up; the wheel does both, a middle click goes back
// to the start.
//
// orbit.py does the exact numbers, fractal.frag the drawing, Shot.qml holds one
// drawn picture. While you move, the last picture is stretched every frame. The
// next one is drawn out of sight a few tiles per frame, for the place where the
// view will be by then, and fades in. Nothing at all runs once the last one is
// finished.
import QtQuick
import Quickshell.Io

Item {
    id: root

    property string kind: "mandelbrot"
    // Dark background, three colours (the second one leads), highlights
    property list<color> colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]
    property real speed: 1 // how many times per second the picture doubles
    property bool drift: false // zoom in slowly on its own, forever
    property real driftSpeed: 0.15
    property bool paused: false // hold the drift, to save power
    property bool interactive: true
    property string stateFile: "" // remembers the place, if set

    readonly property var kinds: Kinds.all
    readonly property var fractal: kinds[kind] ?? kinds.mandelbrot

    readonly property bool drifting: drift && !paused
    readonly property bool moving: held !== 0 || drifting || Math.abs(velocity) > 0.004 || Math.abs(wheel) > 0.01 || Math.hypot(ux, uy) > 0.002 || lost
    readonly property bool idle: !moving && !working

    // Back to the whole thing
    function home() {
        jump(beginning());
    }

    readonly property real viewHeight: fractal.view[2] // at depth 0
    readonly property real deepest: 940 // where ordinary numbers end: 10^283

    // ── Where we are. Lengths are in view heights, from the reference point ──
    property real depth: 0 // zoomed 2^depth times
    property real cx: 0 // centre of the view
    property real cy: 0
    property var orbit: null // last answer of orbit.py; its `z` is where it was asked
    property var target: null // the spot we are diving to

    property int held: 0
    property real velocity: 0 // doublings per second
    property real ux: 0 // sideways, view heights per second
    property real uy: 0
    property real wheel: 0 // doublings the wheel still has to give
    property real px: 0 // pointer, from the centre of the view
    property real py: 0
    property bool lost: false // all the way up, but not back in the middle yet

    property bool stale: false // colours or size changed
    property bool working: false

    clip: true

    onColorsChanged: restyle.restart()
    onWidthChanged: restyle.restart()
    onHeightChanged: restyle.restart()
    Timer {
        id: restyle // once, after the last change
        interval: 150
        onTriggered: {
            root.stale = true;
            root.working = root.orbit !== null;
        }
    }
    // together: the place to go back to belongs to the kind
    onKindChanged: Qt.callLater(load)
    onStateFileChanged: Qt.callLater(load)
    Component.onCompleted: Qt.callLater(load)

    Rectangle {
        anchors.fill: parent
        color: root.colors[0]
    }

    // front: the picture on screen, last: the one it replaces while it fades in,
    // back: the one being drawn, out of sight below the background
    property Item front: a
    property Item last: b
    property Item back: c
    component Placed: Shot {
        shader: Qt.resolvedUrl("square.qsb")
        property real zoom: Math.pow(2, root.depth - depth)
        property real spotX: root.width / 2 + (cx * zoom - root.cx) * root.height - width / 2
        property real spotY: root.height / 2 + (cy * zoom - root.cy) * root.height - height / 2
        visible: quality >= 0 && zoom < 1e4
        width: u.width ?? 1
        height: u.height ?? 1
        z: root.front === this ? 2 : root.last === this ? 1 : -1
        scale: zoom
        x: spotX
        y: spotY
        function park() {
            const at = [x, y, scale];
            parked = true;
            [x, y, scale] = at;
        }
        function follow() {
            scale = Qt.binding(() => zoom);
            x = Qt.binding(() => spotX);
            y = Qt.binding(() => spotY);
        }
        NumberAnimation on opacity {
            id: fade
            running: false
            from: 0
            to: 1
            duration: 220
        }
        function appear() { fade.restart(); }
        function solid() { fade.stop(); opacity = 1; }
    }
    Placed { id: a }
    Placed { id: b }
    Placed { id: c }

    // ── The exact numbers ───────────────────────────────────────────────
    property var asked: null
    property int questions: 0

    // Move the reference point by (dx, dy); `find` also looks for a target there
    function ask(dx, dy, find) {
        send({ re: orbit.re, im: orbit.im, bits: orbit.bits, dx: dx, dy: dy, z: depth, find: find, px: px, py: py });
    }
    function jump(to) {
        for (const shot of [a, b, c]) { // keep showing the old place meanwhile
            if (shot === back) {
                shot.quality = -1;
                shot.shown = 0;
                shot.busy = false;
            } else if (shot.quality >= 0) {
                shot.park();
            }
        }
        orbit = null;
        target = null;
        held = 0;
        velocity = ux = uy = wheel = 0;
        lost = false;
        depth = to.z;
        cx = 0;
        cy = 0;
        send({ re: to.re, im: to.im, bits: to.bits, dx: to.x, dy: to.y, z: to.z, find: false, jump: true });
    }
    function send(question) {
        question.id = ++questions;
        question.kind = kind;
        question.height = viewHeight;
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
        const k = Math.pow(2, depth - q.z);
        if (!q.jump) { // everything on screen is now measured from the new point
            for (const shot of [a, b, c]) {
                const s = Math.pow(2, shot.depth - q.z);
                shot.cx -= q.dx * s;
                shot.cy -= q.dy * s;
            }
            cx -= q.dx * k;
            cy -= q.dy * k;
        }
        const before = target ? { x: target.x - q.dx * k, y: target.y - q.dy * k } : { x: cx + px, y: cy + py };
        if (reply.target) {
            target = { x: reply.target[0] * k, y: reply.target[1] * k, z: q.z, px: q.px, py: q.py };
            // diving to another point starts with the same motion as before,
            // the spring in advance() then brings it round
            ux += (target.x - before.x) * velocity * Math.LN2;
            uy += (target.y - before.y) * velocity * Math.LN2;
        } else {
            target = null;
        }
        orbit = reply;
        working = true;
        if (drifting)
            save();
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
        interval: root.interactive ? 30000 : 3000
        onTriggered: {
            if (root.idle && !root.asked)
                helper.running = false;
            else
                restart();
        }
    }

    // ── Every frame while something happens ─────────────────────────────
    property real tick: 1 / 60 // time between two frames when all goes well
    property real power: 1.2 // sharp pictures this computer can draw per second
    // Never zoom so fast that the next picture comes when this one is a blur
    readonly property real fastest: Math.max(0.3, Math.min(1.5, power * 1.2))
    property bool late: false // a frame was missed during this picture

    FrameAnimation {
        running: root.moving || root.working
        onRunningChanged: warmup = 4
        property int warmup: 4
        onTriggered: {
            // the first frames after a rest say nothing about the speed
            if (warmup > 0) {
                warmup--;
            } else {
                root.tick = Math.max(0.004, Math.min(root.tick * 1.002, frameTime));
                if (frameTime > root.tick * 1.7 + 0.002 && !root.late) {
                    root.late = true;
                    root.power = Math.max(0.05, root.power * 0.75);
                }
            }
            if (root.orbit)
                root.travel(Math.min(smoothFrameTime, 0.05));
            root.draw();
        }
    }

    // How fast the view m should be going. The wheel leaves some way to go,
    // which the view catches up with
    function pace(m) {
        const v = m.held !== 0 ? m.held * speed : Math.abs(m.wheel) > 0.01 ? m.wheel * 4 : drifting ? driftSpeed : 0;
        return Math.max(-fastest, Math.min(fastest, v));
    }
    // Move the view m by dt. Also used to see where it will be in a moment.
    function advance(m, dt) {
        const soft = rate => 1 - Math.exp(-dt * rate);
        const wanted = pace(m);
        m.velocity += (wanted - m.velocity) * soft(5);
        const step = m.velocity * dt;
        m.wheel = m.wheel * step > 0 ? Math.sign(m.wheel) * Math.max(0, Math.abs(m.wheel) - Math.abs(step)) : m.wheel;
        const next = Math.max(0, Math.min(deepest, m.depth + step));
        const k = Math.pow(2, next - m.depth);
        m.depth = next;

        // the point that stays still on screen
        const at = m.target ? { x: m.target.x - m.cx, y: m.target.y - m.cy } : { x: m.px, y: m.py };
        if (m.target)
            m.target = Object.assign({}, m.target, { x: m.target.x * k, y: m.target.y * k });
        m.cx = (m.cx + at.x) * k - at.x;
        m.cy = (m.cy + at.y) * k - at.y;

        if (m.target && wanted > 0 && m.wheel === 0) { // a spring slides it under the pointer
            const w = m.held !== 0 ? 1.8 : 0.5;
            m.ux += ((m.px - at.x) * w * w - 2 * w * m.ux) * dt;
            m.uy += ((m.py - at.y) * w * w - 2 * w * m.uy) * dt;
        } else {
            m.ux -= m.ux * soft(5);
            m.uy -= m.uy * soft(5);
        }
        m.cx -= m.ux * dt;
        m.cy -= m.uy * dt;

        // coming up, end with the whole thing in the middle
        if ((k < 1 || m.lost) && m.depth < 3) {
            const h = viewHeight * Math.pow(2, -m.depth);
            const hx = (fractal.view[0] - orbit.x) / h, hy = (fractal.view[1] - orbit.y) / h;
            m.cx += (hx - m.cx) * soft(2);
            m.cy += (hy - m.cy) * soft(2);
            m.lost = m.depth === 0 && Math.hypot(hx - m.cx, hy - m.cy) > 0.002;
        } else {
            m.lost = false;
        }
        return m;
    }
    function here() {
        return { depth: depth, cx: cx, cy: cy, target: target, held: held, velocity: velocity, ux: ux, uy: uy, wheel: wheel, px: px, py: py, lost: lost };
    }

    function travel(dt) {
        if (!moving) {
            velocity = ux = uy = wheel = 0;
            return;
        }
        if (drifting && held === 0)
            px = py = 0;
        const m = advance(here(), dt);
        velocity = m.velocity;
        ux = m.ux;
        uy = m.uy;
        wheel = m.wheel;
        lost = m.lost;
        target = m.target;
        cx = m.cx;
        cy = m.cy;
        depth = m.depth;

        if (drifting && held === 0 && depth >= deepest) { // and round again
            home();
            return;
        }
        if (asked)
            return;
        const diving = held > 0 || (drifting && held === 0);
        if (diving && (!target || depth - target.z > 1.5 || Math.hypot(px - target.px, py - target.py) > 0.08))
            ask(cx + px, cy + py, true);
        else if (Math.hypot(cx, cy) > 1.5 || depth > orbit.z + 2 || depth < orbit.z - 30)
            ask(cx, cy, false);
    }

    function draw() {
        const shot = back;
        if (shot.busy) {
            if (shot.shown < shot.count) {
                if (shot.quality === 0 || !moving) {
                    shot.shown = Math.min(shot.count, shot.shown + shot.count * tick / shot.u.time);
                    return;
                }
                // you started to move: this one is no use any more
            } else { // the last tiles are on screen
                shot.busy = false;
                if (!late)
                    power = Math.min(2.5, power * 1.08);
                late = false;
                back = last;
                last = front;
                front = shot;
                last.solid();
                shot.appear();
            }
        }
        if (!orbit || asked?.jump)
            return;

        const same = front.quality >= 0 && !front.parked && !stale && front.depth === depth && Math.abs(front.cx - cx) < 1e-9 && Math.abs(front.cy - cy) < 1e-9;
        // on a slow computer, a new place or new colours first show a rough picture
        const rough = power < 2 && (front.parked || front.quality < 0 || stale);
        if (moving || rough) {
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
        let m = here();
        let density = 1, time = 0.5;
        if (quality === 0) {
            // as sharp as fits in the time it takes to zoom a little further
            const fast = moving ? Math.max(Math.abs(velocity), Math.abs(pace(m)), 0.05) : 1;
            time = Math.max(0.4, Math.min(3, 0.3 / fast));
            density = Math.max(0.5, Math.min(1, Math.sqrt(power * time)));
            time = Math.max(time, density * density / power);
            // going up, it has to cover the view until the next one is there
            const ahead = Math.min(3, pace(m) < 0 ? time * 2 : time);
            for (let t = 0; t < ahead; t += 1 / 30)
                advance(m, 1 / 30);
        } else {
            time = (quality === 2 ? 3 : 1) / power;
        }
        const whole = Math.floor(m.depth);
        // furthest pixel from the reference point
        const reach = Math.hypot(Math.abs(m.cx) + width / height / 2, Math.abs(m.cy) + 0.5) * viewHeight;
        const row = Math.floor(whole - Math.log2(reach)) - orbit.from;
        const jump = orbit.skip[Math.max(0, Math.min(orbit.skip.length - 1, row))];
        stale = false;
        working = true;
        back.solid();
        back.follow();
        back.draw({
            shader: Qt.resolvedUrl(fractal.shader + ".qsb"),
            time: time,
            file: orbit.file,
            size: orbit.size,
            total: orbit.total,
            limit: orbit.limit,
            skip: jump[0],
            slope: Qt.point(jump[1], jump[2]),
            slopeE: jump[3],
            x: m.cx,
            y: m.cy,
            width: width,
            height: height,
            viewHeight: height,
            heightM: viewHeight * Math.pow(2, whole - m.depth),
            heightE: -whole,
            density: Screen.devicePixelRatio * density,
            samples: quality === 2 ? 2 : 1,
            colors: Array.from(colors)
        }, m.cx, m.cy, m.depth, quality);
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
            root.loose();
            root.held = event.button === Qt.LeftButton ? 1 : -1;
        }
        onPositionChanged: event => root.point(event.x, event.y)
        onReleased: root.held = 0
        onCanceled: root.held = 0
        onWheel: event => {
            root.point(event.x, event.y);
            root.loose();
            const more = event.angleDelta.y / 120 * 0.3 * (event.inverted ? -1 : 1);
            // turning the wheel wildly doesn't pile up
            root.wheel = Math.max(-1.2, Math.min(1.2, (root.wheel * more < 0 ? 0 : root.wheel) + more));
        }
    }
    // From now on it zooms around the pointer, without a jolt
    function loose() {
        if (target) {
            ux += (cx + px - target.x) * velocity * Math.LN2;
            uy += (cy + py - target.y) * velocity * Math.LN2;
        }
        target = null;
    }

    // ── Remember the place ──────────────────────────────────────────────
    function beginning() {
        return { re: "0", im: "0", bits: 0, x: fractal.view[0] / viewHeight, y: fractal.view[1] / viewHeight, z: 0 };
    }
    FileView {
        id: place
        path: root.stateFile
        blockLoading: true
        printErrors: false
    }
    property string loaded: ""
    function load() {
        const which = kind + "\n" + stateFile;
        if (which === loaded)
            return;
        loaded = which;
        let to = beginning();
        if (stateFile) {
            try {
                const last = JSON.parse(place.text());
                if ((last.kind ?? "mandelbrot") === kind && /^-?\d+$/.test(last.re) && /^-?\d+$/.test(last.im) && [last.bits, last.x, last.y, last.z].every(Number.isFinite))
                    to = last;
            } catch (e) {}
        }
        jump(to);
    }
    function save() {
        if (stateFile && orbit)
            place.setText(JSON.stringify({ kind: kind, re: orbit.re, im: orbit.im, bits: orbit.bits, x: cx, y: cy, z: depth }) + "\n");
    }
}
