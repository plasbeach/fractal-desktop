# fractal-desktop

A live fractal as your wallpaper. Hold click on the desktop and it dives in where
you point, for as long as you hold: down to 10^283 times, far past the size of an
atom compared with the universe.

![Diving into the fractal](docs/dive.webp)

| 10^18 times | 10^90 times |
|---|---|
| ![](docs/depth-10e18.webp) | ![](docs/depth-10e90.webp) |

- **Hold left click**: zoom in, follows the pointer
- **Hold right click**: zoom back out
- **Wheel**: a bit in or out
- **Middle click**: back to the start

It heads for the detailed spots near your pointer, so you never end up in a single
flat colour. Let go and it draws the picture sharp, remembers the place for next
time, and stops: a wallpaper you don't touch uses no processor or graphics time.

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
qsb --glsl "300 es,330" -o qml/FractalDesktop/fractal.frag.qsb qml/FractalDesktop/fractal.frag
QML2_IMPORT_PATH=$PWD/qml qs -p shell.qml
```

## Settings

`~/.config/fractal-desktop/config.json`, applied as soon as you save it:

```json
{
  "colors": ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"],
  "speed": 1,
  "remember": true
}
```

`colors`: background, three main colours, highlights. `speed`: how many times per
second the picture doubles while you hold.

`fractal-desktop ipc call fractal home` goes back to the start, for a keybind.

## In your own Quickshell shell

The wallpaper is one QML item. With the package's `lib/qt-6/qml` folder in
`QML2_IMPORT_PATH`:

```qml
import FractalDesktop

Fractal {
    anchors.fill: parent
    colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]
    stateFile: "/some/where/place.json" // optional, remembers the place
}
```

## How it works

It is the Mandelbrot set: take a point *c*, repeat *z = z² + c*, and colour the
point by how fast *z* runs away.

Graphics chips count with about 7 digits, so a plain version falls apart after
zooming a million times. Here one point in view is followed with hundreds of digits
on the processor ([orbit.py](qml/FractalDesktop/orbit.py)), and the graphics chip
only works out how far each pixel strays from it
([fractal.frag](qml/FractalDesktop/fractal.frag)). The steps that all pixels share
are skipped.

While you zoom, the last picture is stretched on every frame and the next one is
drawn behind it in small tiles ([Shot.qml](qml/FractalDesktop/Shot.qml)), so the
motion stays smooth and the desktop never waits for a slow picture.
