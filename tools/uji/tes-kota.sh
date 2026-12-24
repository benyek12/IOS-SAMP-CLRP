#!/usr/bin/env bash
# Tes pembaca kota GTA SA dengan berkas asli dari paket game (sekitar 330 MB, disimpan di folder $1).
# Butuh Python 3 dan Swift; jalan di Linux dan macOS.
set -euo pipefail
cd "$(dirname "$0")/../.."
KOTA=${1:?folder penyimpanan berkas kota}
mkdir -p "$KOTA"
python3 tools/uji/ambil-kota.py "$KOTA"
T=$(mktemp -d)
for f in WorldFormats PedFormats WorldCollision MapFormats; do
  sed '/^import simd$/d' "App/Sources/World/$f.swift" > "$T/$f.swift"
done
swiftc -O -swift-version 5 -parse-as-library "$T"/*.swift tools/uji/simd-linux.swift tools/uji/KotaTes.swift -o "$T/tes"
"$T/tes" "$KOTA"
