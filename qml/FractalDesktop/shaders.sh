#!/bin/sh
# Builds the shaders: shaders.sh [folder to put them in]
# There is one for each kind of formula. Kinds.qml says which one a fractal
# uses, orbit.py has the same formulas.
cd "$(dirname "$0")" && out=${1:-.}
build() { # source, name, options
    source=$1 name=$2
    shift 2
    qsb --glsl "300 es,330" "$@" -o "$out/$name.qsb" "$source"
}
build preview.frag preview &&
    build fractal.frag square &&
    build fractal.frag cube -DPOWER=3 &&
    build fractal.frag fifth -DPOWER=5 &&
    build fractal.frag julia -DJULIA
