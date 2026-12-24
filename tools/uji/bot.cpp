// Pemain tes untuk uji client iOS: memakai kode jaringan yang sama dengan aplikasi (Vendor/benyek-net),
// diambil dari tools/netprobe di repo client Android.
//   bot <host> <port> <nama> [detik] [jawaban-dialog] [lingkar|sopir|penumpang]
#include <chrono>
#include <cmath>
#include <cstdio>
#include <string>
#include <thread>

#include "samp_client.h"

using namespace benyek::net;

namespace {
constexpr float kPi = 3.14159265f;

// Gerak pemain tes. Dipanggil tiap 50 ms setelah spawn.
struct Peran {
    std::string mode;
    Vec3 pusat;
    float t = 0, sudut = 0;
    int mobil = -1, kursi = 0, tembak = 0;
    bool naik = false;
    int target = -1;      // pemain yang sesekali ditembak (pemain uji)
    Vec3 posTarget;
    bool adaTarget = false;

    static void arah(float* q, float rad) { q[0] = std::cos(rad / 2); q[1] = q[2] = 0; q[3] = -std::sin(rad / 2); }

    void tembakKe(SampClient& c, const Vec3& dari, uint8_t senjata, int fase) {
        Vec3 ke{dari.x + 25.0f * std::cos(t * 0.7f), dari.y + 25.0f * std::sin(t * 0.7f), dari.z + 0.5f};
        uint8_t jenis = 0;
        uint16_t id = 0xFFFF;
        Vec3 geser{0, 0, 0};
        if (adaTarget && fase % 12 == 0) { ke = posTarget; jenis = 1; id = static_cast<uint16_t>(target); }
        float dx = ke.x - dari.x, dy = ke.y - dari.y, dz = ke.z - dari.z, n = std::sqrt(dx * dx + dy * dy + dz * dz) + 1e-3f;
        c.sendAimSync(53, Vec3{dx / n, dy / n, dz / n}, Vec3{dari.x, dari.y, dari.z + 0.7f}, std::asin(dz / n), 0x40 | 2);
        c.sendBulletSync(jenis, id, Vec3{dari.x, dari.y, dari.z + 0.6f}, ke, geser, senjata);
    }

    void jalan(SampClient& c, FootState& f) {
        const float d = 0.05f;
        t += d;
        if (mode == "lingkar" || !naik) {
            float fase = std::fmod(t, 44.0f);
            float laju = fase < 12 ? 4.0f : fase < 18 ? 7.0f : 0.0f;
            const float r = 6.0f;
            sudut += laju / r * d;
            Vec3 baru{pusat.x + r * std::cos(sudut), pusat.y + r * std::sin(sudut), pusat.z};
            f.velocity = Vec3{(baru.x - f.pos.x) / 50 / d, (baru.y - f.pos.y) / 50 / d, 0};  // satuan GTA per frame (1/50 dtk)
            if (laju == 0) f.velocity = Vec3{0, 0, 0};
            f.pos = baru;
            float hadap = sudut;  // garis singgung lingkaran (0 = utara)
            f.keys = 0; f.upDown = 0; f.weapon = 0; f.specialAction = 0;
            if (laju > 0) f.upDown = static_cast<uint16_t>(-128);
            if (laju > 5) f.keys = 8;
            else if (fase >= 18 && fase < 22) { f.specialAction = 1; }
            else if (fase >= 22 && fase < 31) {
                f.weapon = 31; f.keys = 128 | (fase > 23.5f ? 4 : 0);
                hadap = t * 0.7f - kPi / 2;
                if (fase > 23.5f && ++tembak % 3 == 0) tembakKe(c, f.pos, 31, tembak / 3);
            } else if (fase >= 31 && fase < 35) f.keys = std::fmod(fase, 1.0f) < 0.3f ? 4 : 0;   // memukul
            else if (fase >= 35 && fase < 39) { f.keys = std::fmod(fase, 2.0f) < 0.2f ? 32 : 0; float l = std::fmod(fase, 2.0f); if (l < 0.8f) f.pos.z = pusat.z + 1.0f * std::sin(l / 0.8f * kPi); }
            arah(f.quat, hadap);
            c.updateFoot(f);
            return;
        }
        CarState m;
        m.vehicleId = static_cast<uint16_t>(mobil);
        m.seat = static_cast<uint8_t>(kursi);
        const float r = 11.0f, laju = 9.0f;
        // sopir & penumpang memakai jam yang sama supaya posisinya cocok
        double jam = std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
        float a = static_cast<float>(std::fmod(jam * laju / r, 2.0 * kPi));
        m.pos = Vec3{2493.0f + r * std::cos(a), -1669.0f + r * std::sin(a), pusat.z - 0.2f};  // bundaran Grove Street
        m.velocity = Vec3{-std::sin(a) * laju / 50, std::cos(a) * laju / 50, 0};
        arah(m.quat, a);
        float fase = std::fmod(t, 40.0f);
        if (kursi == 0) {
            m.keys = 8;
            m.leftRight = static_cast<uint16_t>(-60);
            if (fase > 10 && fase < 12) m.keys |= 2;     // klakson
            if (fase > 14 && fase < 17) m.keys = 128;    // rem tangan
            m.carHealth = 1000 - std::fmod(t, 100.0f) * 6;
        } else {
            m.weapon = 29;
            m.driveBy = fase > 6 && fase < 26;
            if (m.driveBy) { m.keys = 128 | 4; if (++tembak % 3 == 0) tembakKe(c, m.pos, 29, tembak / 3); }
        }
        c.updateCar(m);
        if (kursi == 0 && fase >= 39.9f && std::fmod(t, 120.0f) > 119.0f) {
            std::printf("MELEDAK %d\n", mobil);
            c.vehicleDestroyed(mobil);
            c.exitVehicle(static_cast<uint16_t>(mobil));
            naik = false;
        }
    }
};
}  // namespace

int main(int argc, char** argv) {
    if (argc < 4) {
        std::printf("pakai: bot <host> <port> <nama> [detik] [jawaban-dialog]\n");
        return 2;
    }
    int seconds = argc > 4 ? std::atoi(argv[4]) : 20;
    std::string answer = argc > 5 ? argv[5] : "rahasia";
    Peran peran;
    if (argc > 6) peran.mode = argv[6];
    SampClient c;
    c.setLog([](const std::string& s) { std::printf("[net] %s\n", s.c_str()); std::fflush(stdout); });
    c.setDlDownload(true, true, [](uint32_t, int) { return false; });
    c.start(argv[1], static_cast<uint16_t>(std::atoi(argv[2])), argv[3]);
    auto end = std::chrono::steady_clock::now() + std::chrono::seconds(seconds);
    FootState foot;
    bool spawned = false;
    float t = 0;
    int exitCode = 1;
    while (std::chrono::steady_clock::now() < end) {
        SampEvent ev;
        while (c.poll(ev)) {
            if (ev.type == benyek::net::SampEvent::Type::DlFileUrl) {
                printf("DLURL jenis %d crc %08X %s\n", ev.a, static_cast<unsigned>(ev.id), ev.text.c_str());
                fflush(stdout);
            }
            switch (ev.type) {
                case SampEvent::Type::Status: std::printf("STATUS %s\n", ev.text.c_str()); break;
                case SampEvent::Type::Joined: std::printf("JOINED server=\"%s\" id=%d\n", ev.text.c_str(), ev.a); exitCode = 0; break;
                case SampEvent::Type::Dialog:
                    std::printf("DIALOG id=%d style=%d title=\"%s\" b1=\"%s\" b2=\"%s\"\n  body=\"%s\"\n", ev.id, ev.style,
                                ev.title.c_str(), ev.button1.c_str(), ev.button2.c_str(), ev.text.c_str());
                    c.dialogResponse(ev.id, true, (ev.style == 2 || ev.style == 4 || ev.style == 5) ? 0 : -1, answer);
                    break;
                case SampEvent::Type::Chat: std::printf("CHAT %08X %s\n", ev.color, ev.text.c_str()); break;
                case SampEvent::Type::SpawnInfo:
                    std::printf("SPAWNINFO skin=%d pos=%.1f,%.1f,%.1f\n", ev.a, ev.pos.x, ev.pos.y, ev.pos.z);
                    foot.pos = ev.pos;
                    peran.pusat = Vec3{ev.pos.x, ev.pos.y + 10.0f, ev.pos.z};
                    break;
                case SampEvent::Type::PutInVehicle:
                    std::printf("NAIK mobil=%d kursi=%d\n", ev.a, ev.b);
                    if (!peran.mode.empty()) {
                        peran.mobil = ev.a; peran.kursi = ev.b; peran.naik = true;
                        c.enterVehicle(static_cast<uint16_t>(ev.a), ev.b != 0);
                    }
                    break;
                case SampEvent::Type::RemoveFromVehicle:
                    std::printf("TURUN\n");
                    if (peran.naik) { peran.naik = false; c.exitVehicle(static_cast<uint16_t>(peran.mobil)); }
                    break;
                case SampEvent::Type::RemoteSync:
                    if (ev.a == peran.target) { peran.posTarget = ev.pos; peran.adaTarget = true; }
                    break;
                case SampEvent::Type::PlayerOut:
                    if (ev.a == peran.target) { peran.target = -1; peran.adaTarget = false; }
                    std::printf("PLAYEROUT id=%d\n", ev.a);
                    break;
                case SampEvent::Type::Spawn: std::printf("SPAWN\n"); spawned = true; break;
                case SampEvent::Type::SetPos: std::printf("SETPOS %.1f,%.1f,%.1f\n", ev.pos.x, ev.pos.y, ev.pos.z); foot.pos = ev.pos; break;
                case SampEvent::Type::GameText: std::printf("GAMETEXT %s\n", ev.text.c_str()); break;
                case SampEvent::Type::Disconnected: std::printf("DISCONNECTED %s\n", ev.text.c_str()); break;  // client bisa sambung ulang sendiri
                case SampEvent::Type::ObjectCreate: std::printf("OBJECT id=%d model=%d\n", ev.a, ev.b); break;
                case SampEvent::Type::PickupCreate: std::printf("PICKUP id=%d model=%d\n", ev.a, ev.b); break;
                case SampEvent::Type::PlayerIn: if (ev.text.rfind("Uji_", 0) == 0) { peran.target = ev.a; peran.posTarget = ev.pos; peran.adaTarget = true; } std::printf("PLAYERIN id=%d skin=%d pos=%.1f,%.1f,%.1f nama=%s\n", ev.a, ev.b, ev.pos.x, ev.pos.y, ev.pos.z, ev.text.c_str()); break;
                case SampEvent::Type::SetSkin: std::printf("SETSKIN id=%d skin=%d\n", ev.a, ev.b); break;
                case SampEvent::Type::ActorShow: std::printf("ACTOR id=%d skin=%d pos=%.1f,%.1f,%.1f\n", ev.a, ev.b, ev.pos.x, ev.pos.y, ev.pos.z); break;
                case SampEvent::Type::AttachedObject: std::printf("ATTACH pemain=%d slot=%d pasang=%d model=%d\n", ev.a, ev.b, ev.id, ev.style); break;
                case SampEvent::Type::TextDrawShow: std::printf("TEXTDRAW id=%d gaya=%d model=%d teks=\"%s\"\n", ev.td.id, ev.td.style, ev.td.model, ev.td.text.c_str()); break;
                default: std::printf("EVENT %d a=%d b=%d\n", static_cast<int>(ev.type), ev.a, ev.b); break;
            }
            std::fflush(stdout);
        }
        if (spawned && !peran.mode.empty()) {
            peran.jalan(c, foot);
        } else if (spawned) {
            t += 0.05f;
            foot.pos.x += 0.05f;  // jalan pelan ke timur
            foot.velocity.x = 0.05f;
            c.updateFoot(foot);
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    c.stop();
    return exitCode;
}
