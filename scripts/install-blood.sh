#!/bin/bash
# Installs the Blood toolchain pinned in package.blood into DIR for CI. Update the digests with the pin.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=${1:?expected an installation directory}
version=$(sed -n 's/^ *toolchain: "\([0-9.]*\)".*/\1/p' package.blood)
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) file=macos-arm64.tar.gz sha=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4 ;;
  Linux-aarch64) file=linux-arm64.tar.gz sha=2a40114ff137097ea3910351f8859762712af567d5d4387ccf92ed15071da468 ;;
  Linux-x86_64) file=linux-x86_64.tar.gz sha=f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b ;;
  MINGW*-x86_64 | MSYS*-x86_64) file=windows-x86_64.zip sha=52292dd17861f8f33edab7b8f395e52487d184c5da01c6e2392d2cb2132cfbff ;;
  *) echo "Blood has no toolchain for $(uname -sm)" >&2; exit 1 ;;
esac
mkdir -p "$dir"
archive="$dir/blood-$version-$file"
curl -fsSL --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$file" -o "$archive"
if command -v sha256sum >/dev/null; then actual=$(sha256sum "$archive"); else actual=$(shasum -a 256 "$archive"); fi
[[ ${actual#\\} == "$sha "* ]] || { echo "Blood toolchain checksum mismatch" >&2; exit 1; }
bin=$dir
if [[ $file == *.zip ]]; then
  unzip -q "$archive" -d "$dir"
  bin=$(dirname "$(find "$dir" -name blood.exe | head -n 1)")
else
  # The archive's file times let the compiler trust its own standard library.
  tar -xpzf "$archive" -C "$dir"
fi
rm "$archive"
if [[ -n ${GITHUB_PATH:-} ]]; then
  if command -v cygpath >/dev/null; then cygpath -w "$bin"; else echo "$bin"; fi >> "$GITHUB_PATH"
fi
"$bin/blood" --version
