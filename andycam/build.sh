#!/usr/bin/env bash
# Builds ANDY Cam.
#   Windows: build.bat runs this inside MSYS2 (UCRT64). It installs the compiler and Qt with
#            pacman, downloads ONNX Runtime (DirectML), DirectML and the face models, builds the
#            camera DLL and the app, and lays everything out in dist/ANDY Cam.
#   Linux:   builds a test copy in build/ (Qt 6 and ORT_DIR must be there already).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
deps=$here/deps
build=$here/build
dist="$here/dist/ANDY Cam"
cd "$here"

say() { printf '\n\033[1;35m== %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# Downloads $1 to $3 unless it is already there with the sha256 $2.
fetch() {
    local url=$1 sum=$2 out=$3
    if [[ -f $out ]] && echo "$sum  $out" | sha256sum -c --status; then
        return
    fi
    echo "Downloading $(basename "$out")..."
    curl -fL --retry 4 --retry-delay 3 -o "$out.part" "$url" || fail "could not download $url"
    echo "$sum  $out.part" | sha256sum -c --status || fail "$(basename "$out") is not the expected file"
    mv "$out.part" "$out"
}

windows=false
[[ ${MSYSTEM:-} == UCRT64 ]] && windows=true

mkdir -p "$deps" "$build"

# ---- Tools -------------------------------------------------------------------------------
if $windows; then
    say "Compiler and Qt (MSYS2 packages; only the missing ones are installed)"
    pacman -S --needed --noconfirm \
        git make curl unzip \
        mingw-w64-ucrt-x86_64-gcc \
        mingw-w64-ucrt-x86_64-make \
        mingw-w64-ucrt-x86_64-qt6-base \
        mingw-w64-ucrt-x86_64-qt6-declarative \
        mingw-w64-ucrt-x86_64-qt6-multimedia \
        mingw-w64-ucrt-x86_64-qt6-tools \
        mingw-w64-ucrt-x86_64-ntldd \
        || fail "pacman could not install the packages"
fi

# ---- ONNX Runtime (DirectML), DirectML, face models --------------------------------------
if $windows; then
    say "ONNX Runtime with DirectML (runs the face models on the graphics card)"
    fetch https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.directml/1.20.1/microsoft.ml.onnxruntime.directml.1.20.1.nupkg \
        6763468507b7cfc777b1334b3e174c11a540ddacb7bd4354bc2e0ec89e56eec2 "$deps/onnxruntime-directml.nupkg"
    fetch https://api.nuget.org/v3-flatcontainer/microsoft.ai.directml/1.15.4/microsoft.ai.directml.1.15.4.nupkg \
        4e7cb7ddce8cf837a7a75dc029209b520ca0101470fcdf275c1f49736a3615b9 "$deps/directml.nupkg"
    ort=$deps/onnxruntime
    if [[ ! -f $ort/lib/onnxruntime.dll ]]; then
        rm -rf "$ort" "$deps/unpack"
        mkdir -p "$ort/include" "$ort/lib" "$deps/unpack"
        unzip -oq "$deps/onnxruntime-directml.nupkg" 'build/native/include/*' 'runtimes/win-x64/native/*' -d "$deps/unpack"
        unzip -oq "$deps/directml.nupkg" 'bin/x64-win/DirectML.dll' -d "$deps/unpack"
        cp "$deps"/unpack/build/native/include/*.h "$ort/include/"
        cp "$deps"/unpack/runtimes/win-x64/native/onnxruntime.{dll,lib} "$ort/lib/"
        cp "$deps/unpack/bin/x64-win/DirectML.dll" "$ort/lib/"
        rm -rf "$deps/unpack"
    fi
    export ORT_DIR=$ort
else
    [[ -n ${ORT_DIR:-} && -d $ORT_DIR/include ]] || fail "set ORT_DIR to an ONNX Runtime folder (include/, lib/)"
fi

say "Face models (InsightFace buffalo_s: det_500m and 2d106det)"
models=$deps/models
if ! (cd "$models" 2>/dev/null && sha256sum -c --status <<'EOF'
5e4447f50245bbd7966bd6c0fa52938c61474a04ec7def48753668a9d8b4ea3a  det_500m.onnx
f001b856447c413801ef5c42091ed0cd516fcd21f2d6b79635b1e733a7109dbf  2d106det.onnx
EOF
); then
    mkdir -p "$models"
    # 127 MB, of which we keep two files (6 MB): the zip is deleted once they are out.
    curl -fL --retry 4 --retry-delay 3 -o "$deps/buffalo_s.zip" \
        https://github.com/deepinsight/insightface/releases/download/v0.7/buffalo_s.zip \
        || fail "could not download the face models"
    unzip -ojq "$deps/buffalo_s.zip" '*det_500m.onnx' '*2d106det.onnx' -d "$models"
    rm -f "$deps/buffalo_s.zip"
    (cd "$models" && sha256sum -c --status <<'EOF'
5e4447f50245bbd7966bd6c0fa52938c61474a04ec7def48753668a9d8b4ea3a  det_500m.onnx
f001b856447c413801ef5c42091ed0cd516fcd21f2d6b79635b1e733a7109dbf  2d106det.onnx
EOF
    ) || fail "the face models are not the expected files"
fi

# ---- The camera DLL (Windows) ------------------------------------------------------------
if $windows; then
    say "The ANDY Cam virtual camera (DirectShow)"
    CXX=g++ "$here/camera/build.sh" x64 "$build/camera"
fi

# ---- The app -----------------------------------------------------------------------------
say "ANDY Cam"
qmake=
for candidate in qmake6 qmake-qt6 qmake; do
    if command -v "$candidate" >/dev/null && "$candidate" -query QT_VERSION 2>/dev/null | grep -q '^6\.'; then
        qmake=$(command -v "$candidate")
        break
    fi
done
[[ -n $qmake ]] || fail "Qt 6's qmake was not found"
mkdir -p "$build/app"
make_tool=$(command -v mingw32-make || command -v make)
(cd "$build/app" && "$qmake" "$here/andycam.pro" && "$make_tool" -j"$(nproc)") || fail "the app did not build"

if ! $windows; then
    say "Built $build/app/andycam (models: $models)"
    exit 0
fi

# ---- Lay it all out ----------------------------------------------------------------------
say "Putting it together in dist/ANDY Cam"
rm -rf "$dist"
mkdir -p "$dist/models"
exe=$build/app/andycam.exe
[[ -f $exe ]] || exe=$build/app/release/andycam.exe
cp "$exe" "$dist/ANDY Cam.exe"
qtbin=$(cygpath -u "$("$qmake" -query QT_INSTALL_BINS)")
windeployqt=$(command -v windeployqt6 || command -v windeployqt || echo "$qtbin/windeployqt.exe")
"$windeployqt" --release --qmldir "$here/qml" --no-translations --no-opengl-sw --compiler-runtime "$dist/ANDY Cam.exe" >/dev/null \
    || fail "windeployqt failed"
# MSYS2's Qt looks for its QML modules and plugins under share/qt6 beside the program;
# windeployqt puts them in qml/ and folders beside it. qt.conf tells Qt where they are.
printf '[Paths]\nPrefix = .\nPlugins = .\nQmlImports = qml\nQml2Imports = qml\n' > "$dist/qt.conf"
# The MSYS2 DLLs windeployqt leaves out (FFmpeg for the camera, ICU, ...), found by walking
# what every program, library and plugin needs.
for round in 1 2; do
    find "$dist" \( -name '*.exe' -o -name '*.dll' \) -print0 | while IFS= read -r -d '' file; do
        ntldd -R "$file" 2>/dev/null | tr '\\' '/' | awk '{print $3}' | grep -i '/ucrt64/bin/' || true
    done | sort -u | while read -r dll; do
        dll=$(cygpath -u "$dll")
        [[ -f $dist/$(basename "$dll") ]] || cp "$dll" "$dist/"
    done
done
cp "$ORT_DIR/lib/onnxruntime.dll" "$ORT_DIR/lib/DirectML.dll" "$dist/"
cp "$build/camera/andycam-camera64.dll" "$dist/"
cp "$models"/det_500m.onnx "$models"/2d106det.onnx "$dist/models/"
cp "$here/windows/register-camera.bat" "$here/windows/uninstall.bat" "$dist/"
cp "$here/src/fonts/Bricolage-OFL.txt" "$dist/"
cat > "$dist/models/README.txt" <<'EOF'
det_500m.onnx and 2d106det.onnx come from InsightFace's buffalo_s pack
(https://github.com/deepinsight/insightface), free for non-commercial use only.
EOF

say "Face tracking check"
"$dist/ANDY Cam.exe" --check none | tee "$build/check.txt" || fail "face tracking does not start"
say "Done: $dist"
