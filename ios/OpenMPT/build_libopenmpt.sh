#!/usr/bin/env bash
# Builds a static libopenmpt.a for iphoneos arm64 (device IPA).
# Output: ios/OpenMPT/lib/libopenmpt.a
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
VERSION="${OPENMPT_VERSION:-0.8.10}"
SRC_ROOT="$ROOT/src"
OUT_DIR="$ROOT/lib"
PREFIX="$OUT_DIR/prefix"
PC_DIR="$ROOT/pkgconfig"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
MIN_IOS="${IPHONEOS_DEPLOYMENT_TARGET:-13.0}"
NCPU="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

mkdir -p "$SRC_ROOT" "$OUT_DIR" "$PC_DIR"
TARBALL="libopenmpt-${VERSION}+release.autotools.tar.gz"
SRC_DIR="$SRC_ROOT/libopenmpt-${VERSION}+release.autotools"

if [[ ! -f "$SRC_DIR/configure" ]]; then
  echo "==> Downloading libopenmpt ${VERSION}…"
  curl -fsSL "https://lib.openmpt.org/files/libopenmpt/src/${TARBALL}" \
    | tar -xz -C "$SRC_ROOT"
fi

# Point pkg-config at the iOS SDK zlib (not Homebrew host zlib).
cat > "${PC_DIR}/zlib.pc" <<EOF
prefix=${SDK}/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: zlib
Description: iOS SDK zlib
Version: 1.2.12
Libs: -isysroot ${SDK} -L\${libdir} -lz
Cflags: -isysroot ${SDK} -I\${includedir}
EOF

cd "$SRC_DIR"
echo "==> Configuring for iphoneos arm64 (SDK=$(basename "$SDK"))…"
make distclean >/dev/null 2>&1 || true

export CC
export CXX
CC="$(xcrun -f clang)"
CXX="$(xcrun -f clang++)"
export CFLAGS="-isysroot ${SDK} -arch arm64 -miphoneos-version-min=${MIN_IOS} -O2 -fPIC"
# libopenmpt requires C++ exceptions/RTTI.
export CXXFLAGS="-isysroot ${SDK} -arch arm64 -miphoneos-version-min=${MIN_IOS} -O2 -fPIC -std=c++17"
export CPPFLAGS="-isysroot ${SDK} -arch arm64 -miphoneos-version-min=${MIN_IOS}"
export LDFLAGS="-isysroot ${SDK} -arch arm64 -miphoneos-version-min=${MIN_IOS} -lz"
export ZLIB_CFLAGS="-isysroot ${SDK}"
export ZLIB_LIBS="-isysroot ${SDK} -lz"
# Only our SDK zlib.pc — block Homebrew.
export PKG_CONFIG_PATH="${PC_DIR}"
export PKG_CONFIG_LIBDIR="${PC_DIR}"

./configure \
  --host=aarch64-apple-darwin \
  --prefix="${PREFIX}" \
  --disable-shared \
  --enable-static \
  --disable-openmpt123 \
  --disable-examples \
  --disable-tests \
  --without-mpg123 \
  --without-ogg \
  --without-vorbis \
  --without-vorbisfile \
  --without-portaudio \
  --without-portaudiocpp \
  --without-sdl2 \
  --without-flac \
  --without-sndfile

echo "==> Building…"
make -j"${NCPU}"

echo "==> Installing into ${OUT_DIR}…"
make install

# Prefer the installed archive; fall back to in-tree .libs.
if [[ -f "${PREFIX}/lib/libopenmpt.a" ]]; then
  cp -f "${PREFIX}/lib/libopenmpt.a" "${OUT_DIR}/libopenmpt.a"
elif [[ -f .libs/libopenmpt.a ]]; then
  cp -f .libs/libopenmpt.a "${OUT_DIR}/libopenmpt.a"
else
  FOUND="$(find . -name 'libopenmpt.a' | head -n1 || true)"
  if [[ -z "$FOUND" ]]; then
    echo "error: libopenmpt.a not produced" >&2
    exit 1
  fi
  cp -f "$FOUND" "${OUT_DIR}/libopenmpt.a"
fi

# Headers for optional native wrappers.
mkdir -p "${OUT_DIR}/include"
if [[ -d "${PREFIX}/include/libopenmpt" ]]; then
  rm -rf "${OUT_DIR}/include/libopenmpt"
  cp -R "${PREFIX}/include/libopenmpt" "${OUT_DIR}/include/"
fi

SIZE="$(wc -c < "${OUT_DIR}/libopenmpt.a" | tr -d ' ')"
echo "Built ${OUT_DIR}/libopenmpt.a (${SIZE} bytes)"
lipo -info "${OUT_DIR}/libopenmpt.a" || true

# xcross stages local plugins into its cache, so the sources must live inside
# the plugin tree rather than being referenced from ios/OpenMPT.
PLUGIN_SRC="$ROOT/../../packages/nazrin_openmpt/ios/nazrin_openmpt/Vendor/src"
rm -rf "$PLUGIN_SRC"
mkdir -p "$PLUGIN_SRC"
for dir in common sounddsp soundlib libopenmpt src build; do
  if [[ -d "$SRC_DIR/$dir" ]]; then
    cp -R "$SRC_DIR/$dir" "$PLUGIN_SRC/"
  fi
done
echo "Vendored libopenmpt sources into ${PLUGIN_SRC}"
