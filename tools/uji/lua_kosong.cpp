// Pengganti kosong script Lua & model 0.3.DL supaya netprobe bisa dibangun di PC/CI.
#include <cstdint>
#include <string>
namespace benyek::net { class BitStream; }
namespace benyek::lua {
bool active() { return false; }
void playerColor(int, unsigned) {}
void playerJoin(int, const std::string&, unsigned, bool) {}
void playerName(int, const std::string&) {}
void playerQuit(int) {}
void playerScore(int, int, int) {}
void playersClear() {}
bool receivePacket(int, benyek::net::BitStream&) { return true; }
bool receiveRpc(int, benyek::net::BitStream&) { return true; }
bool sendPacket(int, benyek::net::BitStream&) { return true; }
bool sendRpc(int, benyek::net::BitStream&) { return true; }
}
extern "C" int benyekDlResolve(int id) { return id; }
extern "C" void benyekDlDefine(int, int, uint32_t, uint32_t, uint32_t) {}
