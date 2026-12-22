pragma Singleton
// The fractals there are. The formulas are in orbit.py, `power` and `seed` (the
// constant of a Julia set) are the same ones again for the previews.
import QtQuick

QtObject {
    // view: centre and height of the whole thing
    readonly property var all: ({
        "mandelbrot": { name: "Mandelbrot", shader: "square", view: [-0.7, 0, 2.7], power: 2 },
        "cubic": { name: "Twins", shader: "cube", view: [0, 0, 2.9], power: 3 },
        "star": { name: "Star", shader: "fifth", view: [0, 0, 2.7], power: 5 },
        "spirals": { name: "Spirals", shader: "julia", view: [0, 0, 2.5], power: 2, seed: [-0.7269, 0.1889] },
        "dragon": { name: "Dragon", shader: "julia", view: [0, 0, 2.3], power: 2, seed: [-0.8, 0.156] },
        "snowflake": { name: "Snowflake", shader: "julia", view: [0, 0, 2.7], power: 2, seed: [-0.1011, 0.9563] },
        "rabbit": { name: "Rabbit", shader: "julia", view: [0, 0, 2.6], power: 2, seed: [-0.123, 0.745] },
        "galaxy": { name: "Galaxy", shader: "julia", view: [0, 0, 2.6], power: 2, seed: [0.285, 0.01] }
    })
}
