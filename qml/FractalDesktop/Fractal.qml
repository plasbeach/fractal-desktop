// A fractal filling this item. Hold the left button to dive in where you point,
// the right one to come back up; a middle click goes back to the start.
//
// orbit.py does the exact numbers, fractal.frag the drawing, Shot.qml holds one
// drawn picture. While you move, the last picture is stretched every frame. The
// next one is drawn out of sight a few tiles per frame, for the place where the
// view will be by then, and fades in. It has more pixels than the screen, so that
// stretching it doesn't show, and the one for where you stop is the final one.
// Nothing at all runs once that is finished.
import QtQuick
import Quickshell.Io

Item {
    id: root

    property string kind: "mandelbrot"
    // Dark background, three colours (the second one leads), highlights
    property list<color> colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]
    property real speed: 0.2 // how many times per second the picture doubles
    property bool drift: false // zoom in slowly on its own, forever
    property real driftSpeed: 0.04
    property bool paused: false // hold the drift, to save power
    property bool interactive: true
    property string stateFile: "" // remembers the place, if set

    readonly property var kinds: Kinds.all
    readonly property var fractal: kinds[kind] ?? kinds.mandelbrot

    readonly property bool drifting: drift && !paused
    readonly property bool moving: held !== 0 || drifting || !still(root)
    readonly property bool coasting: moving && held === 0 && !drifting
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
    property real px: 0 // pointer, from the centre of the view
    property real py: 0
    function still(m) {
        return Math.abs(m.velocity) < 0.004 && Math.hypot(m.ux, m.uy) < 0.002 && !m.lost;
    }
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
        property real cost: 1 // compared with a sharp picture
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
            duration: quality > 0 ? 600 : 300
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
        velocity = ux = uy = 0;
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
            // the picture being drawn would be for the wrong place
            if (back.busy && back.shown < back.count * 0.6 && Math.hypot(target.x - before.x, target.y - before.y) > 0.15)
                back.busy = false;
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
    property real power: 2.5 // sharp pictures this computer can draw per second
    // Only use this much of it for zooming: the rest of the desktop needs some too
    readonly property real share: 0.5
    // A picture drawn 1.3 times as dense as the screen can be stretched 2^0.53
    // times before it looks soft. Never zoom faster than the next one comes, nor
    // than 0.4: slow is what makes it smooth.
    readonly property real dense: 1.3
    readonly property real stretch: 0.53
    readonly property real fastest: Math.max(0.1, Math.min(0.4, power * share * stretch / (dense * dense)))
    property real late: 0 // frames missed lately
    property real time: 1 // that this picture takes

    FrameAnimation {
        running: root.moving || root.working
        onRunningChanged: warmup = 4
        property int warmup: 4
        property var recent: []
        onTriggered: {
            // the first frames after a rest say nothing about the speed
            if (warmup > 0) {
                warmup--;
            } else {
                // a single short frame says nothing: compare with the shorter ones
                // of the last half second
                recent.push(frameTime);
                if (recent.length > 30)
                    recent.shift();
                const short = [...recent].sort((a, b) => a - b)[Math.floor(recent.length / 4)];
                root.tick = Math.max(0.004, Math.min(root.tick * 1.002, recent.length < 12 ? 1 : short));
                // one now and then is something else on this computer
                if (frameTime <= root.tick * 1.7 + 0.002) {
                    root.late = Math.max(0, root.late - 0.015);
                } else if (root.back.busy && ++root.late > 2.5) {
                    root.late = 0;
                    root.power = Math.max(0.05, root.power * 0.7);
                    root.time = Math.min(30, root.time / 0.7);
                }
            }
            if (root.orbit)
                root.travel(Math.min(smoothFrameTime, 0.05));
            root.draw();
        }
    }

    // How fast the view m should be going
    function pace(m) {
        const v = m.held !== 0 ? m.held * speed : drifting ? driftSpeed : 0;
        return Math.max(-fastest, Math.min(fastest, v));
    }
    // Move the view m by dt. Also used to see where it will be in a moment.
    function advance(m, dt) {
        const soft = rate => 1 - Math.exp(-dt * rate);
        const wanted = pace(m);
        // exact, so that it stops at the same place whatever the frame rate
        const step = wanted * dt + (m.velocity - wanted) * soft(5) / 5;
        m.velocity += (wanted - m.velocity) * soft(5);
        const next = Math.max(0, Math.min(deepest, m.depth + step));
        const k = Math.pow(2, next - m.depth);
        m.depth = next;

        // the point that stays still on screen
        const at = m.target ? { x: m.target.x - m.cx, y: m.target.y - m.cy } : { x: m.px, y: m.py };
        if (m.target)
            m.target = Object.assign({}, m.target, { x: m.target.x * k, y: m.target.y * k });
        m.cx = (m.cx + at.x) * k - at.x;
        m.cy = (m.cy + at.y) * k - at.y;

        if (m.target && wanted > 0) { // a spring slides it under the pointer
            const w = m.held !== 0 ? 0.9 : 0.3;
            m.ux += ((m.px - at.x) * w * w - 2 * w * m.ux) * dt;
            m.uy += ((m.py - at.y) * w * w - 2 * w * m.uy) * dt;
            m.cx -= m.ux * dt;
            m.cy -= m.uy * dt;
        } else {
            m.cx -= m.ux * soft(5) / 5;
            m.cy -= m.uy * soft(5) / 5;
            m.ux -= m.ux * soft(5);
            m.uy -= m.uy * soft(5);
        }

        // coming up, end with the whole thing in the middle
        if ((k < 1 || m.lost) && m.depth < 3) {
            const h = viewHeight * Math.pow(2, -m.depth);
            const hx = (fractal.view[0] - orbit.x) / h, hy = (fractal.view[1] - orbit.y) / h;
            const back = soft(m.depth === 0 ? 1 : 2 * Math.abs(m.velocity));
            m.cx += (hx - m.cx) * back;
            m.cy += (hy - m.cy) * back;
            m.lost = m.depth === 0 && Math.hypot(hx - m.cx, hy - m.cy) > 0.0005;
        } else {
            m.lost = false;
        }
        return m;
    }
    function here() {
        return { depth: depth, cx: cx, cy: cy, target: target, held: held, velocity: velocity, ux: ux, uy: uy, px: px, py: py, lost: lost };
    }

    function travel(dt) {
        if (!moving) {
            velocity = ux = uy = 0;
            // the last bit, less than a pixel, to where the picture was drawn for
            const shot = back.busy ? back : front;
            if (shot.quality > 0 && !shot.parked && Math.abs(shot.depth - depth) < 0.003 && Math.hypot(shot.cx - cx, shot.cy - cy) < 0.003) {
                depth = shot.depth;
                cx = shot.cx;
                cy = shot.cy;
            }
            return;
        }
        if (drifting && held === 0)
            px = py = 0;
        const m = advance(here(), dt);
        velocity = m.velocity;
        ux = m.ux;
        uy = m.uy;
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
            // you started to move or let go: this one is for the wrong place
            const useful = shot.quality === 0 ? !coasting : !moving || coasting;
            if (!useful) {
                shot.busy = false;
            } else if (shot.shown < shot.count) {
                shot.shown = Math.min(shot.count, shot.shown + shot.count * tick / time);
                return;
            } else if (coasting && shot.depth > depth + 0.02) {
                return; // doesn't fill the screen yet
            } else { // the last tiles are on screen
                shot.busy = false;
                // it went well: maybe it can do a bit more than this
                if (late < 1)
                    power = Math.max(power, Math.min(12, power * 1.15, 1.6 * shot.cost / time));
                back = last;
                last = front;
                front = shot;
                last.solid();
                shot.appear();
            }
        }
        if (!orbit || asked?.jump)
            return;

        // Straight to the final picture if that is a matter of a second. On a slow
        // computer a sharp one goes first, and before it a rough one of a new place
        const quick = power > 1.6;
        const fresh = front.quality < 0 || front.parked || stale;
        const m = moving ? landing() : here();
        const same = !fresh && Math.abs(front.depth - m.depth) < 0.003 && Math.hypot(front.cx - m.cx, front.cy - m.cy) < 0.003;
        // The first use of each Shot takes a moment: get that over with at the start
        const unused = [a, b, c].filter(shot => !shot.u.file).length;
        if ((moving && !coasting) || (fresh && power < 0.6) || unused > 1) {
            start(0);
        } else if (!same || front.quality < 1) {
            start(quick ? 2 : 1);
        } else if (front.quality < 2) {
            start(2);
        } else if (!moving) {
            save();
            working = false;
        }
    }
    // Where the view comes to a stop after letting go
    function landing() {
        const m = here();
        for (let t = 0; t < 5 && !still(m); t += 1 / 60)
            advance(m, 1 / 60);
        return m;
    }

    function start(quality) {
        let m = here();
        let density = 1, samples = quality === 2 ? 2 : 1, cost = quality === 2 ? 3 : 1;
        // no hurry when the picture on screen is good already
        let time = front.parked || front.quality < 0 || stale ? cost / power : Math.max(1, 1.3 * cost / power);
        if (quality === 0) {
            const fast = moving ? Math.max(Math.abs(velocity), Math.abs(pace(m))) : 2;
            time = moving ? Math.max(0.5, Math.min(4, stretch / Math.max(fast, 0.01))) : 0.35;
            const spare = power * (moving ? share : 1);
            density = Math.max(0.5, Math.min(dense, Math.sqrt(spare * time)));
            cost = density * density;
            time = Math.max(time, cost / spare);
            // going up, it has to cover the view until the next one is there
            const ahead = Math.min(8, pace(m) < 0 ? time * 2 : time);
            for (let t = 0; t < ahead; t += 1 / 30)
                advance(m, 1 / 30);
        } else {
            m = landing();
        }
        const whole = Math.floor(m.depth);
        // furthest pixel from the reference point
        const reach = Math.hypot(Math.abs(m.cx) + width / height / 2, Math.abs(m.cy) + 0.5) * viewHeight;
        const row = Math.floor(whole - Math.log2(reach)) - orbit.from;
        const jump = orbit.skip[Math.max(0, Math.min(orbit.skip.length - 1, row))];
        stale = false;
        working = true;
        root.time = time;
        late = 0;
        back.cost = cost;
        back.solid();
        back.follow();
        back.draw({
            shader: Qt.resolvedUrl(fractal.shader + ".qsb"),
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
            samples: samples,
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
