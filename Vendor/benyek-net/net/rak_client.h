// Client RakNet 2.x versi SA-MP 0.3.7 (UDP), ditulis sendiri oleh Benyek Store.
//
// Yang ditangani di sini:
// - jabat tangan offline (cookie) dan permintaan sambung;
// - kunci auth SA-MP (ID_AUTH_KEY) dan ID_CONNECTION_REQUEST_ACCEPTED;
// - lapisan keandalan: nomor pesan, ACK, kirim ulang, urutan (ordered /
//   sequenced) per kanal, paket terpecah (split);
// - enkripsi datagram client -> server;
// - balasan ping internal.
//
// Kelas ini tidak memakai thread sendiri: panggil tick() secara berkala
// (mis. tiap 5-10 ms) dari satu thread.
#pragma once

#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include "bitstream.h"

namespace benyek::net {

enum Reliability : uint8_t {
    kUnreliable = 6,
    kUnreliableSequenced = 7,
    kReliable = 8,
    kReliableOrdered = 9,
    kReliableSequenced = 10,
};

// ID paket RakNet versi SA-MP
enum PacketId : uint8_t {
    kIdInternalPing = 6,
    kIdPing = 7,
    kIdConnectedPong = 9,
    kIdConnectionRequest = 11,
    kIdAuthKey = 12,
    kIdRpc = 20,
    kIdDetectLostConnections = 23,
    kIdOpenConnectionRequest = 24,
    kIdOpenConnectionReply = 25,
    kIdOpenConnectionCookie = 26,
    kIdConnectionAttemptFailed = 29,
    kIdNewIncomingConnection = 30,
    kIdNoFreeIncomingConnections = 31,
    kIdDisconnectionNotification = 32,
    kIdConnectionLost = 33,
    kIdConnectionRequestAccepted = 34,
    kIdConnectionBanned = 36,
    kIdInvalidPassword = 37,
    kIdModifiedPacket = 38,
    kIdTimestamp = 40,
    // Paket sinkronisasi SA-MP
    kIdVehicleSync = 200,
    kIdAimSync = 203,
    kIdBulletSync = 206,
    kIdPlayerSync = 207,
    kIdMarkersSync = 208,
    kIdUnoccupiedSync = 209,
    kIdTrailerSync = 210,
    kIdPassengerSync = 211,
    kIdSpectatorSync = 212,
};

class RakClient {
public:
    enum class State {
        Idle,
        OpenRequest,     // mengirim ID_OPEN_CONNECTION_REQUEST (cookie)
        Requesting,      // ID_CONNECTION_REQUEST terkirim, menunggu kunci auth
        Authenticating,  // jawaban auth terkirim, menunggu diterima
        Connected,
        Disconnected,
    };

    using LogFn = std::function<void(const std::string&)>;
    // Paket aplikasi yang diterima (byte pertama = ID paket). bits = panjang bit.
    using PacketFn = std::function<void(const uint8_t* data, int bits)>;
    // Terhubung: indeks pemain RakNet dan token tantangan SA-MP.
    using ConnectedFn = std::function<void(uint16_t playerIndex, uint32_t token)>;
    // Putus / gagal, dengan alasan singkat.
    using DisconnectFn = std::function<void(const std::string& reason)>;

    RakClient();
    ~RakClient();

    void setLog(LogFn f) { log_ = std::move(f); }
    void setOnPacket(PacketFn f) { onPacket_ = std::move(f); }
    void setOnConnected(ConnectedFn f) { onConnected_ = std::move(f); }
    void setOnDisconnect(DisconnectFn f) { onDisconnect_ = std::move(f); }

    // Mulai menyambung. host = IPv4 atau nama host.
    bool connect(const std::string& host, uint16_t port);
    // Putus dengan sopan (kirim ID_DISCONNECTION_NOTIFICATION).
    void disconnect();
    // Proses jaringan: terima, kirim ulang, ACK, timeout.
    void tick();

    State state() const { return state_; }

    // Kirim paket mentah (byte pertama = ID paket).
    void send(const BitStream& bs, Reliability rel, uint8_t channel = 0);
    // Kirim RPC SA-MP.
    void sendRpc(uint8_t rpcId, const BitStream& params, Reliability rel = kReliableOrdered, uint8_t channel = 0);

    uint32_t pingMs() const { return ping_; }

private:
    struct OutMsg {
        std::vector<uint8_t> data;
        int bits = 0;
        Reliability rel = kUnreliable;
        uint8_t channel = 0;
        uint16_t orderIndex = 0;
        bool split = false;
        uint16_t splitId = 0;
        uint32_t splitIndex = 0;
        uint32_t splitCount = 0;
        uint16_t number = 0;
        int64_t nextSend = 0;  // ms
        int sends = 0;
    };
    struct SplitBuf {
        std::vector<std::vector<uint8_t>> parts;
        std::vector<int> bits;
        uint32_t received = 0;
        Reliability rel = kUnreliable;
        uint8_t channel = 0;
        uint16_t orderIndex = 0;
        int64_t created = 0;
    };

    void log(const std::string& s);
    void sendRaw(const uint8_t* data, size_t len);  // terenkripsi
    void sendOpenRequest();
    bool openSocket();
    void sendQuery();  // paket query SA-MP ('i'), tidak terenkripsi
    void handleOffline(const uint8_t* data, size_t len);
    void handleDatagram(const uint8_t* data, size_t len);
    void handleMessage(Reliability rel, uint8_t channel, uint16_t orderIndex, std::vector<uint8_t> data, int bits);
    void deliver(const std::vector<uint8_t>& data, int bits);
    void handleInternal(const uint8_t* data, int bits);
    void queue(const uint8_t* data, int bits, Reliability rel, uint8_t channel);
    void flush();
    bool alreadyReceived(uint16_t number);
    void fail(const std::string& reason);
    static int64_t nowMs();

    LogFn log_;
    PacketFn onPacket_;
    ConnectedFn onConnected_;
    DisconnectFn onDisconnect_;

    int sock_ = -1;
    uint32_t serverAddr_ = 0;  // urutan jaringan
    uint16_t serverPort_ = 0;
    State state_ = State::Idle;
    uint16_t cookie_ = 0;
    int64_t nextOpenRequest_ = 0;
    int foreignLogged_ = 0;         // paket dari alamat selain server yang sudah dicatat
    bool haveCookie_ = false;       // server sudah memberi cookie
    int openStage_ = 0;             // cara sapa yang sedang dicoba (0..3)
    bool openKeyFirst_ = false;     // permintaan pertama berisi kunci, bukan 0
    bool queryFirst_ = false;       // query pembuka sudah dikirim
    bool queryAnswered_ = false;    // server membalas query (untuk diagnosa)
    bool sendErrorLogged_ = false;
    int openRequests_ = 0;
    int64_t lastReceive_ = 0;
    int64_t connectStart_ = 0;

    // keandalan - kirim
    uint16_t nextNumber_ = 0;
    uint16_t nextSplitId_ = 0;
    uint16_t orderedWrite_[32] = {};
    uint16_t sequencedWrite_[32] = {};
    std::deque<OutMsg> sendQueue_;
    std::map<uint16_t, OutMsg> resend_;  // menunggu ACK
    std::vector<uint16_t> acksToSend_;
    uint32_t ping_ = 300;
    int64_t lastPingSent_ = 0;

    // keandalan - terima
    uint16_t receivedBase_ = 0;
    std::vector<bool> receivedAhead_;  // indeks 0 = receivedBase_+1
    uint16_t orderedRead_[32] = {};
    std::map<uint16_t, std::pair<std::vector<uint8_t>, int>> orderedWait_[32];
    uint16_t sequencedRead_[32] = {};
    std::map<uint16_t, SplitBuf> splits_;
};

}  // namespace benyek::net
