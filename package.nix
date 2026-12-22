{
  lib,
  stdenvNoCC,
  makeWrapper,
  python3,
  qt6,
  quickshell,
}:

stdenvNoCC.mkDerivation {
  pname = "fractal-desktop";
  version = "1.0.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./qml
      ./shell.qml
    ];
  };

  nativeBuildInputs = [
    makeWrapper
    qt6.qtshadertools
  ];
  dontWrapQtApps = true;

  buildPhase = ''
    runHook preBuild
    qsb --glsl "300 es,330" -o fractal.frag.qsb qml/FractalDesktop/fractal.frag
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    module=$out/lib/qt-6/qml/FractalDesktop
    install -Dm644 -t $module qml/FractalDesktop/*.{qml,py} qml/FractalDesktop/qmldir fractal.frag.qsb
    substituteInPlace $module/Fractal.qml --replace-fail '"python3"' '"${lib.getExe python3}"'
    install -Dm644 shell.qml $out/share/fractal-desktop/shell.qml
    makeWrapper ${lib.getExe quickshell} $out/bin/fractal-desktop \
      --add-flags "-p $out/share/fractal-desktop" \
      --prefix QML2_IMPORT_PATH : $out/lib/qt-6/qml
    runHook postInstall
  '';

  meta = {
    description = "Live fractal wallpaper you can zoom into almost forever";
    homepage = "https://github.com/plasbeach/fractal-desktop";
    mainProgram = "fractal-desktop";
    platforms = lib.platforms.linux;
  };
}
