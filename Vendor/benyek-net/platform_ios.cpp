// iOS: pemuat script Lua belum aktif (lihat README, bagian "Batasan iOS").
// Semua hook jaringan meneruskan paket apa adanya, sehingga kode jaringan
// SA-MP dari client Android bisa dipakai tanpa diubah.
#include "lua_host.h"

namespace benyek::lua {

bool receiveRpc(int, benyek::net::BitStream&) { return true; }
bool receivePacket(int, benyek::net::BitStream&) { return true; }
bool sendRpc(int, benyek::net::BitStream&) { return true; }
bool sendPacket(int, benyek::net::BitStream&) { return true; }
void gameFrame() {}
bool active() { return false; }
void dialogClosed() {}
void localDialogResponse(int, int, int, const std::string&) {}
void setSpawned(bool) {}
std::vector<Out> drain() { return {}; }
void setServer(const std::string&, int, const std::string&) {}
void setJoined(int, const std::string&) {}
void setLocal(float, float, float, float, int) {}
void playerJoin(int, const std::string&, uint32_t, bool) {}
void playerQuit(int) {}
void playerName(int, const std::string&) {}
void playerColor(int, uint32_t) {}
void playerScore(int, int, int) {}
void playerVitals(const std::vector<std::tuple<int, float, float>>&) {}
void setLocalVitals(float, float) {}
void playersClear() {}
void setHandles(const std::vector<std::pair<int, int>>&, const std::vector<std::pair<int, int>>&) {}
bool serverMessage(uint32_t&, std::string&) { return true; }
bool chatMessage(int, std::string&) { return true; }
bool showDialog(int, int, const std::string&, const std::string&, const std::string&, const std::string&) { return true; }
bool outgoingChat(std::string&) { return true; }

}  // namespace benyek::lua

// ---- Model custom 0.3.DL ----
// Di Android model custom dipasang ke engine GTA. Versi iOS belum punya engine 3D, jadi daftar
// model hanya dicatat (untuk ditampilkan di aplikasi) dan id custom selalu memakai model dasar.
#include <cstdint>
#include <mutex>
#include <unordered_map>

namespace {
std::mutex gDlMx;
std::unordered_map<int, int> gDlBase;  // id custom -> id model dasar GTA
}  // namespace

extern "C" void benyekDlDefine(int custom, int base, uint32_t, uint32_t, uint32_t) {
    std::lock_guard<std::mutex> l(gDlMx);
    gDlBase[custom] = base;
}

extern "C" int benyekDlResolve(int) { return -1; }

extern "C" int benyekDlCount() {
    std::lock_guard<std::mutex> l(gDlMx);
    return static_cast<int>(gDlBase.size());
}
