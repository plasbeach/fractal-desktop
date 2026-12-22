"""Exact part of the zoom.

The graphics chip only has 7-digit numbers, far too few for a deep zoom. So one
point (the reference) is followed here with as many digits as the depth needs,
and the shader works out every pixel as a tiny difference from it.

Reads one JSON request per line, answers with one JSON line:

  in   re, im, bits   reference point: integers, divided by 2^bits
       dx, dy, z      move it by (dx, dy) view heights at depth z first
       find           also look for the most detailed spot close to it
  out  re, im, bits   the new reference, x, y the same as ordinary numbers
       file, size     its orbit as a picture (see pack), and how many points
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

HEIGHT = 2.7  # of the view at depth 0; each depth is twice as small. As in Fractal.qml
MAX_LIMIT = 100000
WIDTH = 1023  # of the orbit picture. As in fractal.frag


def move(re, im, bits, dx, dy, z):
    whole = math.floor(z)
    height = HEIGHT * 2.0 ** (whole - z)
    new = max(whole, 0) + 96
    shift = lambda v: v << (new - bits) if new >= bits else v >> (bits - new)
    delta = lambda d: int(math.ldexp(d * height, 80)) << (new - whole) >> 80
    return shift(re) + delta(dx), shift(im) + delta(dy), new


def follow(re, im, bits, depth):
    """Orbit of the reference, and how far each step may be taken in one jump."""
    one = 1 << bits
    escaped = 1 << (bits + 14)
    orbit = [0j, complex(re / one, im / one)]
    slopes = [0j, 1 + 0j]  # d(orbit) / d(reference)
    reach = [math.inf, math.inf]  # differences up to here only get multiplied by the slope
    # by then neighbouring pixels have gone their own way
    resolved = 2.0**depth
    limit = 0
    cap = int(min(600 + 50 * depth, MAX_LIMIT))
    x, y = re, im
    slope = 1 + 0j
    while len(orbit) <= (limit or cap):
        z = orbit[-1]
        if slope is not None:
            size = abs(slope)
            reach[-1] = min(reach[-2], abs(z) * 2.0**-21 / size if size else math.inf)
            slope = 2 * z * slope + 1
        x, y = ((x * x - y * y) >> bits) + re, ((x * y) >> (bits - 1)) + im
        orbit.append(complex(x / one, y / one))
        if slope is not None:
            slopes.append(slope)
            reach.append(0)
            if abs(slope) > resolved * 4096:
                slope = None
            if not limit and abs(slopes[-1]) > resolved:
                limit = int(min(len(orbit) * 2.5 + 400, MAX_LIMIT))
        if x * x + y * y > escaped << bits:
            limit = limit or int(min(len(orbit) * 2.5 + 400, MAX_LIMIT))
            break
    return orbit, slopes, reach, limit or cap


def skips(slopes, reach, first, last):
    """[iterations, slope as re * 2^e, im * 2^e] for differences up to 2^-depth."""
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


def escape(orbit, d, n, slope, limit):
    """Iterations of the pixel at a difference of d, or None if it never leaves."""
    dz = slope * d
    m = n
    last = len(orbit) - 1
    while n < limit:
        dz = (2 * orbit[m] + dz) * dz + d
        m += 1
        n += 1
        z = orbit[m] + dz
        size = z.real * z.real + z.imag * z.imag
        if size > 64:
            return n + 1 - math.log2(math.log(size) / math.log(64))
        if m == last or size < dz.real * dz.real + dz.imag * dz.imag:
            dz = z
            m = 0
    return None


def find(orbit, slopes, reach, limit, z):
    """Most detailed spot near the reference: zooming anywhere else would soon
    end in a single flat colour."""
    height = HEIGHT * 2.0**-z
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
                its = escape(orbit, d * height, n, slopes[n], limit)
                if its is not None:
                    seen.append((its, d))
        if seen:
            top = max(seen, key=lambda s: s[0])
            if top[0] > min(seen, key=lambda s: s[0])[0] * 1.03 + 8:
                break
    if not seen:
        return [0, 0]
    return [top[1].real, top[1].imag]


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
            z = q["z"]
            re, im, bits = move(int(q["re"]), int(q["im"]), q["bits"], q["dx"], q["dy"], z)
            # good for a few more doublings than asked, the view keeps moving
            orbit, slopes, reach, limit = follow(re, im, bits, z + 3)
            files.append(os.path.join(folder, f"{os.getpid()}-{len(files)}.ppm"))
            with open(files[-1], "wb") as f:
                f.write(pack(orbit))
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
                "limit": limit,
                "from": first,
                "skip": skips(slopes, reach, first, first + 60),
                "target": find(orbit, slopes, reach, limit, z) if q.get("find") else None,
            }
            print(json.dumps(answer), flush=True)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
