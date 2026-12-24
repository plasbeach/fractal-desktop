# fractal-desktop

Live fractals as your wallpaper. Hold click on the desktop and it dives in where
you point, for as long as you hold: down to 10^283 times, far past the size of an
atom compared with the universe.

![Diving into the fractal](docs/dive.webp)

| 10^18 times | 10^90 times |
|---|---|
| ![](docs/depth-10e18.webp) | ![](docs/depth-10e90.webp) |

- **Hold left click**: zoom in, follows the pointer
- **Hold right click**: zoom back out
- **Middle click**: back to the start

It heads for the detailed spots near your pointer, so you never end up in a single
flat colour, and it never goes faster than your computer can draw. Let go and it draws the picture sharp, remembers the place for next
time, and stops: a wallpaper you don't touch uses no processor or graphics time.

It can also zoom in slowly on its own, forever: at the very bottom it starts again
from the top (`drift` in the settings).

There are eight fractals: `mandelbrot`, `cubic`, `star`, and the Julia sets
`spirals`, `dragon`, `snowflake`, `rabbit` and `galaxy`.

![The eight fractals](docs/kinds.webp)

## Run it

Wayland only, on a compositor with layer-shell: Hyprland, Sway, niri, KDE...
Turn off your other wallpaper program first.

```sh
nix run github:plasbeach/fractal-desktop
```

With home-manager, to have it at every login:

```nix
# flake.nix
inputs.fractal-desktop.url = "github:plasbeach/fractal-desktop";

# home-manager
imports = [ inputs.fractal-desktop.homeModules.default ];
services.fractal-desktop.enable = true;
```

Without Nix you need [Quickshell](https://quickshell.org), Python 3 and Qt's `qsb`
(package `qt6-shadertools` or similar):

```sh
git clone https://github.com/plasbeach/fractal-desktop && cd fractal-desktop
qml/FractalDesktop/shaders.sh
QML2_IMPORT_PATH=$PWD/qml qs -p shell.qml
```

## Settings

`~/.config/fractal-desktop/config.json`, applied as soon as you save it:

```json
{
  "colors": ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"],
  "kind": "mandelbrot",
  "speed": 0.2,
  "drift": false,
  "driftSpeed": 0.04,
  "remember": true
}
```

- `colors`: background, three colours of which the second one leads, highlights.
- `kind`: which fractal, see the list above.
- `speed`: how many times per second the picture doubles while you hold, 0.4 at most.
  A slow computer stays below that, so that the picture never turns into a blur.
- `drift`: zoom in slowly on its own. This keeps the graphics chip a bit busy.
- `driftSpeed`: the same as `speed`, for the drift.
- `remember`: go back to the same place next time, one place per fractal.

`fractal-desktop ipc call fractal home` goes back to the start, for a keybind.

## In your own Quickshell shell

The wallpaper is one QML item. With the package's `lib/qt-6/qml` folder in
`QML2_IMPORT_PATH`:

```qml
import FractalDesktop

Fractal {
    anchors.fill: parent
    colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]
    kind: "mandelbrot"
    drift: false
    paused: false     // holds the drift, for example on battery
    interactive: true // false for a small preview
    stateFile: "/some/where/place.json" // optional, remembers the place
}
```

`home()` goes back to the start. `Kinds.all` lists the fractals with their names, and
`Preview { kind: "star" }` is a small still picture of one, for a menu.

## How it works

The Mandelbrot set: take a point *c*, repeat *z = z² + c*, and colour the point by
how fast *z* runs away. `cubic` and `star` use *z³* and *z⁵*. A Julia set keeps *c*
the same everywhere and starts from the point instead.

Graphics chips count with about 7 digits, so a plain version falls apart after
zooming a million times. Here one point in view is followed with hundreds of digits
on the processor ([orbit.py](qml/FractalDesktop/orbit.py)), and the graphics chip
only works out how far each pixel strays from it
([fractal.frag](qml/FractalDesktop/fractal.frag)). The steps that all pixels share
are skipped.

While you zoom, the last picture is stretched on every frame. The next one is drawn
out of sight, a few small tiles per frame, for the place where you will be by then,
and fades in ([Shot.qml](qml/FractalDesktop/Shot.qml)). It has more pixels than the
screen, so that it stays sharp when stretched, and the final picture is ready by the
time you stop. Zooming takes at most half of what the computer can draw. So the motion
stays smooth and the desktop never waits for a slow picture.

What lies around the screen is kept in memory too: the pictures you dived through, or
a wider one drawn once you stop. When you zoom back out, the edges are already there.
