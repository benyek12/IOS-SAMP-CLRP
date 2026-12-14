// String terkompresi Huffman versi RakNet (dipakai SA-MP untuk teks dialog,
// textdraw, label 3D). Pohon dibuat dari tabel frekuensi yang sama dengan
// server, dengan aturan penyusunan yang sama supaya kodenya identik.
#pragma once

#include <string>

#include "bitstream.h"

namespace benyek::net {

// Baca string terkompresi (panjang bit terkompresi + kode Huffman).
bool readCompressedString(BitStream& bs, std::string& out, size_t maxChars = 4096);
// Tulis string terkompresi.
void writeCompressedString(BitStream& bs, const std::string& s);

}  // namespace benyek::net
