// Query UDP SA-MP (opcode 'i' + ping) untuk kartu server di launcher iOS.
#pragma once
#include <cstdint>
#include <string>

namespace benyek::ios {

struct QueryInfo {
    bool ok = false;
    int pingMs = -1;
    bool passworded = false;
    int players = 0, maxPlayers = 0;
    std::string hostname, gamemode, language;  // byte apa adanya (Windows-1252)
};

// Blok sampai jawaban datang atau timeoutMs habis. Panggil dari thread latar.
QueryInfo queryServer(const std::string& host, uint16_t port, int timeoutMs);

}  // namespace benyek::ios
