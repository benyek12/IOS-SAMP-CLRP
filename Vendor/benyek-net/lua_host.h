// Loader script Lua pemain (gaya MoonLoader / MonetLoader), proses :game.
//
// Script *.lua / *.luac di folder monetloader dijalankan di thread sendiri (bukan thread
// game, jadi script yang berat tidak membekukan game). Tiap script punya lua_State sendiri.
// Hanya aktif di arm64 (LuaJIT); di HP 32-bit semua fungsi di sini tidak melakukan apa-apa.
//
// Jembatan (game_bridge.cpp) memanggil fungsi di bawah dari thread jembatan / JNI. Thread Lua
// tidak pernah mengunci gBridgeMutex: semua yang perlu ke jaringan/UI lewat antrean (drain).
#pragma once

#include <cstdint>
#include <string>
#include <utility>
#include <vector>
#include <tuple>

namespace benyek::lua {

// Permintaan dari script ke jembatan.
struct Out {
    enum Kind {
        AddChat = 1,
        SendChat = 2,
        DialogResponse = 3,
        NetSendRpc = 4,     // raknetSendRpc: dialogId = id RPC, data/bits = parameter
        NetSendPacket = 5,  // raknetSendBitStream: data diawali id paket
        NetEmulRpc = 6,     // raknetEmulRpcReceiveBitStream: seolah-olah diterima dari server
        NetEmulPacket = 7,  // raknetEmulPacketReceiveBitStream
        ShowDialog = 8,     // sampShowDialog: dialogId, listItem = jenis, title/text/b1/b2
        HideDialog = 9,     // sampCloseCurrentDialogWithButton: tutup dialog di layar
        ProcessChat = 10,   // sampProcessChatInput: seperti diketik pemain
    } kind;
    uint32_t color = 0;  // AddChat: RGBA
    std::string text;    // byte apa adanya (Windows-1252, seperti dari/ke server)
    int dialogId = 0, button = 0, listItem = 0;
    std::vector<uint8_t> data;  // Net*: isi BitStream
    int bits = 0;
    std::string title, b1, b2;  // ShowDialog
};

// Id dialog buatan script Lua di UI (jawabannya kembali ke localDialogResponse, tidak ke server).
constexpr int kLocalDialogBase = 0x20000;

}  // namespace benyek::lua
namespace benyek::net {
class BitStream;
}
namespace benyek::lua {

// Hook jaringan untuk samp.events (SAMP.Lua) / raknet SAMPFUNCS. Dipanggil thread jaringan.
// false = dibuang (tidak diproses / tidak dikirim). bs boleh diubah script.
bool receiveRpc(int id, benyek::net::BitStream& bs);
bool receivePacket(int id, benyek::net::BitStream& bs);  // bs diawali id paket
bool sendRpc(int id, benyek::net::BitStream& bs);
bool sendPacket(int id, benyek::net::BitStream& bs);     // bs diawali id paket

// Thread game, tiap frame: jalankan script Lua untuk frame ini dan tunggu sampai selesai.
void gameFrame();

// Ada script yang dimuat?
bool active();

// Dialog: dialog server ditutup (dijawab / disembunyikan server); jawaban dialog buatan script.
void dialogClosed();
void localDialogResponse(int id, int button, int list, const std::string& input);
// Pemain sudah muncul di dunia (sampIsLocalPlayerSpawned).
void setSpawned(bool spawned);

// Ambil semua permintaan yang menunggu (thread jembatan, tiap tick).
std::vector<Out> drain();

// Keadaan untuk API script (thread jembatan).
void setServer(const std::string& host, int port, const std::string& nick);
void setJoined(int localId, const std::string& serverName);
void setLocal(float x, float y, float z, float heading, int interior);
// Daftar pemain server (thread jaringan): sampIsPlayerConnected, sampGetPlayerNickname, ...
void playerJoin(int id, const std::string& name, uint32_t rgba, bool npc);
void playerQuit(int id);
void playerName(int id, const std::string& name);
void playerColor(int id, uint32_t rgba);
void playerScore(int id, int score, int ping);
void playerVitals(const std::vector<std::tuple<int, float, float>>& rows);  // id, nyawa, armor
void setLocalVitals(float health, float armor);
void playersClear();
// Thread jembatan: pasangan (id SA-MP, handle game) pemain & kendaraan yang ada di dunia.
void setHandles(const std::vector<std::pair<int, int>>& peds, const std::vector<std::pair<int, int>>& cars);

// Kejadian dari server. false = pesan/dialog disembunyikan oleh script.
// Script boleh mengubah warna/teks pesan (samp.events onServerMessage).
bool serverMessage(uint32_t& color, std::string& text);
// Chat pemain lain (samp.events onChatMessage). false = disembunyikan; msg boleh diubah.
bool chatMessage(int playerId, std::string& msg);
bool showDialog(int id, int style, const std::string& title, const std::string& b1, const std::string& b2,
                const std::string& text);

// Chat/perintah yang diketik pemain. false = jangan dikirim ke server (perintah milik script,
// atau diblokir onSendChat/onSendCommand).
bool outgoingChat(std::string& text);

}  // namespace benyek::lua
