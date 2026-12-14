#include "samp_query.h"

#include <arpa/inet.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

#include <chrono>
#include <cstring>
#include <vector>

namespace benyek::ios {

namespace {

bool readStr(const uint8_t* p, size_t n, size_t& off, std::string& out) {
    if (off + 4 > n) return false;
    uint32_t len = uint32_t(p[off]) | (uint32_t(p[off + 1]) << 8) | (uint32_t(p[off + 2]) << 16) | (uint32_t(p[off + 3]) << 24);
    off += 4;
    if (len > 1024 || off + len > n) return false;
    out.assign(reinterpret_cast<const char*>(p + off), len);
    off += len;
    return true;
}

}  // namespace

QueryInfo queryServer(const std::string& host, uint16_t port, int timeoutMs) {
    QueryInfo info;
    addrinfo hints{};
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_DGRAM;
    addrinfo* res = nullptr;
    if (getaddrinfo(host.c_str(), nullptr, &hints, &res) != 0 || !res) return info;
    sockaddr_in addr{};
    std::memcpy(&addr, res->ai_addr, sizeof(addr));
    freeaddrinfo(res);
    addr.sin_port = htons(port);

    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return info;

    uint8_t pkt[11] = {'S', 'A', 'M', 'P'};
    std::memcpy(pkt + 4, &addr.sin_addr.s_addr, 4);
    pkt[8] = uint8_t(port & 0xFF);
    pkt[9] = uint8_t(port >> 8);
    pkt[10] = 'i';

    const auto start = std::chrono::steady_clock::now();
    if (sendto(fd, pkt, sizeof(pkt), 0, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0) {
        close(fd);
        return info;
    }
    std::vector<uint8_t> buf(4096);
    int left = timeoutMs;
    while (left > 0) {
        pollfd pfd{fd, POLLIN, 0};
        if (poll(&pfd, 1, left) <= 0) break;
        ssize_t n = recv(fd, buf.data(), buf.size(), 0);
        const auto now = std::chrono::steady_clock::now();
        left = timeoutMs - int(std::chrono::duration_cast<std::chrono::milliseconds>(now - start).count());
        if (n < 15 || std::memcmp(buf.data(), "SAMP", 4) != 0 || buf[10] != 'i') continue;
        info.pingMs = int(std::chrono::duration_cast<std::chrono::milliseconds>(now - start).count());
        size_t off = 11;
        const uint8_t* p = buf.data();
        info.passworded = p[off] != 0;
        off += 1;
        info.players = p[off] | (p[off + 1] << 8);
        info.maxPlayers = p[off + 2] | (p[off + 3] << 8);
        off += 4;
        if (!readStr(p, size_t(n), off, info.hostname)) break;
        readStr(p, size_t(n), off, info.gamemode);
        readStr(p, size_t(n), off, info.language);
        info.ok = true;
        break;
    }
    close(fd);
    return info;
}

}  // namespace benyek::ios
