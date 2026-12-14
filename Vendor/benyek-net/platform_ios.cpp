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
#include <unordered_set>

namespace {
std::mutex gDlMx;
struct DlInfo { int base; uint32_t dff, txd; };
std::unordered_map<int, DlInfo> gDl;            // id custom -> model dasar + crc berkas
std::unordered_set<uint64_t> gDlHave;           // (jenis << 32 | crc) yang sudah ada di HP
inline uint64_t dlKey(uint32_t crc, int kind) { return (static_cast<uint64_t>(kind) << 32) | crc; }
}  // namespace

extern "C" void benyekDlDefine(int custom, int base, uint32_t dff, uint32_t txd, uint32_t) {
    std::lock_guard<std::mutex> l(gDlMx);
    gDl[custom] = DlInfo{base, dff, txd};
}

// Objek custom (id negatif) dan skin custom (20001..30000) tampil dengan modelnya sendiri kalau dff
// (dan txd) sudah diunduh; aplikasi memakai model dasarnya kalau berkas itu tidak bisa dibaca.
extern "C" int benyekDlResolve(int custom) {
    if (custom >= 0 && custom <= 20000) return -1;
    std::lock_guard<std::mutex> l(gDlMx);
    auto it = gDl.find(custom);
    if (it == gDl.end() || !it->second.dff) return -1;
    if (!gDlHave.count(dlKey(it->second.dff, 1))) return -1;
    if (it->second.txd && !gDlHave.count(dlKey(it->second.txd, 2))) return -1;
    return custom;
}

extern "C" void benyekDlMarkHave(uint32_t crc, int kind) {
    std::lock_guard<std::mutex> l(gDlMx);
    gDlHave.insert(dlKey(crc, kind));
}

extern "C" int benyekDlHave(uint32_t crc, int kind) {
    std::lock_guard<std::mutex> l(gDlMx);
    return gDlHave.count(dlKey(crc, kind)) ? 1 : 0;
}

extern "C" int benyekDlFiles(int custom, uint32_t *dff, uint32_t *txd, int *base) {
    std::lock_guard<std::mutex> l(gDlMx);
    auto it = gDl.find(custom);
    if (it == gDl.end()) return 0;
    *dff = it->second.dff; *txd = it->second.txd; *base = it->second.base;
    return 1;
}

extern "C" int benyekDlCount() {
    std::lock_guard<std::mutex> l(gDlMx);
    return static_cast<int>(gDl.size());
}
