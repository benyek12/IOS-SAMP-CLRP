// Tabel protokol SA-MP 0.3.7 (lihat samp_tables.cpp untuk sumber & lisensi).
#pragma once

#include <cstdint>

namespace benyek::net {

struct AuthPair {
    const char* send;  // kunci yang dikirim server (ID_AUTH_KEY)
    const char* recv;  // jawaban yang diharapkan server
};

extern const uint8_t kEncryptTable[256];
extern const AuthPair kAuthTable[256];
extern const uint32_t kStringFrequencies[256];

}  // namespace benyek::net
