"""Exact part of the zoom.

The graphics chip only has 7-digit numbers, far too few for a deep zoom. So one
point (the reference) is followed here with as many digits as the depth needs,
and the shader works out every pixel as a tiny difference from it.

Reads one JSON request per line, answers with one JSON line:

  in   kind, height   which fractal (see KINDS), height of its view at depth 0
       re, im, bits   reference point: integers, divided by 2^bits
       dx, dy, z      move it by (dx, dy) view heights at depth z first
       find           also look for the most detailed spot close to it
  out  re, im, bits   the new reference, x, y the same as ordinary numbers
       file           its orbit as a picture (see pack)
       size, total    points in the orbit, and with the second one of a Julia set
       limit          iterations worth doing at this depth
       skip           iterations every pixel can skip, for each depth from `from`
       target         the spot, in view heights from the reference
"""

import json
import math
import os
import signal
import struct
import sys
import tempfile

MAX_LIMIT = 100000
WIDTH = 1023  # of the orbit picture. As in fractal.frag

# Repeating z^power + constant. The constant is the point itself, except in a
# Julia set: there it is fixed, and the point is where z starts.
# The shaders are built with the same powers, see shaders.sh. Shapes that stretch
# (burning ship, tricorn) are left out: deep down they are mostly noise.
KINDS = {
    "mandelbrot": (2, None),
    "cubic": (3, None),
    "star": (5, None),
    "spirals": (2, (-0.7269, 0.1889)),
    "dragon": (2, (-0.8, 0.156)),
    "snowflake": (2, (-0.1011, 0.9563)),
    "rabbit": (2, (-0.123, 0.745)),
    "galaxy": (2, (0.285, 0.01)),
}


class Kind:
    def __init__(self, name):
        self.power, self.julia = KINDS.get(name, KINDS["mandelbrot"])

    def exact(self, x, y, bits):
        a, b = (x * x - y * y) >> bits, (x * y) >> (bits - 1)
        if self.power == 5:
            a, b = (a * a - b * b) >> bits, (a * b) >> (bits - 1)
        if self.power != 2:
            a, b = (a * x - b * y) >> bits, (a * y + b * x) >> bits
        return a, b

    def slope(self, z):
        return self.power * z ** (self.power - 1)

    def differ(self, z, d):
        """(z + d)^power - z^power, without losing a small d."""
        if self.power == 2:
            return d * (2 * z + d)
        if self.power == 3:
            return d * (3 * z * (z + d) + d * d)
        return d * (z * (z * (z * (5 * z + 10 * d) + 10 * d * d) + 5 * d * d * d) + d**4)


def move(re, im, bits, dx, dy, z, height):
    whole = math.floor(z)
    height *= 2.0 ** (whole - z)
    new = max(whole, 0) + 96
    shift = lambda v: v << (new - bits) if new >= bits else v >> (bits - new)
    delta = lambda d: int(math.ldexp(d * height, 80)) << (new - whole) >> 80
    return shift(re) + delta(dx), shift(im) + delta(dy), new


def follow(kind, re, im, bits, depth):
    """Orbit of the reference, and how far each step may be taken in one jump."""
    one = 1 << bits
    escaped = 1 << (bits + 14)
    step, grow = kind.exact, kind.slope
    if kind.julia:
        cx, cy = (int(v * (1 << 60)) << (bits - 60) for v in kind.julia)
        constant = 0
    else:
        cx, cy = re, im
        constant = 1
    orbit = [0j, complex(re / one, im / one)]
    slopes = [0j, 1 + 0j]  # what a difference of 1 has become
    reach = [math.inf, math.inf]  # differences up to here only get multiplied by the slope
    # by then neighbouring pixels have gone their own way
    resolved = 2.0**depth
    limit = 0
    cap = int(min(600 + 50 * depth, MAX_LIMIT))
    x, y = re, im
    going = True
    while len(orbit) <= (limit or cap):
        if going:
            z, s = orbit[-1], slopes[-1]
            size = abs(s)
            reach[-1] = min(reach[-2], abs(z) * 2.0**-21 / size if size else math.inf)
            s = grow(z) * s + constant
        x, y = step(x, y, bits)
        x += cx
        y += cy
        orbit.append(complex(x / one, y / one))
        if going:
            slopes.append(s)
            reach.append(0)
            size = abs(s)
            going = size < resolved * 4096
            if not limit and size > resolved:
                limit = int(min(len(orbit) * 2.5 + 400, MAX_LIMIT))
        if x * x + y * y > escaped << bits:
            limit = limit or int(min(len(orbit) * 2.5 + 400, MAX_LIMIT))
            break
    return orbit, slopes, reach, limit or cap


def second(kind, limit):
    """Orbit of 0 in a Julia set. Pixels that come close to 0 go on from there,
    like they go back to the start of the orbit in the other fractals."""
    if not kind.julia:
        return []
    c = complex(*kind.julia)
    orbit = [0j]
    while len(orbit) < limit and abs(orbit[-1]) < 128:
        orbit.append(kind.differ(0j, orbit[-1]) + c)
    return orbit


def skips(slopes, reach, first, last):
    """[iterations, slope as re * 2^e, im * 2^e, e] for differences up to 2^-depth."""
    out = []
    n = 1
    for depth in range(first, last):
        r = 2.0**-depth
        while n + 1 < len(slopes) - 1 and reach[n + 1] >= r:
            n += 1
        s = slopes[n]
        e = math.frexp(max(abs(s.real), abs(s.imag)))[1]
        out.append([n, math.ldexp(s.real, -e), math.ldexp(s.imag, -e), e])
    return out


def escape(kind, orbit, again, d, n, slope, limit):
    """Iterations of the pixel at a difference of d, or None if it never leaves."""
    dz = slope * d
    m = n
    last = len(orbit) - 1
    add = 0 if kind.julia else d
    plain = kind.power == 2
    base = math.log(64) / 2
    while n < limit:
        z = orbit[m]
        dz = ((2 * z + dz) * dz if plain else kind.differ(z, dz)) + add
        m += 1
        n += 1
        z = orbit[m] + dz
        size = z.real * z.real + z.imag * z.imag
        if size > 64:
            return n + 1 - math.log(math.log(size) / 2 / base, kind.power)
        if m == last or size < dz.real * dz.real + dz.imag * dz.imag:
            dz = z
            m = 0
            if again:
                orbit = again
                last = len(orbit) - 1
    return None


def find(kind, orbit, again, slopes, reach, limit, height):
    """A detailed spot near the reference: zooming anywhere else would soon end
    in a single flat colour. Not the most detailed one, which is slow to draw."""
    n = 1
    while n + 1 < len(slopes) - 1 and reach[n + 1] >= height:
        n += 1
    seen = []
    for radius in (0.05, 0.15, 0.4):
        for ring, count in ((0, 1), (0.4, 7), (0.7, 11), (1, 15)):
            if ring == 0 and seen:
                continue
            for i in range(count):
                a = 2 * math.pi * (i + ring) / count
                d = complex(math.cos(a), math.sin(a)) * ring * radius
                left = escape(kind, orbit, again, d * height, n, slopes[n], limit)
                if left is not None:
                    seen.append((left, abs(d), d))
        counts = sorted(s[0] for s in seen)
        if counts and counts[-1] > counts[0] * 1.03 + 8:
            break
    if not seen:
        return [0, 0]
    enough = counts[0] + (counts[-1] - counts[0]) * 0.35
    spot = min((s for s in seen if s[0] >= enough), key=lambda s: s[1])[2]
    return [spot.real, spot.imag]


def pack(orbit):
    """Three pixels for each point: re, im (24 bits each, -1..1), then the power
    of two they are multiplied by. Bytes survive any driver, floats may not."""
    out = bytearray()
    for z in orbit:
        e = max(math.frexp(max(abs(z.real), abs(z.imag)))[1], -8000) if z else -8000
        for v in (z.real, z.imag):
            out += struct.pack(">I", round(math.ldexp(v, -e) * 8388607) + 8388608)[1:]
        out += struct.pack(">I", e + 32768)[1:]
    rows = -(-len(out) // (3 * WIDTH))
    out += bytes(rows * 3 * WIDTH - len(out))
    return b"P6 %d %d 255\n" % (WIDTH, rows) + out


def main():
    signal.signal(signal.SIGTERM, lambda *_: sys.exit())
    with tempfile.TemporaryDirectory(
        prefix="fractal-desktop-", dir=os.environ.get("XDG_RUNTIME_DIR")
    ) as folder:
        files = []
        for line in sys.stdin:
            q = json.loads(line)
            kind, z, height = Kind(q["kind"]), q["z"], q["height"]
            re, im, bits = move(int(q["re"]), int(q["im"]), q["bits"], q["dx"], q["dy"], z, height)
            # good for a few more doublings than asked, the view keeps moving
            orbit, slopes, reach, limit = follow(kind, re, im, bits, z + 4)
            again = second(kind, limit)
            files.append(os.path.join(folder, f"{os.getpid()}-{len(files)}.ppm"))
            with open(files[-1], "wb") as f:
                f.write(pack(orbit + again))
            if len(files) > 6 and os.path.exists(files[-7]):
                os.unlink(files[-7])
            first = math.floor(z) - 40
            answer = {
                "id": q.get("id"),
                "re": str(re),
                "im": str(im),
                "bits": bits,
                "x": re / (1 << bits),
                "y": im / (1 << bits),
                "file": files[-1],
                "size": len(orbit),
                "total": len(orbit) + len(again),
                "limit": limit,
                "from": first,
                "skip": skips(slopes, reach, first, first + 60),
                "target": find(kind, orbit, again, slopes, reach, limit, height * 2.0**-z)
                if q.get("find")
                else None,
            }
            print(json.dumps(answer), flush=True)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
