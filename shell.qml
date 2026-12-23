//@ pragma ShellId fractal-desktop
// The wallpaper on its own, on any Wayland compositor with layer-shell
// (Hyprland, Sway, niri, KDE...). To put it in your own Quickshell shell,
// `import FractalDesktop` and use `Fractal {}` instead.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import FractalDesktop

ShellRoot {
    id: root
    signal home

    FileView {
        path: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/fractal-desktop/config.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        JsonAdapter {
            id: config
            property list<string> colors: ["#0b0616", "#6a2bff", "#9d5cff", "#d936ff", "#ece8f4"]
            property string kind: "mandelbrot"
            property real speed: 0.2
            property bool drift: false
            property real driftSpeed: 0.04
            property bool remember: true
        }
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: window
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "fractal-desktop"
            WlrLayershell.layer: WlrLayer.Background
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: config.colors[0]

            Fractal {
                id: fractal
                anchors.fill: parent
                colors: config.colors
                kind: config.kind
                speed: config.speed
                drift: config.drift
                driftSpeed: config.driftSpeed
                stateFile: config.remember ? Quickshell.statePath(`${window.modelData.name}-${config.kind}.json`) : ""
                Connections {
                    target: root
                    function onHome() { fractal.home(); }
                }
            }
        }
    }

    IpcHandler {
        target: "fractal"
        function home(): void { root.home(); }
    }
}
