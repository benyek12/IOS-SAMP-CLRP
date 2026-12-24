// Lapisan SA-MP 0.3.7 di atas RakClient: gabung server, terima RPC,
// kirim jawaban dialog/chat/perintah, spawn, dan sinkronisasi posisi.
// Ditulis sendiri oleh Benyek Store.
//
// SampClient berjalan di thread sendiri. Thread lain (UI / game) memakai
// fungsi publik yang aman lintas-thread dan mengambil kejadian lewat poll().
#pragma once

#include <atomic>
#include <chrono>
#include <map>
#include <cstdint>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "rak_client.h"

namespace benyek::net {

struct Vec3 {
    float x = 0, y = 0, z = 0;
};

// TextDraw dari server (ShowTextDraw 134). Warna dalam RGBA biasa.
struct TextDrawData {
    int id = 0;
    uint8_t flags = 0;       // bit0 kotak, bit1-3 perataan (1 kiri, 2 tengah, 3 kanan), bit4 proporsional
    float letterX = 0, letterY = 0;
    uint32_t letterColor = 0;
    float textX = 0, textY = 0;
    uint32_t boxColor = 0;
    uint8_t shadow = 0, outline = 0;
    uint32_t backColor = 0;
    uint8_t style = 0;
    uint8_t selectable = 0;
    float x = 0, y = 0;
    uint16_t model = 0;
    float rotX = 0, rotY = 0, rotZ = 0, zoom = 1;  // pratinjau model (gaya 5)
    int16_t color1 = -1, color2 = -1;
    std::string text;
};

// Material objek (CreateObject / SetObjectMaterial[Text]).
struct ObjMaterial {
    int type = 1;  // 1 tekstur, 2 teks
    int index = 0;
    int model = 0;
    std::string txd, texture;
    uint32_t color = 0;  // ARGB (0 = asli)
    int size = 90, fontSize = 24, bold = 0, align = 0;
    std::string font, text;
    uint32_t fontColor = 0xFFFFFFFF, backColor = 0;  // ARGB
};

struct ScoreRow {
    int id = 0;
    std::string name;
    uint32_t color = 0;  // RGBA
    int score = 0;
    uint32_t ping = 0;
};

struct SampEvent {
    enum class Type {
        Status,        // text = keterangan (menyambung, dsb.)
        Joined,        // tersambung & diterima server; text = nama server, a = id pemain
        Dialog,        // id, style, title, text(body), button1, button2
        DialogHide,    // dialog ditutup server (id = -1)
        Chat,          // color (RGBA), text
        GameText,      // text, a = waktu (ms), b = gaya
        SpawnInfo,     // pos, angle, a = skin, b = team
        Spawn,         // pemain harus muncul sekarang (pos/angle/skin dari SpawnInfo)
        SetPos,        // pos
        SetFacing,     // angle
        SetHealth,     // value
        SetArmour,     // value
        SetSkin,       // a = id pemain, b = skin
        SetInterior,   // a = interior
        SetTime,       // a = jam, b = menit
        SetWeather,    // a = cuaca
        Controllable,  // a = 1 bisa bergerak, 0 dibekukan
        CameraBehind,
        CameraAttachObject,  // a = id objek (AttachCameraToObject / AttachCameraToPlayerObject)
        Money,         // a = jumlah (Give: tambah), b = 1 kalau reset dulu
        Disconnected,  // text = alasan
        Scores,        // rows = daftar pemain (TAB)
        DeathMessage,  // kill feed: a = pembunuh (-1 tidak ada), b = korban, style = id senjata/alasan,
                       // text = "nama pembunuh\tnama korban\tRRGGBBAA pembunuh\tRRGGBBAA korban"
        Spectate,      // a = 1 mulai menonton, 0 berhenti
        SpecTarget,    // pos = posisi target, angle = arah hadap (derajat)
        SpecSwitch,    // PlayerSpectatePlayer/Vehicle: a = 1 pemain / 2 kendaraan, id = target, b = mode kamera
        PlayerIn,      // pemain lain masuk jangkauan: a = id, b = skin, pos, angle, color, text = nama
        PlayerOut,     // pemain lain keluar jangkauan: a = id
        RemoteSync,    // posisi pemain lain: a = id, b = 1 di kendaraan, pos, angle (-1 = tidak ada),
                       // value = nyawa (-1 = tidak ada), color = armor
        WorldFlags,    // a = 1 nama daerah tampil, b = 1 pintu interior GTA dimatikan
        CameraPos,     // pos = posisi kamera tetap
        CameraLookAt,  // pos = titik yang dilihat, a = cara pindah (1 halus, 2 langsung)
        VehicleIn,     // a = id, b = model, pos, angle, color = warna1 | warna2<<8, value = darah, id = interior
        VehicleOut,    // a = id
        VehicleHealth, // a = id, value
        VehiclePos,    // a = id, pos
        VehicleAngle,  // a = id, angle
        VehicleParams, // a = id, b = pintu (0 buka, 1 kunci, -1 tetap), id = mesin (0/1, -1 tetap)
        VehicleInterior, // a = id, b = interior
        PutInVehicle,  // a = id kendaraan, b = kursi SA-MP (0 sopir)
        RemoveFromVehicle,
        ObjectCreate,  // a = id, b = model, pos, rot
        ObjectDestroy, // a = id
        ObjectPos,     // a = id, pos
        ObjectRot,     // a = id, rot
        ObjectMove,    // a = id, pos = dari, target = ke, value = laju (m/detik), rot = putaran akhir
        ObjectStop,    // a = id
        TextDrawShow,  // td
        TextDrawHide,  // a = id
        TextDrawText,  // a = id, text
        TextDrawSelect,// a = 1 mulai pilih, 0 berhenti; color = warna sorot (RGBA)
        Checkpoint,    // a = 1 tampil (pos, value = jari-jari), 0 hilang
        RaceCheckpoint,// a = 1 tampil (style = jenis, pos, target = berikutnya, value = jari-jari), 0 hilang
        PickupCreate,  // a = id, b = model, style = jenis, pos
        PickupDestroy, // a = id
        LabelShow,     // a = id, color (RGBA), pos, value = jarak tampil, b = cek halangan,
                       // id = pemain ditempeli, style = kendaraan ditempeli (65535 = tidak), text
        LabelHide,     // a = id
        MapIcon,       // a = id, b = jenis ikon, color (RGBA), style, pos
        MapIconRemove, // a = id
        NameTags,      // a = 1 nama pemain tampil, b = 1 tembus halangan, value = jarak
        NameTagShow,   // a = id pemain, b = 1 tampil / 0 sembunyi (ShowPlayerNameTagForPlayer)
        PlayerInfo,    // a = id pemain, text = nama, color (RGBA)
        AudioStream,   // text = URL, pos, value = jarak, a = 1 pakai posisi
        AudioStop,
        PlaySound,     // a = id suara, pos
        Weapon,        // style 1 beri (a = senjata, b = peluru), 2 hapus semua, 3 pegang (a)
        RemoveBuilding,// a = model (-1 semua), pos, value = jari-jari
        Animation,     // a = id pemain (-1 sendiri), title = pustaka, text = nama, value = delta,
                       // b = bit 1 loop, 2 lockX, 4 lockY, 8 freeze; style = waktu (ms)
        AnimationClear,// a = id pemain (-1 sendiri)
        GangZone,      // a = id, b = 0 buat (pos = min, target = maks, color), 1 hapus, 2 kedip (color), 3 henti kedip
        ChatBubble,    // a = id pemain, color (RGBA), value = jarak, style = lama (ms), text
        ObjectMaterial,// a = id objek, mats[0]
        AttachedObject,// a = id pemain, b = slot, id = 1 pasang / 0 lepas, style = model, value = tulang,
                       // pos = offset, rot = rotasi, target = skala, color = warna1, color2 = warna2
        // ---- tambahan versi final ----
        ClassInfo,     // jawaban RequestClass: a = skin, b = bisa dipilih, pos, angle, rows = senjata
        ForceClass,    // ForceClassSelection: pilih kelas lagi setelah mati
        ActorShow,     // a = id aktor, b = skin, pos, angle, value = darah
        ActorHide,     // a = id aktor
        ActorPos,      // a = id aktor, pos
        ActorAngle,    // a = id aktor, angle
        ActorHealth,   // a = id aktor, value
        RemoteDeath,   // a = id pemain lain yang mati
        Explosion,     // pos, a = jenis, value = jari-jari
        Drunk,         // a = tingkat mabuk SA-MP
        Wanted,        // a = bintang 0..6
        Velocity,      // pos = kecepatan pemain sendiri (satuan GTA)
        CarVelocity,   // a = 0 lurus / 1 putar, pos = kecepatan
        SpecialAction, // a = aksi khusus SA-MP
        FightStyle,    // a = id pemain, b = gaya
        Skill,         // a = id pemain, b = jenis skill, id = tingkat
        Ammo,          // a = senjata, b = peluru
        PosFindZ,      // pos (z dicari dari tanah)
        Widescreen,    // a = 0/1
        WorldBounds,   // pos.x = maxX, pos.y = minX, pos.z = maxY, target.x = minY
        GameRestart,   // mode permainan dimulai ulang
        ObjectAttachPlayer, // a = id objek, b = id pemain, pos = offset, rot = rotasi
        MenuInit,      // a = id menu, text = JSON menu
        MenuShow,      // a = id menu
        MenuHide,      // a = id menu
        EditObject,    // a = id objek, b = 1 objek pemain
        EditAttached,  // a = slot objek menempel
        SelectObject,  // mulai pilih objek
        CancelEdit,    // batalkan edit/pilih
        VehiclePlate,  // a = id kendaraan, text = plat
        VehicleDamage, // a = id kendaraan, id = panel, style = pintu, b = lampu, color = ban
        VehicleComponent, // a = id kendaraan, b = komponen, id = 1 pasang / 0 lepas
        VehiclePaintjob,  // a = id kendaraan, b = paintjob
        VehicleColour, // a = id kendaraan, b = warna1, id = warna2
        Trailer,       // a = trailer, b = kepala (-1 = lepas)
        VehicleLights, // a = id kendaraan, b = lampu (0/1/-1), id = sirene, style = kap, color = bagasi
        Unoccupied,    // a = id kendaraan, pos, rot = arah depan, target = roll, value = darah,
                       // vel = kecepatan, extra = kecepatan putar (satuan GTA per frame)
        Markers,       // a = mode marker pemain (0 mati, 1 global, 2 terdekat)
        Gravity,       // value
        TeamSet,       // a = id pemain, b = tim (PlayerIn: style = tim)
        CameraInterp,  // a = 1 posisi kamera / 0 titik dilihat, pos = dari, target = ke, b = waktu (ms), style = mode
        BulletHitMe,   // peluru pemain lain kena pemain sendiri: a = penembak, b = senjata
        RemoteShot,    // pemain lain menembak: a = penembak, b = senjata, pos = titik kena
        BulletHitCar,  // peluru pemain lain kena kendaraan: a = penembak, b = senjata, id = kendaraan, pos = titik kena
        RemoteAim,     // bidikan pemain lain: a = pemain, pos = posisi kamera, target = arah depan kamera
        RemoteEnterCar, // pemain lain mulai naik kendaraan: a = pemain, b = kendaraan, style = 1 penumpang
        RemoteExitCar,  // pemain lain mulai turun: a = pemain, b = kendaraan
        DlFileUrl,      // 0.3.DL: alamat unduh berkas model custom: a = jenis (1 dff, 2 txd), id = crc, text = alamat
        DlInfo,         // 0.3.DL: daftar model lengkap: a = jumlah model, b = berkas yang perlu diunduh, value = KB
        CHandling,      // paket CHandling (251): a = aksi (0 = sambungan baru), b = id kendaraan/model,
                        // id = versi server, style = 1 diizinkan, ints = (atribut, jenis, bit nilai) ...
    };
    Type type = Type::Status;
    int id = 0;
    int style = 0;
    int a = 0;
    int b = 0;
    uint32_t color = 0;
    float value = 0;
    float angle = 0;
    Vec3 pos;
    Vec3 rot;
    Vec3 target;
    std::string title, text, button1, button2;
    std::vector<ScoreRow> rows;
    TextDrawData td;
    int weapon = -1;  // RemoteSync jalan kaki: senjata di tangan (-1 = tidak ada data)
    bool driveBy = false;  // RemoteSync penumpang: bit drive-by sinkron penumpang
    int special = 0;  // RemoteSync jalan kaki: special action SA-MP (1 = jongkok)
                      // RemoteSync sopir: bit 0 sirene menyala, bit 1 roda pendarat (pesawat)
    int trailer = -1; // RemoteSync sopir: id trailer yang ditarik (-1 tidak ada data, 0 tidak menarik)
    float carHp = -1; // RemoteSync sopir: darah kendaraan dari sinkron (-1 tidak ada data)
    int surf = -1;    // RemoteSync jalan kaki: kendaraan yang dipijak (-1 tidak ada)
    Vec3 surfOff;     // RemoteSync jalan kaki: offset terhadap kendaraan itu
    std::vector<ObjMaterial> mats;  // ObjectCreate / ObjectMaterial
    uint32_t color2 = 0;
    Vec3 extra;              // ObjectCreate: rotasi tempel (target = offset tempel)
    // RemoteSync: rotasi lengkap (urutan jaringan w, x, y, z) & kecepatan (satuan GTA per frame)
    float quat[4] = {1, 0, 0, 0};
    bool haveQuat = false;
    Vec3 vel;
    int keys = 0;  // RemoteSync: tombol SA-MP (jalan kaki: 128 bidik, 4 tembak, 8 lari cepat;
                   // kendaraan: 8 gas, 32 rem/mundur, 128 rem tangan)
    int lr = 0;    // RemoteSync: analog kiri/kanan (-128..128; di kendaraan = setir)
    int ud = 0;    // RemoteSync: analog atas/bawah (-128..128)
    std::vector<int> ints;   // VehicleIn: komponen (id model)
};

// Keadaan kendaraan pemain sendiri (sopir atau penumpang) untuk dikirim.
struct CarState {
    uint16_t vehicleId = 0;
    uint8_t seat = 0;              // 0 sopir, 1..3 penumpang
    Vec3 pos;
    float quat[4] = {1, 0, 0, 0};  // w, x, y, z
    Vec3 velocity;
    float carHealth = 1000;
    uint8_t health = 100;
    uint8_t armour = 0;
    uint16_t keys = 0;
    uint16_t leftRight = 0;
    uint16_t upDown = 0;
    uint8_t weapon = 0;
    bool driveBy = false;          // penumpang sedang drive-by
    // kendaraan yang kita tarik (derek / trailer), dilaporkan di sinkron sopir seperti client PC.
    // trailerSync: posisi & rotasi trailer ikut dikirim (TRAILER_SYNC) supaya pemain lain melihatnya
    uint16_t trailer = 0;
    bool trailerSync = false;
    Vec3 trailerPos;
    float trailerQuat[4] = {1, 0, 0, 0};
    Vec3 trailerVel, trailerTurn;
};

struct FootState {
    Vec3 pos;
    float quat[4] = {1, 0, 0, 0};  // w, x, y, z
    Vec3 velocity;
    uint8_t health = 100;
    uint8_t armour = 0;
    uint16_t keys = 0;
    uint16_t leftRight = 0;
    uint16_t upDown = 0;
    uint8_t weapon = 0;
    uint8_t specialAction = 0;
    uint16_t surfId = 0;  // kendaraan yang dipijak (0 = tidak)
    uint16_t animId = 0;     // nomor animasi SA-MP yang sedang dimainkan (GetPlayerAnimationIndex)
    uint16_t animFlags = 0;
    Vec3 surfOffset;      // selisih posisi ped - kendaraan
};

class SampClient {
public:
    using LogFn = std::function<void(const std::string&)>;

    SampClient();
    ~SampClient();

    void setLog(LogFn f);

    // Mulai thread jaringan dan menyambung.
    void start(const std::string& host, uint16_t port, const std::string& nickname, const std::string& serverPassword = "");
    void stop();
    bool running() const { return running_; }

    // Ambil kejadian berikutnya (false kalau kosong).
    bool poll(SampEvent& ev);

    // Aksi pemain (aman dipanggil dari thread mana pun).
    void dialogResponse(int dialogId, bool button1, int listItem, const std::string& text);
    void sendChat(const std::string& text);     // teks biasa atau "/perintah"
    // dari script Lua (raknet SAMPFUNCS): kirim / tiru terima RPC & paket mentah
    void sendRawRpc(int id, const std::vector<uint8_t>& data, int bits);
    void sendRawPacket(const std::vector<uint8_t>& data, int bits);
    void emulRpc(int id, const std::vector<uint8_t>& data, int bits);
    void emulPacket(const std::vector<uint8_t>& data, int bits);
    void requestSpawn();
    void notifySpawned();                       // pemain sudah muncul di game
    void updateFoot(const FootState& s);        // posisi terbaru untuk dikirim
    void updateCar(const CarState& s);          // pemain di kendaraan (posisi kendaraan terbaru)
    void enterVehicle(uint16_t vehicleId, bool passenger);  // naik (OnPlayerEnterVehicle)
    void exitVehicle(uint16_t vehicleId);       // turun (OnPlayerExitVehicle), kembali sync jalan kaki
    // iOS: dimasukkan / dikeluarkan server (PutPlayerInVehicle), ganti jenis sinkron tanpa RPC. seat < 0 = jalan kaki
    void setInVehicle(uint16_t vehicleId, int seat);
    // Tekan tombol SA-MP selama holdMs (dari tombol layar).
    // keys = bit KEY_* 16-bit (TAB=1, F=16, 2=512, ALT=1024);
    // extra = 1 Y, 2 N, 3 H (dikirim di 2 bit atas byte senjata).
    void pressKey(uint16_t keys, uint8_t extra, int holdMs = 250);
    /** Berapa kali tombol H (aksi tambahan 3) ditekan sejak masuk; untuk drive-by penumpang. */
    int hPresses() const { return hPresses_.load(std::memory_order_relaxed); }
    void requestScores();                       // minta skor & ping (TAB)
    void clickMap(const Vec3& pos);             // tanda peta (OnPlayerClickMap)
    // Posisi kamera untuk sinkron penonton (seperti client SA-MP: posisi kamera yang dikirim).
    // valid = false: kamera belum menempel ke target, pakai posisi target dari sinkronnya.
    void setSpectatorCamera(const Vec3& pos, bool valid);
    // Fitur admin Invisible (seperti panel CLRP/mod_sa): selama nyala, sinkron jalan kaki /
    // kendaraan / penumpang diganti sinkron PENONTON (ID 212) berisi posisi kita sekarang.
    void setInvisible(bool on) { invisible_.store(on); }
    void clickTextDraw(int id);                 // OnPlayerClickTextDraw (65535 = batal)
    void pickUpPickup(int id);                  // OnPlayerPickUpPickup
    // ---- tambahan versi final ----
    void sendDeath(uint8_t reason, uint16_t killer);  // OnPlayerDeath
    void spawnNow();                            // spawn ulang setelah mati (RPC Spawn)
    void requestClass(int classId);             // pilih kelas
    void updateStats(int32_t money, int32_t drunk);  // sinkron statistik (uang, mabuk)
    void menuSelect(int row);                   // OnPlayerSelectedMenuRow
    void menuQuit();                            // OnPlayerExitedMenu
    void editObject(bool playerObject, int objectId, int response, const Vec3& pos, const Vec3& rot);
    void editAttached(int response, int index, int model, int bone, const Vec3& off, const Vec3& rot, const Vec3& scale,
                      uint32_t c1, uint32_t c2);
    void selectObject(int type, int objectId, int model, const Vec3& pos);
    void clickPlayer(int playerId);
    void interiorChanged(int interior);       // OnPlayerInteriorChange (interior GTA berubah)             // OnPlayerClickPlayer (daftar pemain)
    void vehicleDestroyed(int vehicleId);       // kendaraan meledak
    // Kerusakan kendaraan sendiri (sopir) -> server: OnVehicleDamageStatusUpdate, seperti client PC
    void vehicleDamage(int vehicleId, uint32_t panels, uint32_t doors, uint8_t lights, uint8_t tyres);
    void giveTakeDamage(bool taking, int playerId, float amount, int weapon, int bodypart);
    void sendVoicePacket(const BitStream& bs);  // SampVoice (paket 222)
    // Sinkron tembakan & bidikan (seperti client PC dengan lagcomp)
    void sendBulletSync(uint8_t hitType, uint16_t hitId, const Vec3& origin, const Vec3& hitPos, const Vec3& offset,
                        uint8_t weapon);
    void sendAimSync(uint8_t camMode, const Vec3& front, const Vec3& pos, float aimZ, uint8_t zoomWeapState);
    struct WeaponSlot {
        uint8_t slot, weapon;
        uint16_t ammo;
    };
    void sendWeapons(const std::vector<WeaponSlot>& slots);
    using VoiceFn = std::function<void(const uint8_t*, int)>;
    void setVoiceHandler(VoiceFn f) { voice_ = std::move(f); }
    int classCount() const { return classCount_; }
    void setVoiceMic(bool on) { voiceMic_ = on; }  // sebelum start(): dikirim di ClientJoin

    int playerId() const { return playerId_; }
    bool joined() const { return joined_; }

    // Penanda pemain di luar jangkauan stream (ShowPlayerMarkers global, paket 208), untuk
    // peta overlay. Aman dipanggil dari thread mana pun.
    struct MapMarker {
        int pid;
        float x, y, z;
        uint32_t color;  // RGBA warna pemain saat penanda diterima
        std::string name;
    };
    std::vector<MapMarker> globalMarkers();

private:
    std::mutex markerMutex_;
    std::unordered_map<int, MapMarker> globalMarkers_;
    void run(std::string host, uint16_t port);
    void onConnected(uint16_t index, uint32_t token);
    void onPacket(const uint8_t* data, int bits);
    void onPacketData(const uint8_t* data, int bits, bool hook);  // hook = lewat script Lua dulu
    void onRpc(uint8_t id, BitStream& bs);
    void push(SampEvent ev);
    void sendFootSync();
    void sendSpectatorSync();
    void sendInvisibleSync();
    void sendDriverSync();
    void sendPassengerSync();
    void onRemoteSync(uint8_t id, BitStream& bs);
    void onCHandling(BitStream& bs);  // paket 251 plugin CHandling
    void sendCHandlingInit();
    std::atomic<bool> chReplied_{false};  // server CHandling sudah menjawab salam
    std::string playerName(int id) const;
    void log(const std::string& s);

    RakClient rak_;
    std::thread thread_;
    std::atomic<bool> running_{false};
    std::atomic<bool> stopRequested_{false};
    std::mutex mutex_;  // melindungi events_, actions_, foot_
    std::deque<SampEvent> events_;
    std::deque<std::function<void()>> actions_;  // dijalankan di thread jaringan
    LogFn log_;

    std::string nickname_;
    std::string serverPassword_;
    // SA-MP 0.3.DL (server yang menolak 0.3.7): dicoba otomatis setelah "versi tidak cocok".
    bool dl_ = false;        // sambungan ini memakai protokol 0.3.DL
    bool dlRetry_ = false;   // ditolak sebagai 0.3.7: sambung ulang sebagai 0.3.DL
    bool dlFinishSent_ = false;  // laporan "selesai mengunduh" sudah pernah dikirim di sambungan ini
    int64_t dlFinishAt_ = 0; // kapan "selesai mengunduh model" dikirim kalau server tidak memicunya
public:
    // Model custom 0.3.DL: unduh berkas yang belum ada di cache (have = sudah ada di HP).
    // prefer = server ini terakhir menerima 0.3.DL (atau belum pernah dicoba): masuk sebagai 0.3.DL dulu.
    // Identitas client PC (untuk server "khusus PC"): serial bergaya PC (gpci unik per HP, bukan gpci
    // HP resmi yang diblokir) + versi "0.3.7-R2". [on] = langsung masuk sebagai PC; [autoSwitch] =
    // kalau di-kick cepat / ada pesan "khusus PC", sambung ulang sekali sebagai PC.
    void setPcIdentity(bool on, bool autoSwitch, std::string serial) {
        pcWanted_ = on;
        pcAuto_ = autoSwitch;
        pcSerial_ = std::move(serial);
    }
    void setDlDownload(bool on, bool prefer, std::function<bool(uint32_t crc, int kind)> have) {
        dlDownload_ = on;
        dlPrefer_ = prefer;
        dlHave_ = std::move(have);
    }

private:
    struct DlAsk { uint32_t crc; int kind; uint32_t size; };
    std::vector<DlAsk> dlAsk_;   // berkas yang alamatnya belum diminta
    size_t dlAskNext_ = 0;
    uint64_t dlAskAt_ = 0;       // waktu permintaan terakhir (ms)
    bool dlAskWaiting_ = false;
    bool dlDownload_ = false;
    bool dlTriedOther_ = false;
    bool dlPrefer_ = true;  // sudah dicoba versi yang lain setelah ditolak
    std::function<bool(uint32_t, int)> dlHave_;
    std::unordered_set<uint64_t> dlSeen_;
    void dlAskTick();
    // Sambung ulang otomatis (seperti client SA-MP PC "Lost connection to the server. Reconnecting..")
    std::string lastDisconnect_;
    bool pcWanted_ = false, pcAuto_ = true, pcMode_ = false, pcTried_ = false, pcRetry_ = false;
    std::string pcSerial_;
    int64_t connectedAt_ = 0;
    bool joinedOnce_ = false;
    int reconnectTry_ = 0;
    uint64_t dlBytes_ = 0;   // total ukuran berkas model custom dari server
    std::unordered_map<int, int> dlBase_;  // id model custom -> id model dasar GTA
    int mapModel(int model) const;
    uint32_t dlSkin(uint32_t base, uint32_t custom) const;
    std::atomic<int> playerId_{-1};
    std::atomic<bool> joined_{false};
    bool spawned_ = false;
    FootState foot_;
    bool footDirty_ = false;
    bool footValid_ = false;  // sudah ada posisi dari game
    int64_t lastFootSync_ = 0;
    uint32_t onFootRate_ = 30;
    uint32_t firingRate_ = 30;
    int64_t aimPushAt_[1004] = {};  // batas laju event bidikan per pemain  // laju sinkron jalan kaki saat menembak (InitGame)
    uint32_t inCarRate_ = 30;
    int carMode_ = 0;      // 0 jalan kaki, 1 sopir, 2 penumpang (thread jaringan)
    CarState car_;         // dilindungi mutex_
    bool carDirty_ = false;
    int64_t lastCarSync_ = 0;
    uint16_t pressKeys_ = 0;      // tombol layar yang sedang ditahan
    uint8_t pressExtra_ = 0;
    int64_t pressUntil_ = 0;
    uint32_t lastSentKeys_ = 0;   // keys | extra<<16 di sync terakhir

    // Pemain lain (thread jaringan saja)
    struct Remote {
        std::string name;
        uint32_t color = 0;  // RGBA
    };
    std::unordered_map<int, Remote> players_;
    int classCount_ = 0;
    int32_t statMoney_ = 0, statDrunk_ = 0;
    bool statsDirty_ = false;
    int64_t lastStats_ = 0;
    void sendStats();
    VoiceFn voice_;
    bool voiceMic_ = false;
    // Catatan RPC dari server selama 30 dtk setelah mati (diagnosa animasi sekarat dll).
    std::chrono::steady_clock::time_point rpcWatchUntil_{};
    std::map<int, int> rpcWatch_;
    std::atomic<int> hPresses_{0};
    std::atomic<int64_t> hLastMs_{0};  // H terakhir (termasuk ulangan saat ditahan)
    std::deque<std::string> recentChat_;  // 6 pesan server terakhir (ditulis ke log saat putus)
    int soundLogCount_ = 0;               // PlayerPlaySound yang sudah dicatat

    // Mode menonton (TogglePlayerSpectating / PlayerSpectatePlayer|Vehicle)
    bool spectating_ = false;
    std::atomic<bool> invisible_{false};  // fitur admin Invisible: hanya sinkron penonton
    int64_t lastInvisSync_ = 0;
    int specType_ = 0;     // 0 belum ada target, 1 pemain, 2 kendaraan
    int specId_ = -1;
    int specMode_ = 4;     // mode kamera GTA dari server: 4/3 normal, 15 tetap, 14 samping
    Vec3 specPos_;
    bool specHavePos_ = false;
    int64_t lastSpecSync_ = 0;
    int64_t specHoldUntil_ = 0;  // sesudah RPC menonton: kamera lama tidak dikirim dulu
    Vec3 specCam_;
    bool specCamValid_ = false;  // dijaga mutex_
    int64_t lastSpecEvent_ = 0;
};

}  // namespace benyek::net
