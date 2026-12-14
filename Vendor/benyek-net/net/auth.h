// Jawaban kunci auth SA-MP (ID_AUTH_KEY).
//
// Server mengirim sebuah kunci (string hex), client harus membalas dengan
// 40 karakter hex. Rumusnya diturunkan sendiri dari tabel 256 pasangan
// kunci/jawaban di source server open.mp (sumber yang diizinkan, lihat
// docs/ROADMAP.md bagian 1):
//
//   jawaban = HEX( swap32(SHA1(kunci)) XOR kAuthMask )
//
// swap32 membalik urutan byte di tiap blok 4 byte digest SHA1. Rumus ini
// cocok dengan ke-256 pasangan open.mp, jadi juga berlaku untuk kunci dari
// server SA-MP lain yang tidak ada di tabel itu.
// Diuji oleh tools/auth_test.cpp.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace benyek::net {

// SHA1 standar (FIPS 180-1) atas data mentah. Hasil 20 byte big-endian.
void sha1(const uint8_t* data, size_t len, uint8_t out[20]);

// Hitung jawaban untuk kunci auth dari server. Hasil 40 karakter hex huruf besar.
std::string authAnswer(const std::string& key);

}  // namespace benyek::net
