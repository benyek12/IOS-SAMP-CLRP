#include "../lua_host.h"
#include "samp_client.h"

#include <algorithm>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstring>

#include "huffman.h"

namespace benyek::net {

namespace {

constexpr uint32_t kClientVersion = 4057;  // SA-MP 0.3.7
constexpr const char* kVersionString = "0.3.7";
// SA-MP 0.3.DL: dipakai hanya kalau server menolak 0.3.7 (server 0.3.DL asli, atau open.mp
// dengan network.allow_037_clients = false).
constexpr uint32_t kClientVersionDl = 4062;
constexpr const char* kVersionStringDl = "0.3.DL-R1";
constexpr int kQuestionMarkModel = 18631;
// Kunci client SA-MP mobile resmi. Server membaginya dengan 1001 (harus habis, kalau tidak
// "Invalid client" + diblokir 15 detik); gpci() di server = ED40ED0E8089CC44C08EE9580F4C8C44EE8EE990,
// pengenal yang dipakai banyak server untuk mengenali pemain Android.
constexpr const char* kMobileSerial = "39FB2DEEDB49ACFB8D4EECE6953D2507988CCCF4410";
// Versi yang dilaporkan client PC SA-MP 0.3.7-R2 (GetPlayerVersion di server); client HP = "0.3.7".
constexpr const char* kVersionStringPc = "0.3.7-R2";

// Pesan server yang menandakan HP/launcher Android ditolak (dicari sebelum di-kick).
bool mentionsPcOnly(const std::deque<std::string>& msgs) {
    static const char* keys[] = {"android", "mobile", "handphone", "launcher", "pc only", "only pc", "khusus pc",
                                 "hanya pc", "pc saja", "gunakan pc", "pakai pc", "client pc", "pc client", "versi pc",
                                 "hp tidak", "tidak bisa hp", "dilarang hp", "no mobile", "not allowed on mobile"};
    for (const auto& m : msgs) {
        std::string l;
        l.reserve(m.size());
        bool skip = false;  // buang kode warna {RRGGBB}
        for (char c : m) {
            if (c == '{') skip = true;
            else if (c == '}') skip = false;
            else if (!skip) l += static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        for (const char* k : keys)
            if (l.find(k) != std::string::npos) return true;
    }
    return false;
}

// Pesan kick "versi SA-MP tidak didukung" (biasanya script server mengecek GetPlayerVersion).
bool mentionsUnsupported(const std::deque<std::string>& msgs) {
    static const char* keys[] = {"tidak didukung", "tidak support", "not supported", "unsupported", "versi sa-mp",
                                 "versi samp", "sa-mp version", "samp version", "client version", "versi client",
                                 "versi terbaru sa", "sa-mp.co.id"};
    for (const auto& m : msgs) {
        std::string l;
        bool skip = false;
        for (char c : m) {
            if (c == '{') skip = true;
            else if (c == '}') skip = false;
            else if (!skip) l += static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        for (const char* k : keys)
            if (l.find(k) != std::string::npos) return true;
    }
    return false;
}
constexpr uint8_t kChannelSyncPacket = 1;
constexpr uint8_t kChannelSyncRpc = 2;

// RPC SA-MP (server <-> client)
enum Rpc : uint8_t {
    kRpcSetPlayerName = 11,
    kRpcSetPlayerPos = 12,
    kRpcSetPlayerHealth = 14,
    kRpcTogglePlayerControllable = 15,
    kRpcGivePlayerMoney = 18,
    kRpcSetPlayerFacingAngle = 19,
    kRpcResetPlayerMoney = 20,
    kRpcClientJoin = 25,
    kRpcSetPlayerTime = 29,
    kRpcServerCommand = 50,
    kRpcSpawn = 52,
    kRpcShowDialog = 61,
    kRpcDialogResponse = 62,
    kRpcSetPlayerArmour = 66,
    kRpcSetSpawnInfo = 68,
    kRpcSetPlayerColor = 72,
    kRpcGameText = 73,
    kRpcClientMessage = 93,
    kRpcChat = 101,
    kRpcTogglePlayerSpectating = 124,
    kRpcPlayerSpectatePlayer = 126,
    kRpcPlayerSpectateVehicle = 127,
    kRpcRequestClass = 128,
    kRpcRequestSpawn = 129,
    kRpcConnectionRejected = 130,
    kRpcPlayerJoin = 137,
    kRpcPlayerQuit = 138,
    kRpcInitGame = 139,
    kRpcSetPlayerWeather = 152,
    kRpcScoresPings = 155,
    kRpcSendDeathMessage = 55,
    kRpcClickMap = 119,
    kRpcSetPlayerSkin = 153,
    kRpcPlayerStreamIn = 32,
    kRpcShowTextDraw = 134,
    kRpcHideTextDraw = 135,
    kRpcTextDrawSetString = 105,
    kRpcSelectTextDraw = 83,
    kRpcCreateObject = 44,
    kRpcSetObjectPos = 45,
    kRpcSetObjectRot = 46,
    kRpcDestroyObject = 47,
    kRpcMoveObject = 99,
    kRpcStopObject = 122,
    kRpcVehicleStreamIn = 164,
    kRpcVehicleStreamOut = 165,
    kRpcSetVehicleHealth = 147,
    kRpcSetVehiclePos = 159,
    kRpcSetVehicleZAngle = 160,
    kRpcSetVehicleParams = 24,
    kRpcLinkVehicleInterior = 65,
    kRpcPutPlayerInVehicle = 70,
    kRpcRemovePlayerFromVehicle = 71,
    kRpcEnterVehicle = 26,
    kRpcExitVehicle = 154,
    kRpcPlayerStreamOut = 163,
    kRpcSetPlayerInterior = 156,
    kRpcCameraBehind = 162,
    kRpcSetCameraPos = 157,
    kRpcSetCameraLookAt = 158,
    kRpcInterpolateCamera = 82,
    kRpcSetCheckpoint = 107,
    kRpcDisableCheckpoint = 37,
    kRpcSetRaceCheckpoint = 38,
    kRpcDisableRaceCheckpoint = 39,
    kRpcCreatePickup = 95,
    kRpcDestroyPickup = 63,
    kRpcPickedUpPickup = 131,
    kRpcShowTextLabel = 36,
    kRpcHideTextLabel = 58,
    kRpcSetMapIcon = 56,
    kRpcRemoveMapIcon = 144,
    kRpcShowNameTag = 80,
    kRpcPlayAudioStream = 41,
    kRpcStopAudioStream = 42,
    kRpcPlaySound = 16,
    kRpcGivePlayerWeapon = 22,
    kRpcResetPlayerWeapons = 21,
    kRpcSetArmedWeapon = 67,
    kRpcRemoveBuilding = 43,
    kRpcApplyAnimation = 86,
    kRpcClearAnimations = 87,
    kRpcGangZoneCreate = 108,
    kRpcGangZoneDestroy = 120,
    kRpcGangZoneFlash = 121,
    kRpcGangZoneStopFlash = 85,
    kRpcChatBubble = 59,
    kRpcSetPlayerAttachedObject = 113,
    kRpcSetObjectMaterial = 84,
    // tambahan versi final
    kRpcSetPlayerPosFindZ = 13,
    kRpcSetWorldBounds = 17,
    kRpcClickPlayer = 23,
    kRpcSetInteriorId = 118,
    kRpcSelectObject = 27,
    kRpcCancelEdit = 28,
    kRpcToggleClock = 30,
    kRpcSetPlayerSkillLevel = 34,
    kRpcSetPlayerDrunkLevel = 35,
    kRpcGameModeRestart = 40,
    kRpcSetPlayerVirtualWorld = 48,
    // SA-MP 0.3.DL (model custom)
    kRpcDlModelInfo = 179,        // server -> client: satu model custom (id baru, id dasar, CRC, ukuran)
    kRpcDlRequestDff = 181,       // client -> server: minta alamat unduh DFF
    kRpcDlRequestTxd = 182,
    kRpcDlModelUrl = 183,         // server -> client: alamat unduh
    kRpcDlFinishDownload = 184,   // client -> server: selesai (OnPlayerFinishedDownloading)
    kRpcDlDownloadCompleted = 185,
    kRpcDeath = 53,
    kRpcRemoveVehicleComponent = 57,
    kRpcSetPlayerTeam = 69,
    kRpcForceClassSelection = 74,
    kRpcAttachObjectToPlayer = 75,
    kRpcInitMenu = 76,
    kRpcShowMenu = 77,
    kRpcHideMenu = 78,
    kRpcCreateExplosion = 79,
    kRpcAttachCameraToObject = 81,
    kRpcSetPlayerSpecialAction = 88,
    kRpcSetPlayerFightingStyle = 89,
    kRpcSetPlayerVelocity = 90,
    kRpcSetVehicleVelocity = 91,
    kRpcSetWorldTime = 94,
    kRpcScmEvent = 96,
    kRpcSetVehicleDamageStatus = 106,
    kRpcToggleWidescreen = 111,
    kRpcGiveTakeDamage = 115,
    kRpcEditAttachedObject = 116,
    kRpcEditObject = 117,
    kRpcSetVehicleNumberPlate = 123,
    kRpcMenuSelect = 132,
    kRpcSetPlayerWantedLevel = 133,
    kRpcVehicleDestroyed = 136,
    kRpcMenuQuit = 140,
    kRpcSetPlayerAmmo = 145,
    kRpcSetPlayerGravity = 146,
    kRpcAttachTrailer = 148,
    kRpcDetachTrailer = 149,
    kRpcWorldPlayerDeath = 166,
    kRpcShowActor = 171,
    kRpcHideActor = 172,
    kRpcApplyActorAnimation = 173,
    kRpcClearActorAnimations = 174,
    kRpcSetActorFacingAngle = 175,
    kRpcSetActorPos = 176,
    kRpcSetActorHealth = 178,
};

// Aktor (CreateActor) memakai slot ped pemain lain dengan id kActorBase + id aktor.
constexpr int kActorBase = 30000;
// SampVoice 3.1: paket kendali lewat RakNet (ID 222), data tambahan di ClientJoin.
constexpr uint8_t kIdSampVoice = 222;
// Plugin server CHandling (handling kendaraan dari server, client PC: chandling.asi)
constexpr uint8_t kIdCHandling = 251;
constexpr uint32_t kCHandlingCompat = 0x1001D;

// Quaternion terkompresi RakNet (WriteNormQuat): 4 bit tanda w,x,y,z lalu
// |x|,|y|,|z| sebagai uint16 (0..65535 = 0..1); w dihitung dari panjang 1.
bool readNormQuat(BitStream& bs, float& w, float& x, float& y, float& z) {
    bool wn = false, xn = false, yn = false, zn = false;
    uint16_t cx = 0, cy = 0, cz = 0;
    if (!bs.readBit(wn) || !bs.readBit(xn) || !bs.readBit(yn) || !bs.readBit(zn)) return false;
    if (!bs.read(cx) || !bs.read(cy) || !bs.read(cz)) return false;
    x = cx / 65535.0f * (xn ? -1.0f : 1.0f);
    y = cy / 65535.0f * (yn ? -1.0f : 1.0f);
    z = cz / 65535.0f * (zn ? -1.0f : 1.0f);
    float d = 1.0f - x * x - y * y - z * z;
    w = std::sqrt(d > 0 ? d : 0) * (wn ? -1.0f : 1.0f);
    return true;
}

// Arah hadap GTA (derajat) dari quaternion rotasi sumbu Z. Quaternion SA-MP berbentuk
// kebalikan (konjugat) rotasi biasa: matriks client SA-MP right.y = 2(xy - zw), jadi
// sudut hadap = -2*atan2(z, w).
float headingFromQuat(float w, float z) {
    float deg = -2.0f * std::atan2(z, w) * 57.2957795f;
    while (deg < 0) deg += 360.0f;
    while (deg >= 360.0f) deg -= 360.0f;
    return deg;
}

int64_t nowMs() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

}  // namespace

SampClient::SampClient() {
    rak_.setOnConnected([this](uint16_t index, uint32_t token) { onConnected(index, token); });
    rak_.setOnPacket([this](const uint8_t* d, int bits) { onPacket(d, bits); });
    rak_.setOnDisconnect([this](const std::string& reason) {
        joined_ = false;
        lastDisconnect_ = reason;
        if (dlRetry_) return;  // putus karena ditolak 0.3.7: langsung dicoba lagi sebagai 0.3.DL
        // Server khusus PC: di-kick tak lama setelah masuk (atau ada pesan "khusus PC/Android"),
        // sambung ulang sekali dengan identitas client PC.
        const bool kicked = reason.find("memutus") != std::string::npos;
        const bool unsupported = kicked && mentionsUnsupported(recentChat_);
        if (unsupported && !pcMode_ && pcAuto_ && !pcTried_ && !pcSerial_.empty()) {
            for (const auto& m : recentChat_) log("pesan terakhir sebelum putus: " + m);
            pcRetry_ = true;  // masuk ulang sebagai client PC 0.3.7-R2
            return;
        }
        if (unsupported && !dlTriedOther_ && dlDownload_) {
            // "SA-MP kamu tidak didukung": script server hanya menerima versi yang satunya (0.3.7-R2 <-> 0.3.DL)
            for (const auto& m : recentChat_) log("pesan terakhir sebelum putus: " + m);
            log(std::string("server menolak versi ") + (dl_ ? kVersionStringDl : (pcMode_ ? kVersionStringPc : kVersionString)) +
                " lewat pesan kick: dicoba versi lain");
            dlRetry_ = true;
            return;
        }
        if (kicked && !pcMode_ && pcAuto_ && !pcTried_ && !pcSerial_.empty() &&
            ((!spawned_ && mentionsPcOnly(recentChat_)) || (connectedAt_ && nowMs() - connectedAt_ < 20000))) {
            for (const auto& m : recentChat_) log("pesan terakhir sebelum putus: " + m);
            pcRetry_ = true;
            return;
        }
        // pesan server terakhir (alasan kick biasanya ada di sini) untuk log diagnosa
        for (const auto& m : recentChat_) log("pesan terakhir sebelum putus: " + m);
        SampEvent ev;
        ev.type = SampEvent::Type::Disconnected;
        ev.text = reason;
        push(ev);
    });
}

SampClient::~SampClient() { stop(); }

// Satu material objek: u8 jenis, u8 indeks, lalu data tekstur atau teks.
static bool readObjMaterial(benyek::net::BitStream& bs, benyek::net::ObjMaterial& m) {
    uint8_t type = 0, index = 0, len = 0;
    if (!bs.read(type) || !bs.read(index)) return false;
    m.type = type;
    m.index = index;
    if (type == 1) {
        uint16_t model = 0;
        if (!bs.read(model) || !bs.read(len)) return false;
        m.txd.resize(len);
        if (len && !bs.readBytes(&m.txd[0], len)) return false;
        if (!bs.read(len)) return false;
        m.texture.resize(len);
        if (len && !bs.readBytes(&m.texture[0], len)) return false;
        m.model = model;
        return bs.read(m.color);
    }
    if (type == 2) {
        uint8_t size = 0, fontSize = 0, bold = 0, align = 0;
        if (!bs.read(size) || !bs.read(len)) return false;
        m.font.resize(len);
        if (len && !bs.readBytes(&m.font[0], len)) return false;
        if (!bs.read(fontSize) || !bs.read(bold) || !bs.read(m.fontColor) || !bs.read(m.backColor) || !bs.read(align))
            return false;
        m.size = size;
        m.fontSize = fontSize;
        m.bold = bold;
        m.align = align;
        return readCompressedString(bs, m.text, 2048);
    }
    return false;
}

// Model custom 0.3.DL (objek negatif, skin 20001..30000) -> model dasar GTA yang didaftarkan
// server; yang tidak dikenal jadi tanda tanya (seperti open.mp untuk client 0.3.7).
extern "C" int benyekDlResolve(int custom);
extern "C" void benyekDlDefine(int custom, int base, uint32_t dff, uint32_t txd, uint32_t dffSize);

int SampClient::mapModel(int model) const {
    if (!dl_) return model;
    if (model >= 0 && model <= 20000) return model;
    const int gta = benyekDlResolve(model);  // model custom yang sudah terpasang di engine
    if (gta >= 0) return gta;
    auto it = dlBase_.find(model);
    if (it != dlBase_.end()) return it->second;
    return model < 0 ? kQuestionMarkModel : model;
}

// Skin custom 0.3.DL (20001..30000): id GTA bila sudah terpasang, kalau belum skin dasar.
uint32_t SampClient::dlSkin(uint32_t base, uint32_t custom) const {
    if (!custom || custom == base) return base;
    const int gta = benyekDlResolve(static_cast<int>(custom));
    return gta >= 0 ? static_cast<uint32_t>(gta) : base;
}

void SampClient::setLog(LogFn f) {
    log_ = std::move(f);
    rak_.setLog([this](const std::string& s) { log(s); });
}

void SampClient::log(const std::string& s) {
    if (log_) log_(s);
}

void SampClient::push(SampEvent ev) {
    std::lock_guard<std::mutex> lock(mutex_);
    // Posisi pemain lain datang sangat sering: buang dulu kalau antrean penuh
    // supaya dialog/chat tidak ikut hilang.
    if (ev.type == SampEvent::Type::RemoteSync && events_.size() > 1500) return;
    if (events_.size() > 3000) events_.pop_front();
    events_.push_back(std::move(ev));
}

bool SampClient::poll(SampEvent& ev) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (events_.empty()) return false;
    ev = std::move(events_.front());
    events_.pop_front();
    return true;
}

void SampClient::start(const std::string& host, uint16_t port, const std::string& nickname, const std::string& serverPassword) {
    stop();
    nickname_ = nickname;
    serverPassword_ = serverPassword;
    playerId_ = -1;
    joined_ = false;
    spawned_ = false;
    footValid_ = false;
    players_.clear();
    benyek::lua::playersClear();
    carMode_ = 0;
    spectating_ = false;
    specType_ = 0;
    specId_ = -1;
    specHavePos_ = false;
    // Unduh model custom aktif: masuk sebagai 0.3.DL dulu (server open.mp menerima 0.3.7 juga,
    // tapi hanya client 0.3.DL yang diberi daftar model). Server 0.3.7 biasa menolak versi ini,
    // lalu client menyambung ulang sebagai 0.3.7 (lihat ConnectionRejected).
    dlRetry_ = false;
    pcMode_ = pcWanted_ && !pcSerial_.empty();
    // Mode PC juga masuk sebagai 0.3.DL-R1 dulu (client PC 0.3.DL): server open.mp hanya memberi model
    // custom (AddSimpleModel/AddCharModel) ke client 0.3.DL. Ditolak -> dicoba 0.3.7-R2 (ConnectionRejected
    // atau kick "tidak didukung"), lalu server diingat sebagai 0.3.7.
    dl_ = dlDownload_ && dlPrefer_;
    pcTried_ = pcMode_;
    pcRetry_ = false;
    connectedAt_ = 0;
    dlTriedOther_ = false;
    dlFinishAt_ = 0;
    dlFinishSent_ = false;
    dlBase_.clear();
    dlBytes_ = 0;
    dlAsk_.clear();
    dlAskNext_ = 0;
    dlAskAt_ = 0;
    dlAskWaiting_ = false;
    dlSeen_.clear();
    stopRequested_ = false;
    running_ = true;
    thread_ = std::thread(&SampClient::run, this, host, port);
}

void SampClient::stop() {
    if (!thread_.joinable()) return;
    stopRequested_ = true;
    thread_.join();
    running_ = false;
}

void SampClient::run(std::string host, uint16_t port) {
    {
        SampEvent ev;
        ev.type = SampEvent::Type::Status;
        ev.text = "Menyambung ke " + host + ":" + std::to_string(port) + "...";
        push(ev);
    }
    if (!rak_.connect(host, port)) {
        SampEvent ev;
        ev.type = SampEvent::Type::Disconnected;
        ev.text = "alamat server tidak valid";
        push(ev);
        running_ = false;
        return;
    }
    while (!stopRequested_) {
        std::deque<std::function<void()>> todo;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            todo.swap(actions_);
        }
        for (auto& f : todo) f();
        rak_.tick();
        if (dlRetry_) {
            // Ditolak karena versi: sambung ulang sekali dengan versi yang lain (0.3.7 <-> 0.3.DL).
            dlRetry_ = false;
            dlTriedOther_ = true;
            dl_ = !dl_;
            if (rak_.state() == RakClient::State::Connected) rak_.disconnect();
            recentChat_.clear();
            lastDisconnect_.clear();
            playerId_ = -1;
            joined_ = false;
            spawned_ = false;
            carMode_ = 0;
            players_.clear();
            benyek::lua::playersClear();
            log(dl_ ? "server menolak 0.3.7: menyambung ulang sebagai 0.3.DL" : "server menolak 0.3.DL: menyambung ulang sebagai 0.3.7");
            if (!rak_.connect(host, port)) break;
            continue;
        }
        if (pcRetry_) {
            pcRetry_ = false;
            pcTried_ = true;
            pcMode_ = true;
            if (!dlTriedOther_) dl_ = dlDownload_ && dlPrefer_;  // client PC: 0.3.DL dulu (model custom)
            playerId_ = -1;
            joined_ = false;
            spawned_ = false;
            carMode_ = 0;
            players_.clear();
            benyek::lua::playersClear();
            recentChat_.clear();
            lastDisconnect_.clear();
            dlFinishAt_ = 0;
            dlFinishSent_ = false;
            dlAsk_.clear();
            dlAskNext_ = 0;
            dlAskWaiting_ = false;
            dlSeen_.clear();
            {
                SampEvent st;
                st.type = SampEvent::Type::Status;
                st.text = "Server ini menolak client HP: masuk ulang sebagai client PC...";
                push(st);
            }
            log("di-kick sebagai client HP: menyambung ulang sebagai client PC");
            const int64_t until = nowMs() + 2500;
            while (!stopRequested_ && nowMs() < until) std::this_thread::sleep_for(std::chrono::milliseconds(100));
            if (stopRequested_ || !rak_.connect(host, port)) break;
            continue;
        }
        if (rak_.state() == RakClient::State::Disconnected) {
            // Putus karena jaringan (timeout, server restart/penuh): coba lagi otomatis seperti
            // client PC. Diblokir / password salah / ditolak tidak dicoba ulang.
            const std::string& r = lastDisconnect_;
            const bool retryable = r.find("timeout") != std::string::npos || r.find("waktu menyambung habis") != std::string::npos ||
                                   r.find("server penuh") != std::string::npos;
            // "server memutus sambungan" (kick, server dimatikan) tidak dicoba ulang, sama seperti PC
            if (!retryable || reconnectTry_ >= 30) {
                if (reconnectTry_ >= 30) {
                    // beri tahu UI: percobaan otomatis sudah habis, pemain memilih sendiri
                    SampEvent st;
                    st.type = SampEvent::Type::Status;
                    st.text = "Gagal menyambung ulang setelah " + std::to_string(reconnectTry_) + " percobaan";
                    push(st);
                }
                break;
            }
            ++reconnectTry_;
            const int waitMs = reconnectTry_ <= 3 ? 3000 : reconnectTry_ <= 10 ? 6000 : 12000;
            {
                SampEvent st;
                st.type = SampEvent::Type::Status;
                st.text = "Koneksi terputus. Menyambung ulang dalam " + std::to_string(waitMs / 1000) + " detik (percobaan " +
                          std::to_string(reconnectTry_) + ")...";
                push(st);
            }
            log("sambung ulang otomatis ke-" + std::to_string(reconnectTry_) + " setelah: " + r);
            const int64_t until = nowMs() + waitMs;
            while (!stopRequested_ && nowMs() < until) std::this_thread::sleep_for(std::chrono::milliseconds(100));
            if (stopRequested_) break;
            playerId_ = -1;
            joined_ = false;
            spawned_ = false;
            carMode_ = 0;
            players_.clear();
            benyek::lua::playersClear();
            dlFinishAt_ = 0;
            dlFinishSent_ = false;
            dlAsk_.clear();
            dlAskNext_ = 0;
            dlAskWaiting_ = false;
            dlSeen_.clear();
            lastDisconnect_.clear();
            if (!rak_.connect(host, port)) break;
            continue;
        }
        if (dl_) dlAskTick();
        if (dl_ && dlFinishAt_ && nowMs() >= dlFinishAt_) {
            dlFinishAt_ = 0;
            dlFinishSent_ = true;
            rak_.sendRpc(kRpcDlFinishDownload, BitStream(), kReliable, kChannelSyncRpc);
            log("0.3.DL: lapor selesai memeriksa model (tanpa pemicu dari server)");
        }
        if (spectating_) sendSpectatorSync();
        else if (invisible_.load(std::memory_order_relaxed) && spawned_) sendInvisibleSync();
        else if (carMode_ == 1) sendDriverSync();
        else if (carMode_ == 2) sendPassengerSync();
        else if (spawned_) sendFootSync();
        if (joined_) sendStats();
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
    }
    if (rak_.state() == RakClient::State::Connected) {
        rak_.disconnect();
    }
    running_ = false;
}

void SampClient::onConnected(uint16_t index, uint32_t token) {
    (void)index;
    BitStream bs;
    const uint32_t version = dl_ ? kClientVersionDl : kClientVersion;
    bs.write<uint32_t>(version);
    bs.write<uint8_t>(1);  // mod
    bs.writeStr8(nickname_);
    bs.write<uint32_t>(token ^ version);
    // Pengenal client: bawaan seperti aplikasi SA-MP Launcher Android (server mengenali pemain HP
    // lewat gpci). Mode PC: serial bergaya PC milik HP ini + versi 0.3.7-R2, untuk server khusus PC.
    bs.writeStr8(pcMode_ ? pcSerial_ : std::string(kMobileSerial));
    bs.writeStr8(dl_ ? kVersionStringDl : (pcMode_ ? kVersionStringPc : kVersionString));
    connectedAt_ = nowMs();
    // SampVoice 3.1 (ConnectPacket): signature 0xDEADBEEF, versi 11, mikrofon.
    // Server tanpa SampVoice mengabaikan byte tambahan ini.
    bs.write<uint32_t>(0xDEADBEEFu);
    bs.write<uint8_t>(11);
    bs.write<uint8_t>(voiceMic_ ? 1 : 0);
    // CHandling: salam ke plugin server (seperti chandling.asi, dikirim tepat setelah sambungan
    // diterima supaya OnPlayerConnect server sudah tahu & mengirim handling model). Server tanpa
    // plugin itu mengabaikan paket ini.
    {
        SampEvent r;
        r.type = SampEvent::Type::CHandling;
        r.a = 0;
        push(r);
        chReplied_ = false;
        sendCHandlingInit();
    }
    rak_.sendRpc(kRpcClientJoin, bs, kReliable, 0);
    log("data pemain dikirim (" + nickname_ + "), SampVoice mikrofon " + std::string(voiceMic_ ? "ada" : "tidak ada (izin belum diberikan)"));
    SampEvent ev;
    ev.type = SampEvent::Type::Status;
    ev.text = "Tersambung, masuk sebagai " + nickname_ + "...";
    push(ev);
}

void SampClient::onPacket(const uint8_t* data, int bits) { onPacketData(data, bits, true); }

void SampClient::onPacketData(const uint8_t* data, int bits, bool hook) {
    BitStream bs(data, bits);
    uint8_t id = 0;
    bs.read(id);
    if (id == kIdTimestamp) {
        bs.skipBits(32);
        bs.read(id);
    }
    // script Lua (samp.events onReceivePacket): paket sinkron dll. boleh dibaca/diubah/dibuang.
    // Data untuk script diawali id paket (tanpa stempel waktu), seperti SAMPFUNCS.
    if (hook && id != kIdRpc && benyek::lua::active()) {
        int off = bs.readOffset() - 8;
        if (off >= 0 && (off & 7) == 0) {
            BitStream pk(data + off / 8, bits - off);
            if (!benyek::lua::receivePacket(id, pk)) return;
            bs = pk;
            bs.setReadOffset(0);
            bs.read(id);
        }
    }
    if (id == kIdPlayerSync || id == kIdVehicleSync || id == kIdPassengerSync) {
        onRemoteSync(id, bs);
        return;
    }
    if (id == kIdAimSync) {
        // bidikan pemain lain (kamera): dipakai untuk pose membidik ped-nya
        uint16_t pid = 0;
        uint8_t camMode = 0;
        Vec3 front, cam;
        if (!bs.read(pid) || !bs.read(camMode) || !bs.read(front.x) || !bs.read(front.y) || !bs.read(front.z) ||
            !bs.read(cam.x) || !bs.read(cam.y) || !bs.read(cam.z))
            return;
        if (pid >= 1004 || pid == playerId_) return;
        if (!std::isfinite(front.x) || !std::isfinite(front.y) || !std::isfinite(front.z) || !std::isfinite(cam.x) ||
            !std::isfinite(cam.y) || !std::isfinite(cam.z))
            return;
        // sisa AIM_SYNC_DATA: aimZ (float), zoom kamera (6 bit) | keadaan senjata (2 bit), aspek
        float aimZ = 0;
        uint8_t zoomState = 0, aspect = 0;
        if (!bs.read(aimZ) || !std::isfinite(aimZ)) aimZ = 0;
        bs.read(zoomState);
        bs.read(aspect);
        int64_t now = nowMs();
        if (now - aimPushAt_[pid] < 40) return;
        aimPushAt_[pid] = now;
        SampEvent ev;
        ev.type = SampEvent::Type::RemoteAim;
        ev.a = pid;
        ev.pos = cam;
        ev.target = front;
        ev.style = camMode;
        ev.value = aimZ;
        ev.b = zoomState;
        ev.id = aspect;
        push(ev);
        return;
    }
    if (id == kIdBulletSync) {
        // Sinkron peluru pemain lain: kalau kena pemain sendiri, darah dikurangi di
        // client ini (seperti SA-MP dengan lagcomp) lalu OnPlayerTakeDamage dikirim.
        uint16_t shooter = 0, hitId = 0xFFFF;
        uint8_t hitType = 0, weapon = 0;
        float f[9] = {};
        if (!bs.read(shooter) || !bs.read(hitType) || !bs.read(hitId)) return;
        for (int k = 0; k < 9; ++k) bs.read(f[k]);
        if (!bs.read(weapon)) return;
        if (shooter == playerId_) return;
        if (!(std::isfinite(f[3]) && std::isfinite(f[4]) && std::isfinite(f[5]) && (f[3] != 0 || f[4] != 0)) && hitType == 2) {
            // titik kena kosong: pakai titik asal + offset (beberapa client hanya mengisi offset)
            f[3] = f[0] + f[6];
            f[4] = f[1] + f[7];
            f[5] = f[2] + f[8];
        }
        if (std::isfinite(f[3]) && std::isfinite(f[4]) && std::isfinite(f[5]) && (f[3] != 0 || f[4] != 0)) {
            // tampilan: ped penembak ikut menembak ke titik itu (suara, kilat moncong)
            SampEvent shot;
            shot.type = SampEvent::Type::RemoteShot;
            shot.a = shooter;
            shot.b = weapon;
            shot.pos = Vec3{f[3], f[4], f[5]};
            shot.target = Vec3{f[0], f[1], f[2]};  // asal peluru
            shot.style = hitType;
            shot.id = hitId;
            push(shot);
        }
        if (hitType == 2 && hitId != 0xFFFF) {
            // kena kendaraan: kalau itu kendaraan yang kita setir, lukanya dihitung di client kita
            SampEvent car;
            car.type = SampEvent::Type::BulletHitCar;
            car.a = shooter;
            car.b = weapon;
            car.id = hitId;
            car.pos = Vec3{f[3], f[4], f[5]};
            push(car);
            return;
        }
        if (hitType != 1 || hitId != playerId_) return;
        SampEvent ev;
        ev.type = SampEvent::Type::BulletHitMe;
        ev.a = shooter;
        ev.b = weapon;
        push(ev);
        return;
    }
    if (id == kIdSampVoice) {
        if (voice_) voice_(data, bits);
        return;
    }
    if (id == kIdCHandling) {
        onCHandling(bs);
        return;
    }
    if (id == kIdMarkersSync) {
        // ShowPlayerMarkers global: posisi pemain di luar stream (int32 jumlah, lalu per pemain
        // u16 id, 1 bit aktif, kalau aktif int16 x, y, z), seperti CNetGame::Packet_MarkersSync.
        int32_t n = 0;
        if (!bs.read(n) || n < 0 || n > 1004) return;
        std::lock_guard<std::mutex> lock(markerMutex_);
        for (int32_t k = 0; k < n; ++k) {
            uint16_t pid = 0;
            bool active = false;
            if (!bs.read(pid) || !bs.readBit(active)) break;
            int16_t p[3] = {0, 0, 0};
            if (active && (!bs.read(p[0]) || !bs.read(p[1]) || !bs.read(p[2]))) break;
            if (pid >= 1004 || pid == playerId_) continue;
            if (!active) {
                globalMarkers_.erase(pid);
                continue;
            }
            auto it = players_.find(pid);
            MapMarker m{pid, float(p[0]), float(p[1]), float(p[2]), 0, std::string()};
            if (it != players_.end()) {
                m.color = it->second.color;
                m.name = it->second.name;
            }
            globalMarkers_[pid] = std::move(m);
        }
        return;
    }
    if (id == kIdTrailerSync) {
        // TRAILER_SYNC_DATA: trailer (u16), posisi, quaternion (w, x, y, z), kecepatan, putaran.
        // Diterapkan seperti kendaraan kosong (satu pengirim per kendaraan, dorongan halus).
        uint16_t pid = 0, vid = 0;
        float q[4];
        SampEvent ev;
        Vec3 vel, turn;
        if (!bs.read(pid) || !bs.read(vid) || !bs.read(ev.pos.x) || !bs.read(ev.pos.y) || !bs.read(ev.pos.z)) return;
        if (!bs.read(q[0]) || !bs.read(q[1]) || !bs.read(q[2]) || !bs.read(q[3])) return;
        bs.read(vel.x); bs.read(vel.y); bs.read(vel.z);
        bs.read(turn.x); bs.read(turn.y); bs.read(turn.z);
        if (!std::isfinite(ev.pos.x) || !std::isfinite(ev.pos.y) || !std::isfinite(ev.pos.z)) return;
        float n = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
        if (!(n > 0.5f && n < 2.0f)) return;
        float w = q[0] / n, x = q[1] / n, y = q[2] / n, z = q[3] / n;
        // sumbu kanan & depan, rumus sama dengan quatAxes (remote_motion.cpp / player_peds.cpp)
        Vec3 right{w * w + x * x - y * y - z * z, 2.0f * (x * y - z * w), 2.0f * (x * z + y * w)};
        Vec3 fwd{2.0f * (x * y + z * w), w * w - x * x + y * y - z * z, 2.0f * (y * z - x * w)};
        ev.type = SampEvent::Type::Unoccupied;
        ev.a = vid;
        ev.b = pid;
        ev.value = -1;
        ev.rot = fwd;
        ev.target = right;
        if (std::isfinite(vel.x) && std::isfinite(vel.y) && std::isfinite(vel.z)) ev.vel = vel;
        if (std::isfinite(turn.x) && std::isfinite(turn.y) && std::isfinite(turn.z)) ev.extra = turn;
        push(ev);
        return;
    }
    if (id == kIdUnoccupiedSync) {
        uint16_t pid = 0, vid = 0;
        uint8_t seat = 0;
        SampEvent ev;
        Vec3 roll, dir, vel, turn;
        if (!bs.read(pid) || !bs.read(vid) || !bs.read(seat)) return;
        if (!bs.read(roll.x) || !bs.read(roll.y) || !bs.read(roll.z) || !bs.read(dir.x) || !bs.read(dir.y) ||
            !bs.read(dir.z) || !bs.read(ev.pos.x) || !bs.read(ev.pos.y) || !bs.read(ev.pos.z))
            return;
        bs.read(vel.x); bs.read(vel.y); bs.read(vel.z);
        bs.read(turn.x); bs.read(turn.y); bs.read(turn.z);
        ev.value = -1;
        bs.read(ev.value);
        if (!std::isfinite(ev.pos.x) || !std::isfinite(ev.pos.y) || !std::isfinite(ev.pos.z)) return;
        ev.type = SampEvent::Type::Unoccupied;
        ev.a = vid;
        ev.b = pid;  // pengirim: dipakai memilih satu pengirim per kendaraan
        ev.rot = dir;
        ev.target = roll;
        if (std::isfinite(vel.x) && std::isfinite(vel.y) && std::isfinite(vel.z)) ev.vel = vel;
        if (std::isfinite(turn.x) && std::isfinite(turn.y) && std::isfinite(turn.z)) ev.extra = turn;
        push(ev);
        return;
    }
    if (id != kIdRpc) return;
    uint8_t rpcId = 0;
    uint32_t rpcBits = 0;
    if (!bs.read(rpcId) || !bs.readCompressed(rpcBits)) return;
    if (static_cast<int>(rpcBits) > bs.unreadBits()) return;
    std::vector<uint8_t> params(static_cast<size_t>((rpcBits + 7) >> 3) + 1, 0);
    if (rpcBits > 0) bs.readBits(params.data(), static_cast<int>(rpcBits), false);
    BitStream p(params.data(), static_cast<int>(rpcBits));
    // script Lua (samp.events onReceiveRpc) boleh membaca, mengubah, atau membuang RPC ini
    if (!benyek::lua::receiveRpc(rpcId, p)) return;
    onRpc(rpcId, p);
}

void SampClient::sendCHandlingInit() {
    BitStream hs;
    hs.write<uint8_t>(kIdCHandling);
    hs.write<uint8_t>(10);  // ACTION_INIT
    hs.write<uint32_t>(kCHandlingCompat);
    rak_.send(hs, kReliable, 0);
}

// Paket CHandling (Actions.h chandling): aksi u8, lalu data sesuai aksi. Nilai diteruskan ke thread
// game (chandling.cpp) yang memeriksa & menerapkannya.
void SampClient::onCHandling(BitStream& bs) {
    uint8_t action = 0;
    if (!bs.read(action)) return;
    SampEvent ev;
    ev.type = SampEvent::Type::CHandling;
    ev.a = action;
    switch (action) {
        case 11: {  // ACTION_INIT_RESPONSE: versi u32, diizinkan (1 bit)
            if (chReplied_) return;  // jawaban kedua (salam diulang): sudah diproses
            chReplied_ = true;
            uint32_t ver = 0;
            bool allowed = false;
            if (!bs.read(ver)) return;
            bs.readBit(allowed);
            ev.id = static_cast<int>(ver);
            ev.style = allowed ? 1 : 0;
            log(std::string("server memakai plugin CHandling (handling kendaraan dari server), ") +
                (allowed ? "aktif" : "versi tidak cocok"));
            break;
        }
        case 15:    // ACTION_RESET_MODEL: model u16
        case 16: {  // ACTION_RESET_VEHICLE: kendaraan u16
            uint16_t target = 0;
            if (!bs.read(target)) return;
            ev.b = target;
            break;
        }
        case 17:    // ACTION_SET_VEHICLE_HANDLING: kendaraan u16, jumlah u8, (atribut u8, jenis u8, nilai)...
        case 18: {  // ACTION_SET_MODEL_HANDLING: model u16, sama
            uint16_t target = 0;
            uint8_t count = 0;
            if (!bs.read(target) || !bs.read(count)) return;
            ev.b = target;
            for (int k = 0; k < count; ++k) {
                uint8_t attrib = 0, type = 0;
                if (!bs.read(attrib) || !bs.read(type)) return;
                uint32_t bits = 0;
                if (type == 3) {  // TYPE_BYTE
                    uint8_t v = 0;
                    if (!bs.read(v)) return;
                    bits = v;
                } else if (type == 1 || type == 2 || type == 4) {  // UINT, FLOAT, FLAG
                    if (!bs.read(bits)) return;
                } else {
                    return;  // jenis tak dikenal: sisa paket tidak bisa dibaca
                }
                ev.ints.push_back(attrib);
                ev.ints.push_back(type);
                ev.ints.push_back(static_cast<int>(bits));
            }
            break;
        }
        default:
            return;
    }
    push(ev);
}

// raknetEmulRpcReceiveBitStream / raknetEmulPacketReceiveBitStream dari script: diproses seolah
// datang dari server (thread jaringan).
void SampClient::emulRpc(int id, const std::vector<uint8_t>& data, int bits) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, id, data, bits] {
        BitStream p(data.data(), bits);
        onRpc(static_cast<uint8_t>(id), p);
    });
}
void SampClient::emulPacket(const std::vector<uint8_t>& data, int bits) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, data, bits] { onPacketData(data.data(), bits, false); });
}
// raknetSendRpc / raknetSendBitStream dari script.
void SampClient::sendRawRpc(int id, const std::vector<uint8_t>& data, int bits) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, id, data, bits] {
        BitStream p(data.data(), bits);
        rak_.sendRpc(static_cast<uint8_t>(id), p, kReliableOrdered, kChannelSyncRpc);
    });
}
void SampClient::sendRawPacket(const std::vector<uint8_t>& data, int bits) {
    if (bits < 8) return;
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, data, bits] {
        BitStream p(data.data(), bits);
        rak_.send(p, kUnreliableSequenced, 1);
    });
}

void SampClient::onRpc(uint8_t id, BitStream& bs) {
    SampEvent ev;
    {
        auto now = std::chrono::steady_clock::now();
        if (now < rpcWatchUntil_) {
            ++rpcWatch_[id];
        } else if (!rpcWatch_.empty()) {
            std::string s = "RPC dari server 30 dtk setelah mati (id x jumlah):";
            for (const auto& kv : rpcWatch_) s += " " + std::to_string(kv.first) + "x" + std::to_string(kv.second);
            log(s);
            rpcWatch_.clear();
        }
    }
    switch (id) {
        case kRpcInitGame: {
            // Lewati pengaturan dunia yang belum dipakai, ambil id pemain & nama server.
            bool b;
            float f;
            uint32_t u32;
            uint16_t pid = 0;
            uint8_t u8;
            bool zoneNames = false, noEnex = false, noTagLos = false, showTags = true;
            float tagDist = 70.0f;
            bool cjWalk = false;
            bs.readBit(zoneNames); bs.readBit(cjWalk); bs.readBit(b); bs.readBit(b);
            bs.read(f);
            bs.readBit(b);
            bs.read(tagDist);
            bool manualEngine = false;
            bs.readBit(noEnex); bs.readBit(noTagLos); bs.readBit(manualEngine);
            uint32_t classes = 0, markers = 1;
            bs.read(classes);
            bs.read(pid);
            bs.readBit(showTags);
            bs.read(markers);
            uint8_t hour = 12, weather = 0;
            bs.read(hour);
            bs.read(weather);
            float gravity = 0.008f;
            bs.read(gravity);
            classCount_ = static_cast<int>(classes);
            bs.readBit(b);
            bs.read(u32);
            bs.readBit(b);
            uint32_t footRate = 30, carRate = 30;
            bs.read(footRate);
            bs.read(carRate);
            uint32_t fireRate = 30, sendMult = 1, lagComp = 1;
            bs.read(fireRate); bs.read(sendMult); bs.read(lagComp);
            if (fireRate >= 10 && fireRate <= 200) firingRate_ = fireRate;
            log("server: lagcomp " + std::to_string(lagComp) + ", sinkron jalan " + std::to_string(footRate) +
                " ms, saat menembak " + std::to_string(fireRate) + " ms");
            std::string name;
            bs.readStr8(name);
            (void)u8;
            if (footRate >= 10 && footRate <= 200) onFootRate_ = footRate;
            if (carRate >= 10 && carRate <= 200) inCarRate_ = carRate;
            playerId_ = pid;
            joined_ = true;
            joinedOnce_ = true;
            // open.mp baru membuat data pemain setelah ClientJoin, jadi salam CHandling yang dikirim
            // sebelumnya bisa dibuang server: ulangi sekali kalau belum dijawab.
            if (!chReplied_) sendCHandlingInit();
            reconnectTry_ = 0;
            players_[pid].name = nickname_;
            log("diterima server \"" + name + "\" sebagai id " + std::to_string(pid));
            ev.type = SampEvent::Type::Joined;
            ev.text = name;
            ev.a = pid;
            // versi yang diterima server (diingat aplikasi): 1 = 0.3.DL, 0 = 0.3.7 setelah 0.3.DL ditolak,
            // 2 = 0.3.7 tanpa mencoba 0.3.DL (tidak diingat, supaya 0.3.DL tetap dicoba lain kali)
            ev.b = dl_ ? 1 : (dlTriedOther_ ? 0 : 2);
            ev.style = pcMode_ ? 1 : 0;  // masuk sebagai client PC (diingat per server)
            if (pcMode_) log("masuk sebagai client PC (" + std::string(dl_ ? kVersionStringDl : kVersionStringPc) + ")");
            push(ev);
            ev = SampEvent();
            ev.type = SampEvent::Type::SetTime;
            ev.a = hour;
            push(ev);
            ev = SampEvent();
            ev.type = SampEvent::Type::SetWeather;
            ev.a = weather;
            push(ev);
            ev = SampEvent();
            ev.type = SampEvent::Type::NameTags;
            ev.a = showTags ? 1 : 0;
            ev.b = noTagLos ? 1 : 0;
            ev.value = std::isfinite(tagDist) && tagDist > 0 ? tagDist : 70.0f;
            push(ev);
            ev = SampEvent();
            ev.type = SampEvent::Type::WorldFlags;
            ev.a = zoneNames ? 1 : 0;
            ev.b = noEnex ? 1 : 0;
            ev.id = manualEngine ? 1 : 0;  // ManualVehicleEngineAndLights: mesin diatur server
            ev.style = cjWalk ? 1 : 0;      // UsePlayerPedAnims: semua skin bergerak seperti CJ
            log(std::string("server: mesin kendaraan ") + (manualEngine ? "manual (diatur server)" : "otomatis GTA"));
            log(std::string("server: gerak pemain ") + (cjWalk ? "seperti CJ (UsePlayerPedAnims)" : "sesuai skin"));
            push(ev);
            ev = SampEvent();
            ev.type = SampEvent::Type::Markers;
            ev.a = static_cast<int>(markers);
            push(ev);
            ev = SampEvent();
            ev.type = SampEvent::Type::Gravity;
            ev.value = gravity;
            push(ev);
            // 0.3.DL: server menunggu laporan "selesai mengunduh" (OnPlayerFinishedDownloading).
            // Biasanya dipicu perubahan virtual world dari server; kalau tidak datang, lapor sendiri.
            if (dl_ && !dlFinishSent_) dlFinishAt_ = nowMs() + 2500;
            // Masuk pemilihan kelas seperti client SA-MP: minta kelas 0.
            BitStream rc;
            rc.write<uint16_t>(0);
            rak_.sendRpc(kRpcRequestClass, rc, kReliable, kChannelSyncRpc);
            break;
        }
        case kRpcDlModelInfo: {
            uint32_t pool = 0, dffCrc = 0, txdCrc = 0, dffSize = 0, txdSize = 0;
            int32_t count = 0, world = 0, baseId = 0, newId = 0;
            uint8_t type = 0, timeOn = 0, timeOff = 0;
            bool ok = bs.read(pool) && bs.read(count) && bs.read(type) && bs.read(world) && bs.read(baseId) &&
                      bs.read(newId) && bs.read(dffCrc) && bs.read(txdCrc) && bs.read(dffSize) && bs.read(txdSize);
            bs.read(timeOn);
            bs.read(timeOff);
            if (!ok) break;
            dlBase_[newId] = baseId;
            benyekDlDefine(newId, baseId, dffCrc, txdCrc, dffSize);
            dlBytes_ += static_cast<uint64_t>(dffSize) + txdSize;
            // Berkas yang belum ada di HP masuk antrean; alamatnya diminta satu per satu (dlAskTick)
            // lalu diunduh aplikasi (Kotlin). Hanya kalau pemain menyalakan "Model custom 0.3.DL".
            if (dlDownload_) {
                const uint32_t crcs[2] = {dffCrc, txdCrc};
                const uint32_t sizes[2] = {dffSize, txdSize};
                for (int k = 0; k < 2; ++k) {
                    const uint64_t key = (static_cast<uint64_t>(k + 1) << 32) | crcs[k];
                    if (!crcs[k] || !dlSeen_.insert(key).second) continue;  // berkas sama dipakai banyak model
                    if (dlHave_ && dlHave_(crcs[k], k + 1)) continue;
                    dlAsk_.push_back(DlAsk{crcs[k], k + 1, sizes[k]});
                }
            }
            if (static_cast<int32_t>(pool) + 1 >= count) {
                log("0.3.DL: " + std::to_string(count) + " model custom, total berkas " +
                    std::to_string(dlBytes_ / (1024 * 1024)) + " MB, perlu diunduh " + std::to_string(dlAsk_.size()) + " berkas");
                SampEvent ie;
                ie.type = SampEvent::Type::DlInfo;
                ie.a = count;
                ie.b = static_cast<int>(dlAsk_.size());
                uint64_t need = 0;
                for (const auto& x : dlAsk_) need += x.size;
                ie.value = static_cast<float>(need / 1024);  // KB
                push(ie);
            }
            // Model custom belum dimuat ke engine: dipakai model dasarnya (seperti yang dilihat
            // client 0.3.7 di server yang mengizinkan 0.3.7).
            if (pool == 0 || static_cast<int32_t>(pool) + 1 >= count)
                log("0.3.DL: model custom " + std::to_string(pool + 1) + "/" + std::to_string(count) + " (id " +
                    std::to_string(newId) + " -> dasar " + std::to_string(baseId) + ")");
            break;
        }
        case kRpcSetPlayerVirtualWorld: {
            // Hanya dikirim ke client 0.3.DL. Client asli memeriksa model dunia itu lalu melapor
            // selesai; server menjalankan OnPlayerFinishedDownloading (sering dipakai untuk login).
            if (!dl_) break;
            int32_t world = 0;
            bs.read(world);
            dlFinishAt_ = 0;
            dlFinishSent_ = true;
            rak_.sendRpc(kRpcDlFinishDownload, BitStream(), kReliable, kChannelSyncRpc);
            break;
        }
        case kRpcDlModelUrl: {
            // isi: u8 penanda, u8 jenis berkas, u32 crc, teks alamat (panjang u8)
            uint8_t k = 0, head = 0;
            uint32_t crc = 0;
            std::string url;
            bs.read(head);
            bs.read(k);
            bs.read(crc);
            bs.readStr8(url);
            char hex[16];
            snprintf(hex, sizeof hex, "%08X", crc);
            static int urlLogs = 0;
            if (urlLogs++ < 3) log("0.3.DL: alamat unduh (jenis " + std::to_string(k) + ", crc " + hex + "): " + url.substr(0, 160));
            dlAskWaiting_ = false;
            if (dlDownload_ && !url.empty()) {
                SampEvent ue;
                ue.type = SampEvent::Type::DlFileUrl;
                ue.a = k;
                ue.id = static_cast<int>(crc);
                ue.text = url;
                push(ue);
            }
            break;
        }
        case kRpcDlDownloadCompleted:
            break;
        case kRpcConnectionRejected: {
            uint8_t reason = 0;
            bs.read(reason);
            ev.type = SampEvent::Type::Status;
            if (reason == 1 && !dlTriedOther_) {
                dlRetry_ = true;
                ev.text = dl_ ? "Server memakai SA-MP 0.3.7, menyambung ulang..." : "Server memakai SA-MP 0.3.DL, menyambung ulang...";
                push(ev);
                break;
            }
            ev.text = reason == 1 ? "Ditolak: versi client tidak cocok" : reason == 2 ? "Ditolak: nama tidak valid"
                    : reason == 3 ? "Ditolak: nama sudah dipakai" : "Ditolak server (kode " + std::to_string(reason) + ")";
            push(ev);
            break;
        }
        case kRpcShowDialog: {
            int16_t did = 0;
            uint8_t style = 0;
            bs.read(did);
            bs.read(style);
            bs.readStr8(ev.title);
            bs.readStr8(ev.button1);
            bs.readStr8(ev.button2);
            readCompressedString(bs, ev.text);
            if (did < 0) {
                ev.type = SampEvent::Type::DialogHide;
                ev.id = -1;
            } else {
                ev.type = SampEvent::Type::Dialog;
                ev.id = did;
                ev.style = style;
            }
            push(ev);
            break;
        }
        case kRpcClientMessage: {
            uint32_t color = 0;
            bs.read(color);
            bs.readStr32(ev.text);
            ev.type = SampEvent::Type::Chat;
            ev.color = color;
            recentChat_.push_back(ev.text.substr(0, 160));
            if (recentChat_.size() > 6) recentChat_.pop_front();
            push(ev);
            break;
        }
        case kRpcChat: {
            uint16_t from = 0;
            std::string msg;
            bs.read(from);
            bs.readStr8(msg);
            ev.type = SampEvent::Type::Chat;
            ev.color = 0xFFFFFFFF;
            ev.a = from;
            ev.style = 1;     // chat pemain (bukan pesan server): samp.events onChatMessage
            ev.title = msg;   // isi pesan asli tanpa nama
            // Seperti SA-MP: nama berwarna warna pemain, lalu ": pesan" putih.
            {
                uint32_t rgb = 0xFFFFFF;
                auto it = players_.find(from);
                if (it != players_.end() && (it->second.color >> 8) != 0) rgb = it->second.color >> 8;
                char col[16];
                snprintf(col, sizeof col, "{%06X}", rgb & 0xFFFFFF);
                ev.text = std::string(col) + playerName(from) + "{FFFFFF}: " + msg;
            }
            push(ev);
            break;
        }
        case kRpcGameText: {
            uint32_t style = 0, time = 0;
            bs.read(style);
            bs.read(time);
            bs.readStr32(ev.text);
            ev.type = SampEvent::Type::GameText;
            ev.a = static_cast<int>(time);
            ev.b = static_cast<int>(style);
            push(ev);
            break;
        }
        case kRpcRequestClass:
        case kRpcSetSpawnInfo: {
            uint8_t selectable = 1;
            if (id == kRpcRequestClass) bs.read(selectable);
            uint8_t team = 0, unk = 0;
            uint32_t skin = 0;
            bs.read(team);
            bs.read(skin);
            if (dl_) {
                uint32_t customSkin = 0;  // skin custom: dipakai kalau sudah terpasang, kalau belum skin dasarnya
                bs.read(customSkin);
                skin = dlSkin(skin, customSkin);
            }
            bs.read(unk);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.angle);
            uint32_t weapons[3] = {}, ammo[3] = {};
            for (auto& w : weapons) bs.read(w);
            for (auto& a : ammo) bs.read(a);
            for (int k = 0; k < 3; ++k) {
                if (weapons[k] == 0 || weapons[k] > 46) continue;
                ScoreRow r;  // dipakai sebagai pasangan senjata/peluru
                r.id = static_cast<int>(weapons[k]);
                r.score = static_cast<int>(ammo[k]);
                ev.rows.push_back(r);
            }
            ev.type = SampEvent::Type::SpawnInfo;
            ev.a = static_cast<int>(skin);
            ev.b = team;
            push(ev);
            if (id == kRpcRequestClass) {
                ev.type = SampEvent::Type::ClassInfo;
                ev.b = selectable;
                push(ev);
            }
            break;
        }
        case kRpcRequestSpawn: {
            uint32_t allow = 0;
            bs.read(allow);
            if (allow == 0) break;
            // 1 = boleh spawn (jawaban permintaan kita), 2 = server memaksa spawn
            rak_.sendRpc(kRpcSpawn, BitStream(), kReliable, kChannelSyncRpc);
            spawned_ = true;
            ev.type = SampEvent::Type::Spawn;
            push(ev);
            log("spawn (izin " + std::to_string(allow) + ")");
            break;
        }
        case kRpcSetPlayerPos:
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            // Server kadang memindah pemain ke koordinat raksasa (log 14-12 05:44: y = -1.4e30,
            // dipakai menyembunyikan pemain saat login). Engine HP menghitung sektor & streaming
            // dari posisi ini; dibatasi ke batas dunia SA-MP (+-20000) supaya tetap jauh tapi aman.
            for (float* c : {&ev.pos.x, &ev.pos.y, &ev.pos.z}) {
                if (!std::isfinite(*c)) *c = 0;
                *c = std::fmax(-20000.0f, std::fmin(20000.0f, *c));
            }
            ev.type = SampEvent::Type::SetPos;
            push(ev);
            break;
        case kRpcSetPlayerFacingAngle:
            bs.read(ev.angle);
            ev.type = SampEvent::Type::SetFacing;
            push(ev);
            break;
        case kRpcSetPlayerHealth:
            bs.read(ev.value);
            ev.type = SampEvent::Type::SetHealth;
            push(ev);
            break;
        case kRpcSetPlayerArmour:
            bs.read(ev.value);
            ev.type = SampEvent::Type::SetArmour;
            push(ev);
            break;
        case kRpcSetPlayerSkin: {
            uint32_t pid = 0, skin = 0;
            if (dl_) {
                // 0.3.DL: id pemain 16 bit, lalu skin dasar dan skin custom
                uint16_t pid16 = 0;
                uint32_t customSkin = 0;
                bs.read(pid16);
                bs.read(skin);
                bs.read(customSkin);
                skin = dlSkin(skin, customSkin);
                pid = pid16;
            } else {
                bs.read(pid);
                bs.read(skin);
            }
            ev.type = SampEvent::Type::SetSkin;
            ev.a = static_cast<int>(pid);
            ev.b = static_cast<int>(skin);
            push(ev);
            break;
        }
        case kRpcSetPlayerInterior: {
            uint8_t interior = 0;
            bs.read(interior);
            ev.type = SampEvent::Type::SetInterior;
            ev.a = interior;
            push(ev);
            break;
        }
        case kRpcSetPlayerTime: {
            uint8_t h = 0, m = 0;
            bs.read(h);
            bs.read(m);
            ev.type = SampEvent::Type::SetTime;
            ev.a = h;
            ev.b = m;
            push(ev);
            break;
        }
        case kRpcSetPlayerWeather: {
            uint8_t w = 0;
            bs.read(w);
            ev.type = SampEvent::Type::SetWeather;
            ev.a = w;
            push(ev);
            break;
        }
        case kRpcTogglePlayerControllable: {
            uint8_t on = 1;
            bs.read(on);
            ev.type = SampEvent::Type::Controllable;
            ev.a = on;
            push(ev);
            break;
        }
        case kRpcSetCameraPos:
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.type = SampEvent::Type::CameraPos;
            push(ev);
            break;
        case kRpcSetCameraLookAt: {
            uint8_t cut = 2;
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(cut);
            ev.type = SampEvent::Type::CameraLookAt;
            ev.a = cut == 1 ? 1 : 2;
            push(ev);
            break;
        }
        case kRpcInterpolateCamera: {
            // InterpolateCameraPos/LookAt: kamera bergerak halus (CAMERA_SET_VECTOR_*).
            bool setPos = false;
            Vec3 from;
            uint32_t time = 0;
            uint8_t cut = 2;
            bs.readBit(setPos);
            bs.read(from.x);
            bs.read(from.y);
            bs.read(from.z);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(time);
            bs.read(cut);
            ev.type = SampEvent::Type::CameraInterp;
            ev.a = setPos ? 1 : 0;
            ev.target = ev.pos;
            ev.pos = from;
            ev.b = static_cast<int>(time);
            ev.style = cut;
            push(ev);
            break;
        }
        case kRpcCameraBehind:
            ev.type = SampEvent::Type::CameraBehind;
            push(ev);
            break;
        case kRpcAttachCameraToObject: {
            // AttachCameraToObject / AttachCameraToPlayerObject: kamera menempel di objek
            // (mis. kamera "live" yang dipasang server), menghadap ke depan objek.
            uint16_t obj = 0xffff;
            bs.read(obj);
            ev.type = SampEvent::Type::CameraAttachObject;
            ev.a = obj;
            push(ev);
            break;
        }
        case kRpcGivePlayerMoney: {
            int32_t m = 0;
            bs.read(m);
            ev.type = SampEvent::Type::Money;
            ev.a = m;
            push(ev);
            break;
        }
        case kRpcResetPlayerMoney:
            ev.type = SampEvent::Type::Money;
            ev.a = 0;
            ev.b = 1;
            push(ev);
            break;
        case kRpcPlayerStreamIn: {
            uint16_t pid = 0;
            uint8_t team = 0;
            uint32_t skin = 0, color = 0;
            bs.read(pid);
            bs.read(team);
            bs.read(skin);
            if (dl_) {
                uint32_t customSkin = 0;
                bs.read(customSkin);
                skin = dlSkin(skin, customSkin);
            }
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.angle);
            bs.read(color);
            if (pid == playerId_) break;
            if (color) players_[pid].color = color;
            ev.type = SampEvent::Type::PlayerIn;
            ev.a = pid;
            ev.b = static_cast<int>(skin);
            ev.style = team;
            ev.color = color ? color : players_[pid].color;
            ev.text = playerName(pid);
            push(ev);
            break;
        }
        case kRpcShowTextDraw: {
            // Warna di paket: ABGR (A byte atas, R byte bawah) -> ubah ke RGBA.
            auto rgba = [](uint32_t abgr) {
                uint32_t a = abgr >> 24, b = (abgr >> 16) & 0xFF, g = (abgr >> 8) & 0xFF, r = abgr & 0xFF;
                return (r << 24) | (g << 16) | (b << 8) | a;
            };
            TextDrawData& t = ev.td;
            uint16_t tid = 0;
            uint32_t c = 0;
            bs.read(tid);
            t.id = tid;
            bs.read(t.flags);
            bs.read(t.letterX);
            bs.read(t.letterY);
            bs.read(c);
            t.letterColor = rgba(c);
            bs.read(t.textX);
            bs.read(t.textY);
            bs.read(c);
            t.boxColor = rgba(c);
            bs.read(t.shadow);
            bs.read(t.outline);
            bs.read(c);
            t.backColor = rgba(c);
            bs.read(t.style);
            bs.read(t.selectable);
            bs.read(t.x);
            bs.read(t.y);
            bs.read(t.model);
            if (dl_) {
                // id custom: skin 20001..30000, objek negatif (terbaca sebagai 16 bit)
                int m = t.model >= 0x8000 ? static_cast<int>(static_cast<int16_t>(t.model)) : static_cast<int>(t.model);
                m = mapModel(m);
                t.model = static_cast<uint16_t>(m < 0 ? kQuestionMarkModel : m);
            }
            bs.read(t.rotX);
            bs.read(t.rotY);
            bs.read(t.rotZ);
            bs.read(t.zoom);
            bs.read(t.color1);
            bs.read(t.color2);
            uint16_t len = 0;
            bs.read(len);
            if (len > 0 && len <= 4096 && len * 8 <= bs.unreadBits()) {
                t.text.resize(len);
                bs.readBytes(&t.text[0], len);
            }
            ev.type = SampEvent::Type::TextDrawShow;
            push(ev);
            break;
        }
        case kRpcHideTextDraw: {
            uint16_t tid = 0;
            bs.read(tid);
            ev.type = SampEvent::Type::TextDrawHide;
            ev.a = tid;
            push(ev);
            break;
        }
        case kRpcTextDrawSetString: {
            uint16_t tid = 0, len = 0;
            bs.read(tid);
            bs.read(len);
            if (len <= 4096 && len * 8 <= bs.unreadBits()) {
                ev.text.resize(len);
                if (len) bs.readBytes(&ev.text[0], len);
            }
            ev.type = SampEvent::Type::TextDrawText;
            ev.a = tid;
            push(ev);
            break;
        }
        case kRpcSelectTextDraw: {
            bool on = false;
            uint32_t color = 0;
            bs.readBit(on);
            bs.read(color);
            ev.type = SampEvent::Type::TextDrawSelect;
            ev.a = on ? 1 : 0;
            ev.color = color;
            push(ev);
            break;
        }
        case kRpcCreateObject: {
            uint16_t oid = 0;
            int32_t model = 0;
            bs.read(oid);
            bs.read(model);
            model = mapModel(model);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.rot.x);
            bs.read(ev.rot.y);
            bs.read(ev.rot.z);
            {
                float drawDist = 0;
                uint8_t noCamCol = 0, count = 0, syncRot = 0;
                uint16_t attVeh = 0xFFFF, attObj = 0xFFFF;
                bool ok = bs.read(drawDist) && bs.read(noCamCol) && bs.read(attVeh) && bs.read(attObj);
                if (ok && (attVeh != 0xFFFF || attObj != 0xFFFF))
                    ok = bs.read(ev.target.x) && bs.read(ev.target.y) && bs.read(ev.target.z) && bs.read(ev.extra.x) &&
                         bs.read(ev.extra.y) && bs.read(ev.extra.z) && bs.read(syncRot);
                ev.id = attVeh;
                ev.style = attObj;
                if (ok && bs.read(count)) {
                    for (int k = 0; k < count && k < 16; ++k) {
                        ObjMaterial m;
                        if (!readObjMaterial(bs, m)) break;
                        ev.mats.push_back(m);
                    }
                }
            }
            ev.type = SampEvent::Type::ObjectCreate;
            ev.a = oid;
            ev.b = model;
            push(ev);
            break;
        }
        case kRpcSetObjectMaterial: {
            uint16_t oid = 0;
            bs.read(oid);
            ObjMaterial m;
            if (!readObjMaterial(bs, m)) break;
            ev.mats.push_back(m);
            ev.a = oid;
            ev.type = SampEvent::Type::ObjectMaterial;
            push(ev);
            break;
        }
        case kRpcDestroyObject:
        case kRpcStopObject: {
            uint16_t oid = 0;
            bs.read(oid);
            ev.type = id == kRpcDestroyObject ? SampEvent::Type::ObjectDestroy : SampEvent::Type::ObjectStop;
            ev.a = oid;
            push(ev);
            break;
        }
        case kRpcSetObjectPos:
        case kRpcSetObjectRot: {
            uint16_t oid = 0;
            Vec3 v;
            bs.read(oid);
            bs.read(v.x);
            bs.read(v.y);
            bs.read(v.z);
            ev.a = oid;
            if (id == kRpcSetObjectPos) {
                ev.type = SampEvent::Type::ObjectPos;
                ev.pos = v;
            } else {
                ev.type = SampEvent::Type::ObjectRot;
                ev.rot = v;
            }
            push(ev);
            break;
        }
        case kRpcMoveObject: {
            uint16_t oid = 0;
            bs.read(oid);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.target.x);
            bs.read(ev.target.y);
            bs.read(ev.target.z);
            bs.read(ev.value);
            bs.read(ev.rot.x);
            bs.read(ev.rot.y);
            bs.read(ev.rot.z);
            ev.type = SampEvent::Type::ObjectMove;
            ev.a = oid;
            push(ev);
            break;
        }
        case kRpcVehicleStreamIn: {
            uint16_t vid = 0;
            uint32_t model = 0;
            uint8_t c1 = 0, c2 = 0, interior = 0;
            bs.read(vid);
            bs.read(model);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.angle);
            bs.read(c1);
            bs.read(c2);
            bs.read(ev.value);
            bs.read(interior);
            uint32_t doorDmg = 0, panelDmg = 0;
            uint8_t lightDmg = 0, tyreDmg = 0, siren = 0, paintjob = 0;
            int32_t body1 = -1, body2 = -1;
            bool more = bs.read(doorDmg) && bs.read(panelDmg) && bs.read(lightDmg) && bs.read(tyreDmg) && bs.read(siren);
            if (more) {
                for (int k = 0; k < 14; ++k) {
                    uint8_t mod = 0;
                    if (!bs.read(mod)) break;
                    if (mod) ev.ints.push_back(mod + 999);
                }
                bs.read(paintjob);
                bs.read(body1);
                bs.read(body2);
            }
            if (body1 >= 0 && body1 < 256) c1 = static_cast<uint8_t>(body1);
            if (body2 >= 0 && body2 < 256) c2 = static_cast<uint8_t>(body2);
            ev.type = SampEvent::Type::VehicleIn;
            ev.a = vid;
            ev.b = static_cast<int>(model);
            ev.color = c1 | (static_cast<uint32_t>(c2) << 8);
            ev.id = interior;
            // Di data kendaraan baru SA-MP menyimpan paintjob + 1: 0 = tidak ada, 1..3 = paintjob 0..2
            // (client PC & open.mp: SetPaintJob(bytePaintjob - 1)). Dulu 0 dipasang sebagai paintjob 0,
            // jadi mobil tanpa paintjob tampil ber-paintjob di client ini.
            ev.style = paintjob ? static_cast<int>(paintjob) - 1 : -1;
            ev.color2 = tyreDmg;
            push(ev);
            if (doorDmg || panelDmg || lightDmg || tyreDmg) {
                SampEvent d;
                d.type = SampEvent::Type::VehicleDamage;
                d.a = vid;
                d.id = static_cast<int>(panelDmg);
                d.style = static_cast<int>(doorDmg);
                d.b = lightDmg;
                d.color = tyreDmg;
                push(d);
            }
            break;
        }
        case kRpcVehicleStreamOut: {
            uint16_t vid = 0;
            bs.read(vid);
            ev.type = SampEvent::Type::VehicleOut;
            ev.a = vid;
            push(ev);
            break;
        }
        case kRpcSetVehicleHealth: {
            uint16_t vid = 0;
            bs.read(vid);
            bs.read(ev.value);
            ev.type = SampEvent::Type::VehicleHealth;
            ev.a = vid;
            push(ev);
            break;
        }
        case kRpcSetVehiclePos: {
            uint16_t vid = 0;
            bs.read(vid);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.type = SampEvent::Type::VehiclePos;
            ev.a = vid;
            push(ev);
            break;
        }
        case kRpcSetVehicleZAngle: {
            uint16_t vid = 0;
            bs.read(vid);
            bs.read(ev.angle);
            ev.type = SampEvent::Type::VehicleAngle;
            ev.a = vid;
            push(ev);
            break;
        }
        case kRpcSetVehicleParams: {
            uint16_t vid = 0;
            uint8_t engine = 0xFF, lights = 0xFF, alarm = 0xFF, doors = 0xFF, bonnet = 0xFF, boot = 0xFF,
                    objective = 0xFF, siren = 0xFF;
            bs.read(vid);
            bs.read(engine);
            bs.read(lights);
            bs.read(alarm);
            bs.read(doors);
            bs.read(bonnet);
            bs.read(boot);
            bs.read(objective);
            bs.read(siren);
            ev.type = SampEvent::Type::VehicleParams;
            ev.a = vid;
            ev.b = doors == 1 ? 1 : doors == 0 ? 0 : -1;
            ev.id = engine == 1 ? 1 : engine == 0 ? 0 : -1;
            push(ev);
            SampEvent l;
            l.type = SampEvent::Type::VehicleLights;
            l.a = vid;
            auto tri = [](uint8_t v) { return v == 1 ? 1 : v == 0 ? 0 : -1; };
            l.b = tri(lights);
            l.id = tri(siren);
            l.style = tri(bonnet);
            l.color = static_cast<uint32_t>(tri(boot));
            push(l);
            break;
        }
        case kRpcLinkVehicleInterior: {
            uint16_t vid = 0;
            uint8_t interior = 0;
            bs.read(vid);
            bs.read(interior);
            ev.type = SampEvent::Type::VehicleInterior;
            ev.a = vid;
            ev.b = interior;
            push(ev);
            break;
        }
        case kRpcPutPlayerInVehicle: {
            uint16_t vid = 0;
            uint8_t seat = 0;
            bs.read(vid);
            bs.read(seat);
            ev.type = SampEvent::Type::PutInVehicle;
            ev.a = vid;
            ev.b = seat;
            push(ev);
            break;
        }
        case kRpcRemovePlayerFromVehicle:
            ev.type = SampEvent::Type::RemoveFromVehicle;
            push(ev);
            break;
        case kRpcPlayerStreamOut: {
            uint16_t pid = 0;
            bs.read(pid);
            ev.type = SampEvent::Type::PlayerOut;
            ev.a = pid;
            push(ev);
            break;
        }
        case kRpcPlayerJoin: {
            uint16_t pid = 0;
            uint32_t color = 0;
            uint8_t npc = 0;
            std::string name;
            bs.read(pid);
            bs.read(color);
            bs.read(npc);
            bs.readStr8(name);
            players_[pid] = Remote{name, color};
            benyek::lua::playerJoin(pid, name, color, npc != 0);
            break;
        }
        case kRpcPlayerQuit: {
            uint16_t pid = 0;
            bs.read(pid);
            players_.erase(pid);
            {
                std::lock_guard<std::mutex> lock(markerMutex_);
                globalMarkers_.erase(pid);
            }
            benyek::lua::playerQuit(pid);
            ev.type = SampEvent::Type::PlayerOut;  // keluar server: ped & objek menempelnya ikut hilang
            ev.a = pid;
            push(ev);
            break;
        }
        case kRpcSetPlayerName: {
            uint16_t pid = 0;
            std::string name;
            uint8_t ok = 1;
            bs.read(pid);
            bs.readStr8(name);
            bs.read(ok);
            if (ok) {
                players_[pid].name = name;
                benyek::lua::playerName(pid, name);
                ev.type = SampEvent::Type::PlayerInfo;
                ev.a = pid;
                ev.text = name;
                ev.color = players_[pid].color;
                push(ev);
            }
            break;
        }
        case kRpcSetPlayerColor: {
            uint16_t pid = 0;
            uint32_t color = 0;
            bs.read(pid);
            bs.read(color);
            players_[pid].color = color;
            benyek::lua::playerColor(pid, color);
            ev.type = SampEvent::Type::PlayerInfo;
            ev.a = pid;
            ev.text = playerName(pid);
            ev.color = color;
            push(ev);
            break;
        }
        case kRpcPlayAudioStream: {
            uint8_t len = 0;
            if (!bs.read(len)) break;
            ev.text.resize(len);
            if (len && !bs.readBytes(&ev.text[0], len)) break;
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.value);  // jarak dengar
            uint8_t usePos = 0;
            bs.read(usePos);
            ev.a = usePos ? 1 : 0;
            ev.type = SampEvent::Type::AudioStream;
            push(ev);
            break;
        }
        case kRpcStopAudioStream:
            ev.type = SampEvent::Type::AudioStop;
            push(ev);
            break;
        case kRpcPlaySound: {
            uint32_t sound = 0;
            bs.read(sound);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.a = static_cast<int>(sound);
            ev.type = SampEvent::Type::PlaySound;
            // dicatat supaya bunyi yang tidak dikenali pemain bisa dilacak dari log
            if (++soundLogCount_ <= 40 || soundLogCount_ % 50 == 0)
                log("suara dari server: id " + std::to_string(sound) + " (ke-" + std::to_string(soundLogCount_) + ")");
            push(ev);
            break;
        }
        case kRpcGivePlayerWeapon: {
            uint32_t weapon = 0, ammo = 0;
            bs.read(weapon);
            bs.read(ammo);
            log("RPC GivePlayerWeapon " + std::to_string(weapon) + " peluru " + std::to_string(ammo));
            ev.type = SampEvent::Type::Weapon;
            ev.style = 1;
            ev.a = static_cast<int>(weapon);
            ev.b = static_cast<int>(ammo);
            push(ev);
            break;
        }
        case kRpcResetPlayerWeapons:
            log("RPC ResetPlayerWeapons");
            ev.type = SampEvent::Type::Weapon;
            ev.style = 2;
            push(ev);
            break;
        case kRpcSetArmedWeapon: {
            uint32_t weapon = 0;
            bs.read(weapon);
            log("RPC SetPlayerArmedWeapon " + std::to_string(weapon));
            ev.type = SampEvent::Type::Weapon;
            ev.style = 3;
            ev.a = static_cast<int>(weapon);
            push(ev);
            break;
        }
        case kRpcRemoveBuilding: {
            int32_t model = 0;
            bs.read(model);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.value);
            ev.a = model;
            ev.type = SampEvent::Type::RemoveBuilding;
            push(ev);
            break;
        }
        case kRpcApplyAnimation: {
            uint16_t pid = 0;
            uint8_t len = 0;
            bs.read(pid);
            bs.read(len);
            ev.title.resize(len);  // pustaka
            if (len && !bs.readBytes(&ev.title[0], len)) break;
            len = 0;
            bs.read(len);
            ev.text.resize(len);  // nama animasi
            if (len && !bs.readBytes(&ev.text[0], len)) break;
            bs.read(ev.value);  // delta
            bool loop = false, lockX = false, lockY = false, freeze = false;
            bs.readBit(loop);
            bs.readBit(lockX);
            bs.readBit(lockY);
            bs.readBit(freeze);
            uint32_t time = 0;
            bs.read(time);
            ev.a = pid == playerId_ ? -1 : pid;  // -1 = pemain sendiri
            ev.b = (loop ? 1 : 0) | (lockX ? 2 : 0) | (lockY ? 4 : 0) | (freeze ? 8 : 0);
            if (std::chrono::steady_clock::now() < rpcWatchUntil_ || pid == playerId_) {
                bool isNull = ev.text.size() == 4 && (ev.text[0] | 0x20) == 'n' && (ev.text[1] | 0x20) == 'u';
                if (!isNull)
                    log("RPC animasi: pemain " + std::to_string(pid) + " (saya " + std::to_string(playerId_) + ") " +
                        ev.title + "/" + ev.text);
            }
            ev.style = static_cast<int>(time);
            ev.type = SampEvent::Type::Animation;
            push(ev);
            break;
        }
        case kRpcClearAnimations: {
            uint16_t pid = 0;
            bs.read(pid);
            ev.a = pid == playerId_ ? -1 : pid;
            ev.type = SampEvent::Type::AnimationClear;
            push(ev);
            break;
        }
        case kRpcGangZoneCreate: {
            uint16_t zid = 0;
            bs.read(zid);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.target.x);
            bs.read(ev.target.y);
            bs.read(ev.color);  // mentah dari server (byte = CRGBA)
            ev.a = zid;
            ev.b = 0;
            ev.type = SampEvent::Type::GangZone;
            push(ev);
            break;
        }
        case kRpcGangZoneDestroy:
        case kRpcGangZoneStopFlash: {
            uint16_t zid = 0;
            bs.read(zid);
            ev.a = zid;
            ev.b = id == kRpcGangZoneDestroy ? 1 : 3;
            ev.type = SampEvent::Type::GangZone;
            push(ev);
            break;
        }
        case kRpcGangZoneFlash: {
            uint16_t zid = 0;
            bs.read(zid);
            bs.read(ev.color);
            ev.a = zid;
            ev.b = 2;
            ev.type = SampEvent::Type::GangZone;
            push(ev);
            break;
        }
        case kRpcChatBubble: {
            uint16_t pid = 0;
            uint32_t color = 0, time = 0;
            uint8_t len = 0;
            bs.read(pid);
            bs.read(color);
            bs.read(ev.value);
            bs.read(time);
            bs.read(len);
            ev.text.resize(len);
            if (len && !bs.readBytes(&ev.text[0], len)) break;
            ev.a = pid;
            ev.color = color;
            ev.style = static_cast<int>(time);
            ev.type = SampEvent::Type::ChatBubble;
            push(ev);
            break;
        }
        case kRpcSetPlayerAttachedObject: {
            uint16_t pid = 0;
            uint32_t index = 0;
            bool create = false;
            bs.read(pid);
            bs.read(index);
            bs.readBit(create);
            ev.a = pid;
            ev.b = static_cast<int>(index);
            ev.id = create ? 1 : 0;
            if (create) {
                uint32_t model = 0, bone = 0, c1 = 0, c2 = 0;
                bs.read(model);
                model = static_cast<uint32_t>(mapModel(static_cast<int32_t>(model)));
                bs.read(bone);
                bs.read(ev.pos.x);
                bs.read(ev.pos.y);
                bs.read(ev.pos.z);
                bs.read(ev.rot.x);
                bs.read(ev.rot.y);
                bs.read(ev.rot.z);
                bs.read(ev.target.x);  // skala
                bs.read(ev.target.y);
                bs.read(ev.target.z);
                bs.read(c1);
                bs.read(c2);
                ev.style = static_cast<int>(model);
                ev.value = static_cast<float>(bone);
                ev.color = c1;
                ev.color2 = c2;
            }
            ev.type = SampEvent::Type::AttachedObject;
            push(ev);
            break;
        }
        case kRpcShowNameTag: {
            uint16_t pid = 0;
            uint8_t show = 1;
            bs.read(pid);
            bs.read(show);
            ev.type = SampEvent::Type::NameTagShow;
            ev.a = pid;
            ev.b = show ? 1 : 0;
            push(ev);
            break;
        }
        case kRpcSendDeathMessage: {
            uint16_t killer = 0xFFFF, victim = 0xFFFF;
            uint8_t reason = 0;
            if (!bs.read(killer) || !bs.read(victim) || !bs.read(reason)) break;
            auto who = [this](int pid, uint32_t& color) -> std::string {
                if (pid == 0xFFFF) return "";
                if (pid == playerId_.load()) {
                    color = 0xFFFFFFFF;
                    return nickname_;
                }
                auto it = players_.find(pid);
                if (it != players_.end()) {
                    color = it->second.color;
                    if (!it->second.name.empty()) return it->second.name;
                }
                return "Pemain " + std::to_string(pid);
            };
            uint32_t kc = 0xFFFFFFFF, vc = 0xFFFFFFFF;
            std::string kn = who(killer, kc), vn = who(victim, vc);
            char cols[24];
            snprintf(cols, sizeof cols, "%08X\t%08X", kc, vc);
            ev.type = SampEvent::Type::DeathMessage;
            ev.a = killer == 0xFFFF ? -1 : killer;
            ev.b = victim;
            ev.style = reason;
            ev.text = kn + "\t" + vn + "\t" + cols;
            push(ev);
            break;
        }
        case kRpcScoresPings: {
            ev.type = SampEvent::Type::Scores;
            while (bs.unreadBits() >= 80) {
                uint16_t pid = 0;
                int32_t score = 0;
                uint32_t ping = 0;
                bs.read(pid);
                bs.read(score);
                bs.read(ping);
                ScoreRow r;
                r.id = pid;
                r.score = score;
                r.ping = ping;
                benyek::lua::playerScore(pid, score, static_cast<int>(ping));
                auto it = players_.find(pid);
                if (it != players_.end()) r.color = it->second.color;
                r.name = playerName(pid);
                ev.rows.push_back(std::move(r));
            }
            push(ev);
            break;
        }
        case kRpcTogglePlayerSpectating: {
            uint32_t on = 0;
            bs.read(on);
            bool was = spectating_;
            spectating_ = on != 0;
            specType_ = 0;
            specId_ = -1;
            specHavePos_ = false;
            {
                std::lock_guard<std::mutex> lock(mutex_);
                specCamValid_ = false;
            }
            specHoldUntil_ = nowMs() + 1500;
            if (spectating_ == was) break;
            ev.type = SampEvent::Type::Spectate;
            ev.a = spectating_ ? 1 : 0;
            push(ev);
            log(spectating_ ? "mode menonton" : "keluar mode menonton");
            if (!spectating_ && spawned_) {
                // Seperti client SA-MP: berhenti menonton = spawn ulang.
                rak_.sendRpc(kRpcSpawn, BitStream(), kReliable, kChannelSyncRpc);
                SampEvent sp;
                sp.type = SampEvent::Type::Spawn;
                push(sp);
            }
            break;
        }
        case kRpcPlayerSpectatePlayer:
        case kRpcPlayerSpectateVehicle: {
            uint16_t target = 0;
            uint8_t mode = 0;
            bs.read(target);
            bs.read(mode);
            if (!spectating_) {
                spectating_ = true;
                ev.type = SampEvent::Type::Spectate;
                ev.a = 1;
                push(ev);
            }
            specType_ = id == kRpcPlayerSpectatePlayer ? 1 : 2;
            specId_ = target;
            // Server mengirim mode kamera GTA (seperti client PC memakainya
            // langsung): pemain 4 normal, kendaraan 3 normal, 15 tetap, 14
            // samping. Nilai Pawn 1-3 (server tidak standar) diubah ke situ.
            if (specType_ == 1) {
                specMode_ = mode == 1 ? 4 : mode == 2 ? 15 : mode == 3 ? 14 : mode;
            } else {
                specMode_ = mode == 1 ? 3 : mode == 2 ? 15 : mode;
            }
            if (specMode_ == 0) specMode_ = specType_ == 1 ? 4 : 3;
            specHavePos_ = false;
            {
                // Posisi kamera yang lama (target sebelumnya / posisi sebelum menonton) jangan
                // dikirim: server memilih pemain yang dikirim ke kita dari posisi itu.
                std::lock_guard<std::mutex> lock(mutex_);
                specCamValid_ = false;
            }
            specHoldUntil_ = nowMs() + 1500;
            log("menonton " + std::string(specType_ == 1 ? "pemain " + playerName(target) : "kendaraan") + " (" +
                std::to_string(target) + "), mode kamera " + std::to_string(specMode_));
            {
                SampEvent sw;
                sw.type = SampEvent::Type::SpecSwitch;
                sw.a = specType_;
                sw.id = target;
                sw.b = specMode_;
                push(sw);
            }
            break;
        }
        case kRpcEnterVehicle: {
            // pemain lain mulai naik (animasi buka pintu & duduk), seperti client SA-MP
            uint16_t pid = 0, vid = 0;
            uint8_t passenger = 0;
            if (!bs.read(pid) || !bs.read(vid)) break;
            bs.read(passenger);
            if (pid == playerId_) break;
            ev.type = SampEvent::Type::RemoteEnterCar;
            ev.a = pid;
            ev.b = vid;
            ev.style = passenger ? 1 : 0;
            push(ev);
            break;
        }
        case kRpcExitVehicle: {
            uint16_t pid = 0, vid = 0;
            if (!bs.read(pid) || !bs.read(vid)) break;
            if (pid == playerId_) break;
            ev.type = SampEvent::Type::RemoteExitCar;
            ev.a = pid;
            ev.b = vid;
            push(ev);
            break;
        }
        case kRpcSetCheckpoint: {
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.value);
            ev.type = SampEvent::Type::Checkpoint;
            ev.a = 1;
            push(ev);
            break;
        }
        case kRpcDisableCheckpoint:
            ev.type = SampEvent::Type::Checkpoint;
            ev.a = 0;
            push(ev);
            break;
        case kRpcSetRaceCheckpoint: {
            uint8_t type = 0;
            bs.read(type);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.target.x);
            bs.read(ev.target.y);
            bs.read(ev.target.z);
            bs.read(ev.value);
            ev.type = SampEvent::Type::RaceCheckpoint;
            ev.a = 1;
            ev.style = type;
            push(ev);
            break;
        }
        case kRpcDisableRaceCheckpoint:
            ev.type = SampEvent::Type::RaceCheckpoint;
            ev.a = 0;
            push(ev);
            break;
        case kRpcCreatePickup: {
            int32_t pid = 0, model = 0, type = 0;
            bs.read(pid);
            bs.read(model);
            model = mapModel(model);
            bs.read(type);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.type = SampEvent::Type::PickupCreate;
            ev.a = pid;
            ev.b = model;
            ev.style = type;
            push(ev);
            break;
        }
        case kRpcDestroyPickup: {
            int32_t pid = 0;
            bs.read(pid);
            ev.type = SampEvent::Type::PickupDestroy;
            ev.a = pid;
            push(ev);
            break;
        }
        case kRpcShowTextLabel: {
            uint16_t lid = 0, attachPlayer = 0xFFFF, attachVehicle = 0xFFFF;
            uint8_t los = 0;
            bs.read(lid);
            bs.read(ev.color);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.value);
            bs.read(los);
            bs.read(attachPlayer);
            bs.read(attachVehicle);
            readCompressedString(bs, ev.text);
            ev.type = SampEvent::Type::LabelShow;
            ev.a = lid;
            ev.b = los;
            ev.id = attachPlayer;
            ev.style = attachVehicle;
            push(ev);
            break;
        }
        case kRpcHideTextLabel: {
            uint16_t lid = 0;
            bs.read(lid);
            ev.type = SampEvent::Type::LabelHide;
            ev.a = lid;
            push(ev);
            break;
        }
        case kRpcSetMapIcon: {
            uint8_t iid = 0, type = 0, style = 0;
            bs.read(iid);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(type);
            bs.read(ev.color);
            bs.read(style);
            ev.type = SampEvent::Type::MapIcon;
            ev.a = iid;
            ev.b = type;
            ev.style = style;
            push(ev);
            break;
        }
        case kRpcRemoveMapIcon: {
            uint8_t iid = 0;
            bs.read(iid);
            ev.type = SampEvent::Type::MapIconRemove;
            ev.a = iid;
            push(ev);
            break;
        }
        case kRpcShowActor: {
            uint16_t aid = 0;
            uint32_t skin = 0;
            uint8_t inv = 1;
            bs.read(aid);
            bs.read(skin);
            if (dl_) {
                uint32_t customSkin = 0;
                bs.read(customSkin);
                skin = dlSkin(skin, customSkin);
            }
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.angle);
            bs.read(ev.value);
            bs.read(inv);
            ev.type = SampEvent::Type::ActorShow;
            ev.a = kActorBase + aid;
            ev.b = static_cast<int>(skin);
            push(ev);
            break;
        }
        case kRpcHideActor: {
            uint16_t aid = 0;
            bs.read(aid);
            ev.type = SampEvent::Type::ActorHide;
            ev.a = kActorBase + aid;
            push(ev);
            break;
        }
        case kRpcApplyActorAnimation: {
            uint16_t aid = 0;
            uint8_t len = 0;
            bs.read(aid);
            bs.read(len);
            ev.title.resize(len);
            if (len && !bs.readBytes(&ev.title[0], len)) break;
            len = 0;
            bs.read(len);
            ev.text.resize(len);
            if (len && !bs.readBytes(&ev.text[0], len)) break;
            bs.read(ev.value);
            bool loop = false, lockX = false, lockY = false, freeze = false;
            bs.readBit(loop);
            bs.readBit(lockX);
            bs.readBit(lockY);
            bs.readBit(freeze);
            uint32_t time = 0;
            bs.read(time);
            ev.a = kActorBase + aid;
            ev.b = (loop ? 1 : 0) | (lockX ? 2 : 0) | (lockY ? 4 : 0) | (freeze ? 8 : 0);
            ev.style = static_cast<int>(time);
            ev.type = SampEvent::Type::Animation;
            push(ev);
            break;
        }
        case kRpcClearActorAnimations: {
            uint16_t aid = 0;
            bs.read(aid);
            ev.a = kActorBase + aid;
            ev.type = SampEvent::Type::AnimationClear;
            push(ev);
            break;
        }
        case kRpcSetActorFacingAngle: {
            uint16_t aid = 0;
            bs.read(aid);
            bs.read(ev.angle);
            ev.a = kActorBase + aid;
            ev.type = SampEvent::Type::ActorAngle;
            push(ev);
            break;
        }
        case kRpcSetActorPos: {
            uint16_t aid = 0;
            bs.read(aid);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.a = kActorBase + aid;
            ev.type = SampEvent::Type::ActorPos;
            push(ev);
            break;
        }
        case kRpcSetActorHealth: {
            uint16_t aid = 0;
            bs.read(aid);
            bs.read(ev.value);
            ev.a = kActorBase + aid;
            ev.type = SampEvent::Type::ActorHealth;
            push(ev);
            break;
        }
        case kRpcWorldPlayerDeath: {
            uint16_t pid = 0;
            bs.read(pid);
            if (pid == playerId_) break;
            ev.type = SampEvent::Type::RemoteDeath;
            ev.a = pid;
            push(ev);
            break;
        }
        case kRpcForceClassSelection:
            ev.type = SampEvent::Type::ForceClass;
            push(ev);
            break;
        case kRpcCreateExplosion: {
            uint32_t type = 0;
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(type);
            bs.read(ev.value);
            ev.a = static_cast<int>(type);
            ev.type = SampEvent::Type::Explosion;
            push(ev);
            break;
        }
        case kRpcSetPlayerDrunkLevel: {
            int32_t level = 0;
            bs.read(level);
            ev.a = level;
            ev.type = SampEvent::Type::Drunk;
            push(ev);
            break;
        }
        case kRpcSetPlayerWantedLevel: {
            uint8_t level = 0;
            bs.read(level);
            ev.a = level;
            ev.type = SampEvent::Type::Wanted;
            push(ev);
            break;
        }
        case kRpcSetPlayerVelocity:
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.type = SampEvent::Type::Velocity;
            push(ev);
            break;
        case kRpcSetVehicleVelocity: {
            uint8_t turn = 0;
            bs.read(turn);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.a = turn;
            ev.type = SampEvent::Type::CarVelocity;
            push(ev);
            break;
        }
        case kRpcSetPlayerSpecialAction: {
            uint8_t action = 0;
            bs.read(action);
            ev.a = action;
            ev.type = SampEvent::Type::SpecialAction;
            push(ev);
            break;
        }
        case kRpcSetPlayerFightingStyle: {
            uint16_t pid = 0;
            uint8_t style = 4;
            bs.read(pid);
            bs.read(style);
            ev.a = pid == playerId_ ? -1 : pid;
            ev.b = style;
            ev.type = SampEvent::Type::FightStyle;
            push(ev);
            break;
        }
        case kRpcSetPlayerSkillLevel: {
            uint16_t pid = 0, level = 0;
            uint32_t skill = 0;
            bs.read(pid);
            bs.read(skill);
            bs.read(level);
            ev.a = pid == playerId_ ? -1 : pid;
            ev.b = static_cast<int>(skill);
            ev.id = level;
            ev.type = SampEvent::Type::Skill;
            push(ev);
            break;
        }
        case kRpcSetPlayerAmmo: {
            uint8_t weapon = 0;
            uint16_t ammo = 0;
            bs.read(weapon);
            bs.read(ammo);
            log("RPC SetPlayerAmmo " + std::to_string(weapon) + " peluru " + std::to_string(ammo));
            ev.a = weapon;
            ev.b = ammo;
            ev.type = SampEvent::Type::Ammo;
            push(ev);
            break;
        }
        case kRpcSetPlayerGravity:
            bs.read(ev.value);
            ev.type = SampEvent::Type::Gravity;
            push(ev);
            break;
        case kRpcSetPlayerPosFindZ:
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            ev.type = SampEvent::Type::PosFindZ;
            push(ev);
            break;
        case kRpcSetWorldTime: {
            uint8_t hour = 12;
            bs.read(hour);
            ev.type = SampEvent::Type::SetTime;
            ev.a = hour;
            ev.b = 0;
            push(ev);
            break;
        }
        case kRpcToggleWidescreen: {
            uint8_t on = 0;
            bs.read(on);
            ev.a = on ? 1 : 0;
            ev.type = SampEvent::Type::Widescreen;
            push(ev);
            break;
        }
        case kRpcSetWorldBounds:
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.target.x);
            ev.type = SampEvent::Type::WorldBounds;
            push(ev);
            break;
        case kRpcGameModeRestart:
            ev.type = SampEvent::Type::GameRestart;
            push(ev);
            break;
        case kRpcSetPlayerTeam: {
            uint16_t pid = 0;
            uint8_t team = 255;
            bs.read(pid);
            bs.read(team);
            ev.a = pid;
            ev.b = team;
            ev.type = SampEvent::Type::TeamSet;
            push(ev);
            break;
        }
        case kRpcAttachObjectToPlayer: {
            uint16_t oid = 0, pid = 0;
            bs.read(oid);
            bs.read(pid);
            bs.read(ev.pos.x);
            bs.read(ev.pos.y);
            bs.read(ev.pos.z);
            bs.read(ev.rot.x);
            bs.read(ev.rot.y);
            bs.read(ev.rot.z);
            ev.a = oid;
            ev.b = pid == playerId_ ? -1 : pid;
            ev.type = SampEvent::Type::ObjectAttachPlayer;
            push(ev);
            break;
        }
        case kRpcInitMenu: {
            // Disusun langsung jadi JSON untuk UI (judul & isi teks tetap 32 byte).
            auto fixed = [&bs](std::string& out) {
                char b[33] = {};
                if (!bs.readBytes(b, 32)) return false;
                out.assign(b, strnlen(b, 32));
                return true;
            };
            uint8_t mid = 0;
            uint32_t twoCols = 0, enabled = 1;
            std::string title;
            float x = 0, y = 0, w1 = 0, w2 = 0;
            bs.read(mid);
            bs.read(twoCols);
            if (!fixed(title)) break;
            bs.read(x);
            bs.read(y);
            bs.read(w1);
            if (twoCols) bs.read(w2);
            bs.read(enabled);
            uint32_t rows[12] = {};
            for (auto& r : rows) bs.read(r);
            std::vector<std::string> head(2), items[2];
            for (int c = 0; c < (twoCols ? 2 : 1); ++c) {
                if (!fixed(head[c])) break;
                uint8_t n = 0;
                bs.read(n);
                for (int k = 0; k < n && k < 12; ++k) {
                    std::string it;
                    if (!fixed(it)) break;
                    items[c].push_back(it);
                }
            }
            // Teks mentah Windows-1252 dikirim sebagai daftar, di-escape di jembatan.
            ev.type = SampEvent::Type::MenuInit;
            ev.a = mid;
            ev.b = twoCols ? 2 : 1;
            ev.title = title;
            ev.pos = {x, y, 0};
            ev.target = {w1, w2, 0};
            ev.id = enabled ? 1 : 0;
            for (int k = 0; k < 12; ++k) ev.ints.push_back(rows[k] ? 1 : 0);
            ev.button1 = head[0];
            ev.button2 = head[1];
            // kolom: baris dipisah \n, kolom dipisah \t (teks SA-MP tidak memakai keduanya)
            std::string all;
            size_t n = std::max(items[0].size(), items[1].size());
            for (size_t k = 0; k < n; ++k) {
                if (k) all += '\n';
                all += k < items[0].size() ? items[0][k] : "";
                all += '\t';
                all += k < items[1].size() ? items[1][k] : "";
            }
            ev.text = all;
            push(ev);
            break;
        }
        case kRpcShowMenu:
        case kRpcHideMenu: {
            uint8_t mid = 0;
            bs.read(mid);
            ev.a = mid;
            ev.type = id == kRpcShowMenu ? SampEvent::Type::MenuShow : SampEvent::Type::MenuHide;
            push(ev);
            break;
        }
        case kRpcEditObject: {
            bool playerObj = false;
            uint16_t oid = 0;
            bs.readBit(playerObj);
            bs.read(oid);
            ev.a = oid;
            ev.b = playerObj ? 1 : 0;
            ev.type = SampEvent::Type::EditObject;
            push(ev);
            break;
        }
        case kRpcEditAttachedObject: {
            uint32_t index = 0;
            bs.read(index);
            ev.a = static_cast<int>(index);
            ev.type = SampEvent::Type::EditAttached;
            push(ev);
            break;
        }
        case kRpcSelectObject:
            ev.type = SampEvent::Type::SelectObject;
            push(ev);
            break;
        case kRpcCancelEdit:
            ev.type = SampEvent::Type::CancelEdit;
            push(ev);
            break;
        case kRpcSetVehicleNumberPlate: {
            uint16_t vid = 0;
            bs.read(vid);
            bs.readStr8(ev.text);
            ev.a = vid;
            ev.type = SampEvent::Type::VehiclePlate;
            push(ev);
            break;
        }
        case kRpcSetVehicleDamageStatus: {
            uint16_t vid = 0;
            uint32_t panels = 0, doors = 0;
            uint8_t lights = 0, tyres = 0;
            bs.read(vid);
            bs.read(panels);
            bs.read(doors);
            bs.read(lights);
            bs.read(tyres);
            ev.a = vid;
            ev.id = static_cast<int>(panels);
            ev.style = static_cast<int>(doors);
            ev.b = lights;
            ev.color = tyres;
            ev.type = SampEvent::Type::VehicleDamage;
            push(ev);
            break;
        }
        case kRpcRemoveVehicleComponent: {
            uint16_t vid = 0, comp = 0;
            bs.read(vid);
            bs.read(comp);
            ev.a = vid;
            ev.b = comp;
            ev.id = 0;
            ev.type = SampEvent::Type::VehicleComponent;
            push(ev);
            break;
        }
        case kRpcScmEvent: {
            uint16_t pid = 0;
            uint32_t type = 0, vid = 0, a1 = 0, a2 = 0;
            bs.read(pid);
            bs.read(type);
            bs.read(vid);
            bs.read(a1);
            bs.read(a2);
            ev.a = static_cast<int>(vid);
            if (type == 1) {  // paintjob
                ev.type = SampEvent::Type::VehiclePaintjob;
                ev.b = static_cast<int>(a1);
            } else if (type == 2) {  // komponen
                ev.type = SampEvent::Type::VehicleComponent;
                ev.b = static_cast<int>(a1);
                ev.id = 1;
            } else if (type == 3) {  // warna
                ev.type = SampEvent::Type::VehicleColour;
                ev.b = static_cast<int>(a1);
                ev.id = static_cast<int>(a2);
            } else {
                break;
            }
            push(ev);
            break;
        }
        case kRpcAttachTrailer:
        case kRpcDetachTrailer: {
            uint16_t trailer = 0, cab = 0xFFFF;
            if (id == kRpcAttachTrailer) {
                bs.read(trailer);
                bs.read(cab);
            } else {
                bs.read(cab);  // DetachTrailer: id kendaraan kepala
                trailer = 0xFFFF;
            }
            ev.a = trailer == 0xFFFF ? -1 : trailer;
            ev.b = cab == 0xFFFF ? -1 : cab;
            ev.id = id == kRpcAttachTrailer ? 1 : 0;
            ev.type = SampEvent::Type::Trailer;
            push(ev);
            break;
        }
        case 103: {
            // Cek client (SendClientCheck): u8 jenis, u32 alamat, u16 geser, u16 jumlah.
            // Jenis 0x48 dipakai server untuk memastikan client menjawab (client PC membalas lama
            // komputernya menyala); dijawab seperti itu. Jenis lain menanyakan isi memori gta_sa.exe
            // PC yang tidak ada di sini, jadi tidak dijawab (jawaban asal malah dianggap cheat).
            uint8_t type = 0;
            uint32_t addr = 0;
            uint16_t off = 0, cnt = 0;
            bs.read(type);
            bs.read(addr);
            bs.read(off);
            bs.read(cnt);
            static int logs = 0;
            if (type == 0x48) {
                const uint32_t up = static_cast<uint32_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
                    std::chrono::steady_clock::now().time_since_epoch()).count());
                BitStream out;
                out.write<uint8_t>(type);
                out.write<uint32_t>(up);
                out.write<uint8_t>(0);
                rak_.sendRpc(103, out, kReliable, kChannelSyncRpc);
                if (logs < 6) { ++logs; log("cek client jenis 0x48 dijawab"); }
            } else if (logs < 6) {
                ++logs;
                char b[96];
                snprintf(b, sizeof b, "cek client jenis 0x%02X (alamat 0x%X, %u byte) tidak dijawab", type, addr, cnt);
                log(b);
            }
            break;
        }
        default: {
            // RPC yang belum ditangani: catat sekali per nomor (untuk diagnosa, mis. cek client 103)
            static bool seen[256] = {};
            if (id >= 0 && id < 256 && !seen[id]) {
                seen[id] = true;
                log("RPC " + std::to_string(id) + " belum ditangani");
            }
            break;
        }
    }
}

std::string SampClient::playerName(int id) const {
    auto it = players_.find(id);
    if (it != players_.end() && !it->second.name.empty()) return it->second.name;
    return "Pemain " + std::to_string(id);
}

void SampClient::onRemoteSync(uint8_t id, BitStream& bs) {
    uint16_t pid = 0, vid = 0, u16 = 0;
    uint8_t seat = 0;
    Vec3 pos;
    float qw = 1, qx = 0, qy = 0, qz = 0;
    bool haveRot = false;
    uint8_t ha = 0xFF;  // nyawa (4 bit atas) & armor (4 bit bawah), 15 = 100
    bool haveHa = false;
    int directHp = -1, directAr = -1;  // penumpang: nyawa & armor dikirim utuh (0..255)
    int footWeapon = -1;
    bool passDriveBy = false;
    int footSpecial = 0;
    int carSpecial = 0;   // sopir: bit 0 sirene, bit 1 roda pendarat
    int footSurf = -1;    // jalan kaki: kendaraan yang dipijak
    Vec3 footSurfOff;
    int carTrailer = -1;  // sopir: trailer yang ditarik
    float syncCarHp = -1;  // sopir: darah kendaraan (-1 tidak ada)
    int keysOut = 0;
    uint16_t lrRaw = 0, udRaw = 0;  // analog -128..128 sebagai uint16
    Vec3 vel;
    // vektor terkompresi: besar (float) lalu 3 komponen -1..1 sebagai uint16
    auto readVec = [&bs](Vec3& v) {
        float mag = 0;
        if (!bs.read(mag)) return false;
        if (mag == 0.0f) return true;
        uint16_t cx = 0, cy = 0, cz = 0;
        if (!bs.read(cx) || !bs.read(cy) || !bs.read(cz)) return false;
        v.x = (cx / 32767.5f - 1.0f) * mag;
        v.y = (cy / 32767.5f - 1.0f) * mag;
        v.z = (cz / 32767.5f - 1.0f) * mag;
        return true;
    };
    bs.read(pid);
    if (id == kIdPlayerSync) {
        bool has = false;
        bs.readBit(has);
        if (has) bs.read(lrRaw);
        bs.readBit(has);
        if (has) bs.read(udRaw);
        uint16_t footKeys = 0;
        bs.read(footKeys);
        keysOut = footKeys;
        if (!bs.read(pos.x) || !bs.read(pos.y) || !bs.read(pos.z)) return;
        haveRot = readNormQuat(bs, qw, qx, qy, qz);
        haveHa = haveRot && bs.read(ha);
        uint8_t wb = 0, special = 0;
        if (haveHa && bs.read(wb)) {
            footWeapon = wb & 0x3F;
            if (bs.read(special)) footSpecial = special;
            if (!readVec(vel)) {
                vel = Vec3{};
            } else {
                bool hasSurf = false;
                uint16_t sid = 0;
                Vec3 so;
                if (bs.readBit(hasSurf) && hasSurf && bs.read(sid) && bs.read(so.x) && bs.read(so.y) && bs.read(so.z) &&
                    sid > 0 && sid < 2000 && std::isfinite(so.x) && std::isfinite(so.y) && std::isfinite(so.z) &&
                    std::fabs(so.x) < 50 && std::fabs(so.y) < 50 && std::fabs(so.z) < 50) {
                    footSurf = sid;
                    footSurfOff = so;
                }
            }
        }
    } else if (id == kIdVehicleSync) {
        uint16_t carKeys = 0;
        bs.read(vid);
        bs.read(lrRaw);
        bs.read(udRaw);
        bs.read(carKeys);
        keysOut = carKeys;
        haveRot = readNormQuat(bs, qw, qx, qy, qz);
        if (!bs.read(pos.x) || !bs.read(pos.y) || !bs.read(pos.z)) return;
        // kecepatan (vektor terkompresi), darah kendaraan (uint16), lalu nyawa/armor
        uint16_t carHp = 0;
        bool ok = readVec(vel);
        if (!ok) vel = Vec3{};
        haveHa = ok && bs.read(carHp) && bs.read(ha);
        if (haveHa) syncCarHp = static_cast<float>(carHp);
        // senjata, sirene, roda pendarat, laju kereta, trailer (seperti client SA-MP)
        uint8_t carWeapon = 0;
        bool bit = false;
        if (haveHa && bs.read(carWeapon) && bs.readBit(bit)) {
            carSpecial = bit ? 1 : 0;
            if (bs.readBit(bit) && bit) carSpecial |= 2;
            bool more = bs.readBit(bit);
            if (more && bit) {
                float trainSpeed = 0;
                more = bs.read(trainSpeed);
            }
            if (more && bs.readBit(bit)) {
                uint16_t tr = 0;
                if (!bit) carTrailer = 0;
                else if (bs.read(tr)) carTrailer = tr < 2000 ? tr : 0;
            }
        }
    } else {  // penumpang: PASSENGER_SYNC_DATA utuh
        // kursi|drive-by (byte), senjata (byte), nyawa (byte), armor (byte), lr, ud, tombol, posisi
        uint8_t hp = 0, ar = 0;
        uint16_t passKeys = 0;
        bs.read(vid);
        bs.read(u16);
        seat = static_cast<uint8_t>(u16 & 0x3F);
        // bit 6 = drive-by, bit 7 = diborgol (open.mp VehiclePassengerSyncPacket: SeatID:6, DriveBy:1,
        // Cuffed:1). Dulu bit 7 dibaca sebagai drive-by: DB pemain PC tidak pernah terbaca.
        passDriveBy = (u16 & 0x40) != 0;
        footWeapon = (u16 >> 8) & 0x3F;  // senjata di tangan penumpang (drive-by)
        if (bs.read(hp) && bs.read(ar)) {
            directHp = hp;
            directAr = ar;
        }
        bs.read(lrRaw);
        bs.read(udRaw);
        bs.read(passKeys);
        keysOut = passKeys;
        if (!bs.read(pos.x) || !bs.read(pos.y) || !bs.read(pos.z)) return;
    }
    if (!std::isfinite(pos.x) || !std::isfinite(pos.y) || !std::isfinite(pos.z)) return;
    {
        SampEvent rs;
        rs.weapon = footWeapon;
        rs.driveBy = passDriveBy;
        rs.special = id == kIdVehicleSync ? carSpecial : footSpecial;
        rs.trailer = carTrailer;
        rs.carHp = id == kIdVehicleSync ? syncCarHp : -1.0f;
        rs.surf = footSurf;
        rs.surfOff = footSurfOff;
        rs.type = SampEvent::Type::RemoteSync;
        rs.a = pid;
        rs.b = id == kIdPlayerSync ? 0 : 1;
        rs.id = vid;
        rs.style = seat;  // 0 sopir, 1..3 penumpang
        rs.pos = pos;
        rs.angle = haveRot ? headingFromQuat(qw, qz) : -1.0f;
        rs.haveQuat = haveRot;
        rs.keys = keysOut;
        rs.lr = static_cast<int16_t>(lrRaw);
        rs.ud = static_cast<int16_t>(udRaw);
        rs.quat[0] = qw; rs.quat[1] = qx; rs.quat[2] = qy; rs.quat[3] = qz;
        if (std::isfinite(vel.x) && std::isfinite(vel.y) && std::isfinite(vel.z)) rs.vel = vel;
        auto pct = [](int n) { return n >= 15 ? 100 : n * 7; };
        if (haveHa) {
            rs.value = static_cast<float>(pct(ha >> 4));
            rs.color = static_cast<uint32_t>(pct(ha & 0x0F));
        } else if (directHp >= 0) {
            rs.value = static_cast<float>(std::min(directHp, 100));
            rs.color = static_cast<uint32_t>(std::min(directAr, 100));
        } else {
            rs.value = -1.0f;
            rs.color = 0;
        }
        push(rs);
    }
    if (!spectating_ || specType_ == 0) return;
    bool match = specType_ == 1 ? pid == specId_ : (id != kIdPlayerSync && vid == specId_);
    if (!match) return;
    specPos_ = pos;
    specHavePos_ = true;
    int64_t now = nowMs();
    if (now - lastSpecEvent_ < 50) return;
    lastSpecEvent_ = now;
    SampEvent ev;
    ev.type = SampEvent::Type::SpecTarget;
    ev.pos = pos;
    ev.a = specType_;  // 1 pemain, 2 kendaraan
    ev.id = specId_;
    ev.b = specMode_;
    ev.angle = haveRot ? headingFromQuat(qw, qz) : -1.0f;
    push(ev);
}

void SampClient::setSpectatorCamera(const Vec3& pos, bool valid) {
    std::lock_guard<std::mutex> lock(mutex_);
    specCam_ = pos;
    specCamValid_ = valid && std::isfinite(pos.x) && std::isfinite(pos.y) && std::isfinite(pos.z);
}

void SampClient::clickMap(const Vec3& pos) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, pos] {
        BitStream bs;
        bs.write(pos.x);
        bs.write(pos.y);
        bs.write(pos.z);
        rak_.sendRpc(kRpcClickMap, bs, kReliableOrdered, kChannelSyncRpc);
        log("tanda peta dikirim");
    });
}

void SampClient::updateCar(const CarState& s) {
    std::lock_guard<std::mutex> lock(mutex_);
    car_ = s;
    carDirty_ = true;
}

void SampClient::enterVehicle(uint16_t vehicleId, bool passenger) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, vehicleId, passenger] {
        BitStream bs;
        bs.write<uint16_t>(vehicleId);
        bs.write<uint8_t>(passenger ? 1 : 0);
        rak_.sendRpc(kRpcEnterVehicle, bs, kReliableOrdered, kChannelSyncRpc);
        carMode_ = passenger ? 2 : 1;
        lastCarSync_ = 0;
        log(std::string("naik kendaraan ") + std::to_string(vehicleId) + (passenger ? " (penumpang)" : " (sopir)"));
    });
}

void SampClient::exitVehicle(uint16_t vehicleId) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, vehicleId] {
        BitStream bs;
        bs.write<uint16_t>(vehicleId);
        rak_.sendRpc(kRpcExitVehicle, bs, kReliableOrdered, kChannelSyncRpc);
        carMode_ = 0;
        lastFootSync_ = 0;
        log("turun dari kendaraan " + std::to_string(vehicleId));
    });
}

// iOS: dimasukkan / dikeluarkan server (PutPlayerInVehicle / RemovePlayerFromVehicle): ganti jenis
// sinkron tanpa mengirim RPC naik/turun. seat < 0 = kembali jalan kaki.
void SampClient::setInVehicle(uint16_t vehicleId, int seat) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, vehicleId, seat] {
        carMode_ = seat < 0 ? 0 : (seat == 0 ? 1 : 2);
        lastCarSync_ = 0;
        if (seat >= 0) log(std::string("di kendaraan ") + std::to_string(vehicleId) + " kursi " + std::to_string(seat));
    });
}

void SampClient::sendDriverSync() {
    int64_t now = nowMs();
    CarState s;
    bool dirty;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        s = car_;
        dirty = carDirty_;
        carDirty_ = false;
    }
    uint8_t extra = 0;
    if (now < pressUntil_) {
        s.keys |= pressKeys_;
        extra = pressExtra_;
    }
    // H di kendaraan = klakson = KEY_CROUCH (client PC); KEY_CTRL_BACK hanya ada saat jalan kaki
    if (extra == 3) {
        s.keys |= 2;
        extra = 0;
    }
    uint32_t keyState = s.keys | (uint32_t(extra) << 16);
    bool keyChanged = keyState != lastSentKeys_;
    int64_t interval = dirty ? inCarRate_ : 500;
    if (!keyChanged && now - lastCarSync_ < interval) return;
    lastCarSync_ = now;
    lastSentKeys_ = keyState;
    BitStream bs;
    bs.write<uint8_t>(kIdVehicleSync);
    bs.write<uint16_t>(s.vehicleId);
    bs.write<uint16_t>(s.leftRight);
    bs.write<uint16_t>(s.upDown);
    bs.write<uint16_t>(s.keys);
    bs.write(s.quat[0]);
    bs.write(s.quat[1]);
    bs.write(s.quat[2]);
    bs.write(s.quat[3]);
    bs.write(s.pos.x);
    bs.write(s.pos.y);
    bs.write(s.pos.z);
    bs.write(s.velocity.x);
    bs.write(s.velocity.y);
    bs.write(s.velocity.z);
    bs.write(s.carHealth);
    bs.write<uint8_t>(s.health);
    bs.write<uint8_t>(s.armour);
    bs.write<uint8_t>(static_cast<uint8_t>((s.weapon & 0x3F) | (extra << 6)));  // senjata + tombol tambahan
    bs.write<uint8_t>(0);   // sirene
    bs.write<uint8_t>(0);   // roda pesawat
    bs.write<uint16_t>(s.trailer);  // kendaraan yang ditarik (0 = tidak ada; server melepasnya)
    bs.write<uint32_t>(0);  // sudut hydra / laju kereta
    rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
    if (s.trailer != 0 && s.trailerSync) {
        // TRAILER_SYNC seperti client PC: posisi kendaraan yang ditarik, untuk server & pemain lain
        BitStream ts;
        ts.write<uint8_t>(kIdTrailerSync);
        ts.write<uint16_t>(s.trailer);
        ts.write(s.trailerPos.x);
        ts.write(s.trailerPos.y);
        ts.write(s.trailerPos.z);
        for (float q : s.trailerQuat) ts.write(q);
        ts.write(s.trailerVel.x);
        ts.write(s.trailerVel.y);
        ts.write(s.trailerVel.z);
        ts.write(s.trailerTurn.x);
        ts.write(s.trailerTurn.y);
        ts.write(s.trailerTurn.z);
        rak_.send(ts, kUnreliableSequenced, kChannelSyncPacket);
    }
}

void SampClient::sendPassengerSync() {
    int64_t now = nowMs();
    CarState s;
    bool dirty;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        s = car_;
        dirty = carDirty_;
        carDirty_ = false;
    }
    uint8_t extra = 0;
    if (now < pressUntil_) {
        s.keys |= pressKeys_;
        extra = pressExtra_;
    }
    // H di kendaraan = KEY_CROUCH (client PC); dipakai server untuk drive-by penumpang
    if (extra == 3) {
        s.keys |= 2;
        extra = 0;
    }
    uint32_t keyState = s.keys | (uint32_t(extra) << 16) | (uint32_t(s.weapon) << 20) | (s.driveBy ? 1u << 28 : 0u);
    bool keyChanged = keyState != lastSentKeys_;
    int64_t interval = dirty ? onFootRate_ : 500;
    if (!keyChanged && now - lastCarSync_ < interval) return;
    lastCarSync_ = now;
    lastSentKeys_ = keyState;
    BitStream bs;
    bs.write<uint8_t>(kIdPassengerSync);
    bs.write<uint16_t>(s.vehicleId);
    // PASSENGER_SYNC_DATA: byte 1 = kursi (7 bit) | drive-by (1 bit), byte 2 = senjata (6 bit) |
    // tombol tambahan (2 bit). Dulu senjata selalu 0: server mengira penumpang tidak bersenjata.
    // kursi 6 bit, bit 6 = drive-by, bit 7 = diborgol (open.mp VehiclePassengerSyncPacket / client
    // SA-MP 0.3.7). Dulu drive-by dikirim di bit 7: di client PC ped kita tampil DIBORGOL (tangan
    // terangkat ke belakang kepala) dan tidak drive-by (laporan & foto PC 22-12).
    bs.write<uint8_t>(static_cast<uint8_t>((s.seat & 0x3F) | (s.driveBy ? 0x40 : 0)));
    bs.write<uint8_t>(static_cast<uint8_t>((s.weapon & 0x3F) | ((extra & 3) << 6)));
    bs.write<uint8_t>(s.health);
    bs.write<uint8_t>(s.armour);
    bs.write<uint16_t>(s.leftRight);
    bs.write<uint16_t>(s.upDown);
    bs.write<uint16_t>(s.keys);
    bs.write(s.pos.x);
    bs.write(s.pos.y);
    bs.write(s.pos.z);
    rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
}

void SampClient::pickUpPickup(int id) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, id] {
        BitStream bs;
        bs.write<int32_t>(id);
        rak_.sendRpc(kRpcPickedUpPickup, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::clickTextDraw(int id) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, id] {
        BitStream bs;
        bs.write<uint16_t>(static_cast<uint16_t>(id));
        rak_.sendRpc(kRpcSelectTextDraw, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::requestScores() {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this] { rak_.sendRpc(kRpcScoresPings, BitStream(), kReliable, kChannelSyncRpc); });
}

void SampClient::sendSpectatorSync() {
    int64_t now = nowMs();
    if (now - lastSpecSync_ < 100) return;
    lastSpecSync_ = now;
    Vec3 p = specPos_;
    bool camOk = false;
    if (now < specHoldUntil_ && !specHavePos_) return;  // baru ganti target: tunggu sinkron target dulu
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (specCamValid_ && now >= specHoldUntil_) {
            p = specCam_;
            camOk = true;
        }
    }
    if (!camOk && !specHavePos_) {
        // Menonton pemain/kendaraan: server sudah memindahkan posisi kita ke target dan
        // memunculkan target untuk kita. Jangan kirim posisi lama (target lalu keluar
        // jangkauan lagi dan kamera tidak pernah dapat posisinya); tunggu sinkron target.
        if (specType_ != 0) return;
        std::lock_guard<std::mutex> lock(mutex_);
        if (!footValid_) return;
        p = foot_.pos;
    }
    BitStream bs;
    bs.write<uint8_t>(kIdSpectatorSync);
    bs.write<uint16_t>(0);
    bs.write<uint16_t>(0);
    bs.write<uint16_t>(0);
    bs.write(p.x);
    bs.write(p.y);
    bs.write(p.z);
    rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
}

// Invisible (admin): server & pemain lain hanya menerima sinkron penonton (tanpa ped/kendaraan),
// jadi ped kita tidak tampil di layar mereka; posisinya tetap posisi kita (streaming & chat dekat).
void SampClient::sendInvisibleSync() {
    int64_t now = nowMs();
    if (now - lastInvisSync_ < 100) return;
    lastInvisSync_ = now;
    Vec3 p;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (carMode_ != 0) p = car_.pos;
        else if (footValid_) p = foot_.pos;
        else return;
        footDirty_ = false;
        carDirty_ = false;
    }
    if (!std::isfinite(p.x) || !std::isfinite(p.y) || !std::isfinite(p.z)) return;
    BitStream bs;
    bs.write<uint8_t>(kIdSpectatorSync);
    bs.write<uint16_t>(0);
    bs.write<uint16_t>(0);
    bs.write<uint16_t>(0);
    bs.write(p.x);
    bs.write(p.y);
    bs.write(p.z);
    rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
}

void SampClient::dialogResponse(int dialogId, bool button1, int listItem, const std::string& text) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, dialogId, button1, listItem, text] {
        BitStream bs;
        bs.write<int16_t>(static_cast<int16_t>(dialogId));
        bs.write<uint8_t>(button1 ? 1 : 0);
        bs.write<int16_t>(static_cast<int16_t>(listItem));
        bs.writeStr8(text);
        rak_.sendRpc(kRpcDialogResponse, bs, kReliableOrdered, kChannelSyncRpc);
        log("jawaban dialog " + std::to_string(dialogId) + " dikirim");
    });
}

void SampClient::sendChat(const std::string& text) {
    if (text.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, text] {
        BitStream bs;
        if (text[0] == '/') {
            bs.writeStr32(text);
            rak_.sendRpc(kRpcServerCommand, bs, kReliableOrdered, kChannelSyncRpc);
        } else {
            bs.writeStr8(text);
            rak_.sendRpc(kRpcChat, bs, kReliableOrdered, kChannelSyncRpc);
        }
    });
}

void SampClient::requestSpawn() {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this] { rak_.sendRpc(kRpcRequestSpawn, BitStream(), kReliableOrdered, kChannelSyncRpc); });
}

void SampClient::notifySpawned() {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this] { spawned_ = true; });
}

void SampClient::updateFoot(const FootState& s) {
    std::lock_guard<std::mutex> lock(mutex_);
    foot_ = s;
    footDirty_ = true;
    footValid_ = true;
}

void SampClient::pressKey(uint16_t keys, uint8_t extra, int holdMs) {
    if ((extra & 3) == 3) {
        // Tombol layar yang ditahan dikirim ulang tiap 150 ms: hanya tekan BARU yang dihitung. Dulu
        // tekan H sedikit lama terhitung 2x -> drive-by nyala lalu langsung mati lagi (laporan 22-12:
        // "di PC kita tidak terlihat DB").
        const int64_t t = nowMs();
        const int64_t prev = hLastMs_.exchange(t, std::memory_order_relaxed);
        if (t - prev > 300) hPresses_.fetch_add(1, std::memory_order_relaxed);
    }
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, keys, extra, holdMs] {
        pressKeys_ = keys;
        pressExtra_ = static_cast<uint8_t>(extra & 3);
        pressUntil_ = nowMs() + holdMs;
    });
}

void SampClient::sendFootSync() {
    int64_t now = nowMs();
    // kirim sesuai laju server; kalau diam, cukup tiap 500 ms supaya tetap hidup
    FootState s;
    bool dirty;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (!footValid_) return;
        s = foot_;
        dirty = footDirty_;
        footDirty_ = false;
    }
    uint8_t extra = 0;
    if (now < pressUntil_) {
        s.keys |= pressKeys_;
        extra = pressExtra_;
    }
    uint32_t keyState = s.keys | (uint32_t(extra) << 16);
    // perubahan tombol (tekan/lepas) dikirim segera supaya OnPlayerKeyStateChange jalan
    bool keyChanged = keyState != lastSentKeys_;
    int64_t interval = dirty ? onFootRate_ : 500;
    if (s.keys & 4) interval = std::min<int64_t>(interval, firingRate_);  // sedang menembak
    if (!keyChanged && now - lastFootSync_ < interval) return;
    lastFootSync_ = now;
    lastSentKeys_ = keyState;
    BitStream bs;
    bs.write<uint8_t>(kIdPlayerSync);
    bs.write<uint16_t>(s.leftRight);
    bs.write<uint16_t>(s.upDown);
    bs.write<uint16_t>(s.keys);
    bs.write(s.pos.x);
    bs.write(s.pos.y);
    bs.write(s.pos.z);
    bs.write(s.quat[0]);
    bs.write(s.quat[1]);
    bs.write(s.quat[2]);
    bs.write(s.quat[3]);
    bs.write<uint8_t>(s.health);
    bs.write<uint8_t>(s.armour);
    bs.write<uint8_t>(static_cast<uint8_t>((s.weapon & 0x3F) | (extra << 6)));
    bs.write<uint8_t>(s.specialAction);
    bs.write(s.velocity.x);
    bs.write(s.velocity.y);
    bs.write(s.velocity.z);
    bs.write(s.surfOffset.x);  // surfing offset
    bs.write(s.surfOffset.y);
    bs.write(s.surfOffset.z);
    bs.write<uint16_t>(s.surfId);  // surfing id
    bs.write<uint16_t>(s.animId);  // animasi (GetPlayerAnimationIndex)
    bs.write<uint16_t>(s.animFlags);
    rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
}

void SampClient::sendDeath(uint8_t reason, uint16_t killer) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, reason, killer] {
        BitStream bs;
        bs.write<uint8_t>(reason);
        bs.write<uint16_t>(killer);
        rak_.sendRpc(kRpcDeath, bs, kReliableOrdered, kChannelSyncRpc);
        spawned_ = false;
        carMode_ = 0;
        rpcWatch_.clear();
        rpcWatchUntil_ = std::chrono::steady_clock::now() + std::chrono::seconds(30);
        log("mati (sebab " + std::to_string(reason) + ", pembunuh " + std::to_string(killer) + ")");
    });
}

void SampClient::spawnNow() {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this] {
        rak_.sendRpc(kRpcSpawn, BitStream(), kReliable, kChannelSyncRpc);
        spawned_ = true;
        SampEvent ev;
        ev.type = SampEvent::Type::Spawn;
        push(ev);
        log("spawn ulang");
    });
}

void SampClient::requestClass(int classId) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, classId] {
        BitStream bs;
        bs.write<uint16_t>(static_cast<uint16_t>(classId));
        rak_.sendRpc(kRpcRequestClass, bs, kReliable, kChannelSyncRpc);
    });
}

void SampClient::updateStats(int32_t money, int32_t drunk) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (money != statMoney_ || drunk != statDrunk_) statsDirty_ = true;
    statMoney_ = money;
    statDrunk_ = drunk;
}

// Sinkron statistik (ID 205): uang & tingkat mabuk, seperti client PC (GetPlayerMoney).
void SampClient::sendStats() {
    int64_t now = nowMs();
    int32_t money, drunk;
    bool dirty;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        money = statMoney_;
        drunk = statDrunk_;
        dirty = statsDirty_;
        statsDirty_ = false;
    }
    if (!dirty && now - lastStats_ < 5000) return;
    if (now - lastStats_ < 1000) {
        if (dirty) {
            std::lock_guard<std::mutex> lock(mutex_);
            statsDirty_ = true;
        }
        return;
    }
    lastStats_ = now;
    BitStream bs;
    bs.write<uint8_t>(205);
    bs.write<int32_t>(money);
    bs.write<int32_t>(drunk);
    rak_.send(bs, kReliable, kChannelSyncPacket);
}

void SampClient::menuSelect(int row) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, row] {
        BitStream bs;
        bs.write<uint8_t>(static_cast<uint8_t>(row));
        rak_.sendRpc(kRpcMenuSelect, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::menuQuit() {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this] { rak_.sendRpc(kRpcMenuQuit, BitStream(), kReliableOrdered, kChannelSyncRpc); });
}

void SampClient::editObject(bool playerObject, int objectId, int response, const Vec3& pos, const Vec3& rot) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, playerObject, objectId, response, pos, rot] {
        BitStream bs;
        bs.writeBit(playerObject);
        bs.write<uint16_t>(static_cast<uint16_t>(objectId));
        bs.write<uint32_t>(static_cast<uint32_t>(response));
        bs.write(pos.x);
        bs.write(pos.y);
        bs.write(pos.z);
        bs.write(rot.x);
        bs.write(rot.y);
        bs.write(rot.z);
        rak_.sendRpc(kRpcEditObject, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::editAttached(int response, int index, int model, int bone, const Vec3& off, const Vec3& rot,
                              const Vec3& scale, uint32_t c1, uint32_t c2) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, response, index, model, bone, off, rot, scale, c1, c2] {
        BitStream bs;
        bs.write<uint32_t>(static_cast<uint32_t>(response));
        bs.write<uint32_t>(static_cast<uint32_t>(index));
        bs.write<uint32_t>(static_cast<uint32_t>(model));
        bs.write<uint32_t>(static_cast<uint32_t>(bone));
        bs.write(off.x);
        bs.write(off.y);
        bs.write(off.z);
        bs.write(rot.x);
        bs.write(rot.y);
        bs.write(rot.z);
        bs.write(scale.x);
        bs.write(scale.y);
        bs.write(scale.z);
        bs.write<uint32_t>(c1);
        bs.write<uint32_t>(c2);
        rak_.sendRpc(kRpcEditAttachedObject, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::selectObject(int type, int objectId, int model, const Vec3& pos) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, type, objectId, model, pos] {
        BitStream bs;
        bs.write<uint32_t>(static_cast<uint32_t>(type));
        bs.write<uint16_t>(static_cast<uint16_t>(objectId));
        bs.write<uint32_t>(static_cast<uint32_t>(model));
        bs.write(pos.x);
        bs.write(pos.y);
        bs.write(pos.z);
        rak_.sendRpc(kRpcSelectObject, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::clickPlayer(int playerId) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, playerId] {
        BitStream bs;
        bs.write<uint16_t>(static_cast<uint16_t>(playerId));
        bs.write<uint8_t>(0);  // CLICK_SOURCE_SCOREBOARD
        rak_.sendRpc(kRpcClickPlayer, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

std::vector<SampClient::MapMarker> SampClient::globalMarkers() {
    std::lock_guard<std::mutex> lock(markerMutex_);
    std::vector<MapMarker> v;
    v.reserve(globalMarkers_.size());
    for (auto& kv : globalMarkers_) v.push_back(kv.second);
    return v;
}

void SampClient::interiorChanged(int interior) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, interior] {
        BitStream bs;
        bs.write<uint8_t>(static_cast<uint8_t>(interior));
        rak_.sendRpc(kRpcSetInteriorId, bs, kReliable, kChannelSyncRpc);
    });
}

void SampClient::vehicleDestroyed(int vehicleId) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, vehicleId] {
        BitStream bs;
        bs.write<uint16_t>(static_cast<uint16_t>(vehicleId));
        rak_.sendRpc(kRpcVehicleDestroyed, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::vehicleDamage(int vehicleId, uint32_t panels, uint32_t doors, uint8_t lights, uint8_t tyres) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, vehicleId, panels, doors, lights, tyres] {
        BitStream bs;
        bs.write<uint16_t>(static_cast<uint16_t>(vehicleId));
        bs.write<uint32_t>(panels);
        bs.write<uint32_t>(doors);
        bs.write<uint8_t>(lights);
        bs.write<uint8_t>(tyres);
        rak_.sendRpc(kRpcSetVehicleDamageStatus, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::giveTakeDamage(bool taking, int playerId, float amount, int weapon, int bodypart) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, taking, playerId, amount, weapon, bodypart] {
        BitStream bs;
        bs.writeBit(taking);
        bs.write<uint16_t>(static_cast<uint16_t>(playerId));
        bs.write(amount);
        bs.write<uint32_t>(static_cast<uint32_t>(weapon));
        bs.write<uint32_t>(static_cast<uint32_t>(bodypart));
        rak_.sendRpc(kRpcGiveTakeDamage, bs, kReliableOrdered, kChannelSyncRpc);
    });
}

void SampClient::sendVoicePacket(const BitStream& bs) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, bs] { rak_.send(bs, kReliableOrdered, kChannelSyncRpc); });
}

void SampClient::sendBulletSync(uint8_t hitType, uint16_t hitId, const Vec3& origin, const Vec3& hitPos,
                                const Vec3& offset, uint8_t weapon) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, hitType, hitId, origin, hitPos, offset, weapon] {
        BitStream bs;
        bs.write<uint8_t>(kIdBulletSync);
        bs.write<uint8_t>(hitType);
        bs.write<uint16_t>(hitId);
        bs.write(origin.x);
        bs.write(origin.y);
        bs.write(origin.z);
        bs.write(hitPos.x);
        bs.write(hitPos.y);
        bs.write(hitPos.z);
        bs.write(offset.x);
        bs.write(offset.y);
        bs.write(offset.z);
        bs.write<uint8_t>(weapon);
        rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
    });
}

void SampClient::sendAimSync(uint8_t camMode, const Vec3& front, const Vec3& pos, float aimZ, uint8_t zoomWeapState) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, camMode, front, pos, aimZ, zoomWeapState] {
        BitStream bs;
        bs.write<uint8_t>(kIdAimSync);
        bs.write<uint8_t>(camMode);
        bs.write(front.x);
        bs.write(front.y);
        bs.write(front.z);
        bs.write(pos.x);
        bs.write(pos.y);
        bs.write(pos.z);
        bs.write(aimZ);
        bs.write<uint8_t>(zoomWeapState);
        bs.write<uint8_t>(198);  // rasio layar: (lebar/tinggi - 1) x 255, 16:9 = 198
        rak_.send(bs, kUnreliableSequenced, kChannelSyncPacket);
    });
}

void SampClient::sendWeapons(const std::vector<WeaponSlot>& slots) {
    std::lock_guard<std::mutex> lock(mutex_);
    actions_.push_back([this, slots] {
        BitStream bs;
        bs.write<uint8_t>(204);
        bs.write<uint16_t>(0xFFFF);  // pemain yang dibidik
        bs.write<uint16_t>(0xFFFF);  // aktor yang dibidik
        for (const auto& w : slots) {
            bs.write<uint8_t>(w.slot);
            bs.write<uint8_t>(w.weapon);
            bs.write<uint16_t>(w.ammo);
        }
        rak_.send(bs, kReliable, kChannelSyncPacket);
    });
}

}  // namespace benyek::net

void benyek::net::SampClient::dlAskTick() {
    if (!dlDownload_ || dlAskNext_ >= dlAsk_.size()) return;
    const uint64_t now = static_cast<uint64_t>(nowMs());
    // satu permintaan pada satu waktu; kalau server tidak menjawab dalam 4 detik, lanjut berikutnya
    if (dlAskWaiting_ && now - dlAskAt_ < 4000) return;
    const DlAsk& a = dlAsk_[dlAskNext_++];
    BitStream rq;
    rq.write<uint32_t>(a.crc);
    rak_.sendRpc(a.kind == 1 ? kRpcDlRequestDff : kRpcDlRequestTxd, rq, kReliable, kChannelSyncRpc);
    dlAskWaiting_ = true;
    dlAskAt_ = now;
    if (dlAskNext_ == 1 || dlAskNext_ == dlAsk_.size())
        log("0.3.DL: minta alamat berkas " + std::to_string(dlAskNext_) + "/" + std::to_string(dlAsk_.size()));
}
