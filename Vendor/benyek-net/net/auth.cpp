// Lihat auth.h untuk asal rumus.
#include "auth.h"

#include <cstring>

namespace benyek::net {

namespace {

// Selisih XOR tetap antara swap32(SHA1(kunci)) dan jawaban yang diharapkan,
// dihitung dari tabel open.mp (sama untuk ke-256 pasangan).
constexpr uint8_t kAuthMask[20] = {
    0x73, 0xA9, 0xB8, 0xB5, 0xC1, 0x8C, 0x1C, 0x1C, 0x1C, 0x1C,
    0xDA, 0xDB, 0xDC, 0x07, 0xC8, 0xA8, 0x98, 0x01, 0x80, 0x0C,
};

inline uint32_t rol(uint32_t v, int n) { return (v << n) | (v >> (32 - n)); }

void block(uint32_t h[5], const uint8_t* p) {
    uint32_t w[80];
    for (int i = 0; i < 16; ++i)
        w[i] = (uint32_t(p[4 * i]) << 24) | (uint32_t(p[4 * i + 1]) << 16) |
               (uint32_t(p[4 * i + 2]) << 8) | uint32_t(p[4 * i + 3]);
    for (int i = 16; i < 80; ++i) w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);

    uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
    for (int i = 0; i < 80; ++i) {
        uint32_t f, k;
        if (i < 20) {
            f = (b & c) | (~b & d);
            k = 0x5A827999;
        } else if (i < 40) {
            f = b ^ c ^ d;
            k = 0x6ED9EBA1;
        } else if (i < 60) {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8F1BBCDC;
        } else {
            f = b ^ c ^ d;
            k = 0xCA62C1D6;
        }
        uint32_t t = rol(a, 5) + f + e + k + w[i];
        e = d;
        d = c;
        c = rol(b, 30);
        b = a;
        a = t;
    }
    h[0] += a;
    h[1] += b;
    h[2] += c;
    h[3] += d;
    h[4] += e;
}

}  // namespace

void sha1(const uint8_t* data, size_t len, uint8_t out[20]) {
    uint32_t h[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};
    size_t full = len / 64;
    for (size_t i = 0; i < full; ++i) block(h, data + 64 * i);

    uint8_t tail[128] = {};
    size_t rest = len - full * 64;
    std::memcpy(tail, data + full * 64, rest);
    tail[rest] = 0x80;
    size_t tailLen = rest + 1 + 8 <= 64 ? 64 : 128;
    uint64_t bits = uint64_t(len) * 8;
    for (int i = 0; i < 8; ++i) tail[tailLen - 1 - i] = uint8_t(bits >> (8 * i));
    block(h, tail);
    if (tailLen == 128) block(h, tail + 64);

    for (int i = 0; i < 5; ++i) {
        out[4 * i] = uint8_t(h[i] >> 24);
        out[4 * i + 1] = uint8_t(h[i] >> 16);
        out[4 * i + 2] = uint8_t(h[i] >> 8);
        out[4 * i + 3] = uint8_t(h[i]);
    }
}

std::string authAnswer(const std::string& key) {
    uint8_t d[20];
    sha1(reinterpret_cast<const uint8_t*>(key.data()), key.size(), d);
    static const char kHex[] = "0123456789ABCDEF";
    std::string out;
    out.reserve(40);
    for (int i = 0; i < 20; ++i) {
        // swap32: byte ke-i diambil dari posisi terbalik di blok 4 byte-nya.
        uint8_t v = d[(i & ~3) + (3 - (i & 3))] ^ kAuthMask[i];
        out.push_back(kHex[v >> 4]);
        out.push_back(kHex[v & 15]);
    }
    return out;
}

}  // namespace benyek::net
