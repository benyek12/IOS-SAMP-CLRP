#!/usr/bin/env bash
# Tes logika HP (SMS, telepon, pembaca HP server) tanpa simulator. Butuh Swift; jalan di macOS dan Linux.
set -euo pipefail
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
# Foundation di Linux sudah memuat CGFloat, jadi baris CoreGraphics tidak diperlukan
sed '/^import CoreGraphics$/d' App/Sources/Game/HpPesan.swift > "$T/HpPesan.swift"
swiftc -swift-version 5 "$T/HpPesan.swift" tools/uji/HpTes.swift -o "$T/tes"
"$T/tes"
