#!/usr/bin/env bash
# Builds TDLib and SQLite from source for one Android ABI, instead of using the
# libraries that their packages download.
#
#   tool/native.sh fetch
#   tool/native.sh build arm64-v8a
#   flutter build apk --target-platform android-arm64
#
# Needs ANDROID_NDK_ROOT, cmake, ninja, gperf, make, perl and a C++ compiler.
# It changes pubspec.yaml, so every app build after it takes these libraries.
set -euo pipefail

td=ba53e6aefe05047ca11c476bfad519c5d580e7d5 # 1.8.72
td_sum=5f0ef198035fc81643201d31885194f5bc12fc68a955242887fd81bce249d14c
openssl="openssl-3.5.10"
openssl_sum=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
sqlite="sqlite-amalgamation-3530400"
sqlite_sum=1e71ddf93849c6a6ecf58b827c0692073d2dd7ee40196158068f7b29f422e87d
api=24
jobs=${JOBS:-$(getconf _NPROCESSORS_ONLN)}

root=$(cd "$(dirname "$0")/.." && pwd)
native=$root/native

download() {
  curl -fsSL --retry 3 -o "$2" "$1"
  if command -v sha256sum >/dev/null; then
    echo "$3  $2" | sha256sum -c -
  else
    echo "$3  $2" | shasum -a 256 -c -
  fi
}

fetch() {
  rm -rf "$native"
  mkdir -p "$native"
  cd "$native"
  download "https://github.com/tdlib/td/archive/$td.tar.gz" td.tar.gz "$td_sum"
  download "https://github.com/openssl/openssl/releases/download/$openssl/$openssl.tar.gz" openssl.tar.gz "$openssl_sum"
  download "https://sqlite.org/2026/$sqlite.zip" sqlite.zip "$sqlite_sum"
  tar xzf td.tar.gz
  tar xzf openssl.tar.gz
  unzip -q sqlite.zip
  mv "td-$td" td
  mv "$openssl" openssl
  mv "$sqlite" sqlite
  rm td.tar.gz openssl.tar.gz sqlite.zip
}

build() {
  local abi=$1 target
  case $abi in
    arm64-v8a) target=android-arm64 ;;
    armeabi-v7a) target=android-arm ;;
    x86_64) target=android-x86_64 ;;
    *) echo "Unknown ABI: $abi" >&2; exit 1 ;;
  esac
  local tools
  tools=$(echo "$ANDROID_NDK_ROOT"/toolchains/llvm/prebuilt/*/bin)
  if [ ! -d "$tools" ]; then
    echo "Set ANDROID_NDK_ROOT to the folder of the Android NDK." >&2
    exit 1
  fi
  local out=$native/$abi

  mkdir -p "$out/openssl"
  cd "$out/openssl"
  PATH=$tools:$PATH "$native/openssl/Configure" "$target" no-shared no-tests \
    no-apps no-docs -D__ANDROID_API__=$api -ffunction-sections -fdata-sections \
    --prefix="$out/ssl" --libdir=lib
  PATH=$tools:$PATH make -s -j"$jobs" build_libs
  PATH=$tools:$PATH make -s install_dev

  # TDLib writes some of its code itself, with tools for this computer.
  cmake -S "$native/td/example/android" -B "$native/generate" -GNinja \
    -DTD_ANDROID_JSON=ON -DTD_GENERATE_SOURCE_FILES=ON
  cmake --build "$native/generate" -j"$jobs"

  cmake -S "$native/td/example/android" -B "$out/td" -GNinja \
    -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo -DANDROID_ABI="$abi" \
    -DANDROID_PLATFORM=android-$api -DANDROID_STL=c++_static \
    -DOPENSSL_INCLUDE_DIR="$out/ssl/include" \
    -DOPENSSL_CRYPTO_LIBRARY="$out/ssl/lib/libcrypto.a" \
    -DOPENSSL_SSL_LIBRARY="$out/ssl/lib/libssl.a" \
    -DTD_ANDROID_JSON=ON -DTD_ENABLE_PCH=ON
  cmake --build "$out/td" --target tdjson -j"$jobs"
  "$tools/llvm-strip" --strip-unneeded "$out/td/td/libtdjson.so" \
    -o "$native/libtdjson.so"

  grep -q '^hooks:' "$root/pubspec.yaml" || cat >> "$root/pubspec.yaml" <<'YAML'

hooks:
  user_defines:
    tdlib:
      library_path: native/libtdjson.so
    sqlite3:
      source: source
      path: native/sqlite/sqlite3.c
YAML
}

case ${1:-} in
  fetch) fetch ;;
  build) build "${2:-arm64-v8a}" ;;
  *) sed -n '2,10s/^# \{0,1\}//p' "$0"; exit 1 ;;
esac
