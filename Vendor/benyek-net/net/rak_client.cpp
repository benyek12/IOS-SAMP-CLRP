#include "../lua_host.h"
#include "rak_client.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstring>

#include "auth.h"
#include "samp_tables.h"

namespace benyek::net {

namespace {

constexpr uint16_t kCookieXor = 0x6969;        // SA-MP: cookie di-XOR dengan nilai ini
constexpr size_t kMaxDatagram = 540;           // MTU SA-MP 576 - header UDP/IP - 1 byte checksum
constexpr int64_t kConnectTimeoutMs = 15000;
constexpr int64_t kConnectedTimeoutMs = 20000;
constexpr size_t kMaxAhead = 4096;

bool isOrderedOrSequenced(uint8_t rel) {
    return rel == kUnreliableSequenced || rel == kReliableOrdered || rel == kReliableSequenced;
}

bool isReliable(uint8_t rel) {
    return rel == kReliable || rel == kReliableOrdered || rel == kReliableSequenced;
}

// a "lebih baru atau sama" dari b dalam hitungan 16-bit yang berputar
bool notOlder(uint16_t a, uint16_t b) { return static_cast<uint16_t>(a - b) < 0x8000; }

}  // namespace

RakClient::RakClient() = default;

RakClient::~RakClient() {
    if (sock_ >= 0) close(sock_);
}

int64_t RakClient::nowMs() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

void RakClient::log(const std::string& s) {
    if (log_) log_(s);
}

// Soket UDP baru (port asal baru).
bool RakClient::openSocket() {
    if (sock_ >= 0) close(sock_);
    sock_ = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock_ < 0) {
        log("socket gagal");
        return false;
    }
    fcntl(sock_, F_SETFL, fcntl(sock_, F_GETFL, 0) | O_NONBLOCK);
    sockaddr_in local{};
    local.sin_family = AF_INET;
    local.sin_addr.s_addr = INADDR_ANY;
    local.sin_port = 0;
    bind(sock_, reinterpret_cast<sockaddr*>(&local), sizeof local);
    return true;
}

bool RakClient::connect(const std::string& host, uint16_t port) {
    addrinfo hints{};
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_DGRAM;
    addrinfo* res = nullptr;
    if (getaddrinfo(host.c_str(), nullptr, &hints, &res) != 0 || !res) {
        log("alamat server tidak ditemukan: " + host);
        return false;
    }
    serverAddr_ = reinterpret_cast<sockaddr_in*>(res->ai_addr)->sin_addr.s_addr;
    freeaddrinfo(res);
    serverPort_ = port;

    if (!openSocket()) return false;

    // reset semua status
    state_ = State::OpenRequest;
    cookie_ = 0;
    openRequests_ = 0;
    nextNumber_ = 0;
    nextSplitId_ = 0;
    std::fill(std::begin(orderedWrite_), std::end(orderedWrite_), 0);
    std::fill(std::begin(sequencedWrite_), std::end(sequencedWrite_), 0);
    std::fill(std::begin(orderedRead_), std::end(orderedRead_), 0);
    std::fill(std::begin(sequencedRead_), std::end(sequencedRead_), 0);
    for (auto& m : orderedWait_) m.clear();
    sendQueue_.clear();
    resend_.clear();
    acksToSend_.clear();
    receivedBase_ = 0;
    receivedAhead_.clear();
    splits_.clear();
    connectStart_ = lastReceive_ = nowMs();
    nextOpenRequest_ = 0;
    queryFirst_ = false;
    queryAnswered_ = false;
    foreignLogged_ = 0;
    haveCookie_ = false;
    openStage_ = 0;
    openKeyFirst_ = false;
    sendErrorLogged_ = false;

    char ip[INET_ADDRSTRLEN] = {};
    in_addr a{};
    a.s_addr = serverAddr_;
    inet_ntop(AF_INET, &a, ip, sizeof ip);
    log(std::string("menyambung ke ") + ip + ":" + std::to_string(port));
    return true;
}

void RakClient::disconnect() {
    if (state_ == State::Connected) {
        uint8_t id = kIdDisconnectionNotification;
        queue(&id, 8, kReliableOrdered, 0);
        flush();
    }
    state_ = State::Disconnected;
}

void RakClient::fail(const std::string& reason) {
    if (state_ == State::Disconnected) return;
    state_ = State::Disconnected;
    log("putus: " + reason);
    if (onDisconnect_) onDisconnect_(reason);
}

void RakClient::sendRaw(const uint8_t* data, size_t len) {
    if (sock_ < 0 || len == 0) return;
    uint8_t out[1600];
    if (len + 1 > sizeof out) return;
    const uint8_t portMask = static_cast<uint8_t>(serverPort_ ^ 0xCC);
    uint8_t checksum = 0;
    for (size_t i = 0; i < len; i++) {
        uint8_t p = data[i];
        checksum ^= static_cast<uint8_t>(p & 0xAA);
        uint8_t c = kEncryptTable[p];
        if (((i + 1) & 1) == 0) c ^= portMask;
        out[i + 1] = c;
    }
    out[0] = checksum;
    sockaddr_in to{};
    to.sin_family = AF_INET;
    to.sin_addr.s_addr = serverAddr_;
    to.sin_port = htons(serverPort_);
    if (sendto(sock_, out, len + 1, 0, reinterpret_cast<sockaddr*>(&to), sizeof to) < 0 && !sendErrorLogged_) {
        sendErrorLogged_ = true;
        log(std::string("kirim paket gagal: ") + std::strerror(errno));
    }
}

// Query info SA-MP ("SAMP" + ip + port + 'i') dari soket yang sama dengan sambungan game.
// Banyak hosting memasang pelindung yang baru menerima permintaan sambungan dari alamat yang
// lebih dulu mengirim query (seperti yang selalu dilakukan browser server / launcher lain);
// tanpa itu permintaan sambungan dibuang diam-diam dan terlihat sebagai "server tidak menjawab".
void RakClient::sendQuery() {
    if (sock_ < 0) return;
    uint8_t q[11] = {'S', 'A', 'M', 'P'};
    std::memcpy(q + 4, &serverAddr_, 4);
    q[8] = static_cast<uint8_t>(serverPort_ & 0xFF);
    q[9] = static_cast<uint8_t>(serverPort_ >> 8);
    q[10] = 'i';
    sockaddr_in to{};
    to.sin_family = AF_INET;
    to.sin_addr.s_addr = serverAddr_;
    to.sin_port = htons(serverPort_);
    sendto(sock_, q, sizeof q, 0, reinterpret_cast<sockaddr*>(&to), sizeof to);
}

void RakClient::sendOpenRequest() {
    uint8_t c[3];
    // Sudah punya cookie: cookie XOR kunci. Belum: 0 (cara lama) atau kunci itu sendiri,
    // tergantung cara sapa yang sedang dicoba (lihat tick()).
    uint16_t v = haveCookie_ ? static_cast<uint16_t>(cookie_ ^ kCookieXor) : (openKeyFirst_ ? kCookieXor : 0);
    c[0] = kIdOpenConnectionRequest;
    c[1] = static_cast<uint8_t>(v & 0xFF);
    c[2] = static_cast<uint8_t>(v >> 8);
    sendRaw(c, 3);
    openRequests_++;
    nextOpenRequest_ = nowMs() + 1000;
}

void RakClient::tick() {
    if (sock_ < 0 || state_ == State::Idle || state_ == State::Disconnected) return;

    // terima semua datagram yang ada
    uint8_t buf[2048];
    for (;;) {
        sockaddr_in from{};
        socklen_t fl = sizeof from;
        ssize_t n = recvfrom(sock_, buf, sizeof buf, 0, reinterpret_cast<sockaddr*>(&from), &fl);
        if (n <= 0) break;
        if (from.sin_addr.s_addr != serverAddr_ || ntohs(from.sin_port) != serverPort_) {
            // Balasan dari alamat lain: hosting dengan pelindung/relay bisa menjawab permintaan
            // sambungan dari alamat atau port yang berbeda dari yang kita tuju. Client RakNet biasa
            // melanjutkan ke alamat pengirim balasan itu; lakukan hal yang sama saat masih menyapa.
            char ip[INET_ADDRSTRLEN] = {};
            inet_ntop(AF_INET, &from.sin_addr, ip, sizeof ip);
            const bool hello = state_ == State::OpenRequest && n <= 3 &&
                               (buf[0] == kIdOpenConnectionCookie || buf[0] == kIdOpenConnectionReply);
            if (foreignLogged_ < 5) {
                foreignLogged_++;
                log(std::string("paket dari alamat lain ") + ip + ":" + std::to_string(ntohs(from.sin_port)) + " (" +
                    std::to_string(n) + " byte, id " + std::to_string(buf[0]) + ")" + (hello ? ": dipakai sebagai alamat server" : ": diabaikan"));
            }
            if (!hello) continue;
            serverAddr_ = from.sin_addr.s_addr;
            serverPort_ = ntohs(from.sin_port);
        }
        if (n >= 11 && std::memcmp(buf, "SAMP", 4) == 0 && std::memcmp(buf + 4, &serverAddr_, 4) == 0) {
            // jawaban query kita: bukan paket game
            if (!queryAnswered_) {
                queryAnswered_ = true;
                log("server menjawab query");
            }
            continue;
        }
        lastReceive_ = nowMs();
        if (state_ == State::OpenRequest) {
            handleOffline(buf, static_cast<size_t>(n));
        } else if (n <= 3 && (buf[0] == kIdOpenConnectionCookie || buf[0] == kIdOpenConnectionReply ||
                              buf[0] == kIdConnectionAttemptFailed || buf[0] == kIdConnectionBanned ||
                              buf[0] == kIdNoFreeIncomingConnections)) {
            handleOffline(buf, static_cast<size_t>(n));
        } else {
            handleDatagram(buf, static_cast<size_t>(n));
        }
        if (state_ == State::Disconnected) return;
    }

    int64_t now = nowMs();
    if (state_ == State::OpenRequest) {
        if (now >= nextOpenRequest_) {
            if (openRequests_ >= 12) {
                fail(queryAnswered_ ? "server menjawab query tetapi menolak permintaan sambungan" : "server tidak menjawab");
                return;
            }
            // Server yang mendiamkan permintaan sambungan: coba empat cara sapa, 3 kali masing-masing,
            // dan catat cara mana yang dibalas.
            //   1: persis seperti versi lama (tanpa query, isi 0)
            //   2: soket baru, isi kunci
            //   3: query dulu, isi 0
            //   4: soket baru, query dulu, isi kunci
            if (!haveCookie_) {
                int stage = openRequests_ / 3;
                if (stage > 3) stage = 3;
                if (stage != openStage_) {
                    openStage_ = stage;
                    if (stage == 1 || stage == 3) openSocket();
                    openKeyFirst_ = stage == 1 || stage == 3;
                    log("permintaan sambungan belum dibalas, mencoba cara sapa " + std::to_string(stage + 1));
                }
                if (openStage_ >= 2) sendQuery();
            }
            sendOpenRequest();
        }
        return;
    }
    if (state_ != State::Connected && now - connectStart_ > kConnectTimeoutMs) {
        fail("waktu menyambung habis");
        return;
    }
    if (state_ == State::Connected && now - lastReceive_ > kConnectedTimeoutMs) {
        fail("tidak ada data dari server (timeout)");
        return;
    }
    if (state_ == State::Connected && now - lastPingSent_ > 3000) {
        lastPingSent_ = now;
        BitStream p;
        p.write<uint8_t>(kIdInternalPing);
        p.write<uint32_t>(static_cast<uint32_t>(now));
        queue(p.data(), p.bitsUsed(), kUnreliable, 0);
    }
    flush();
}

void RakClient::handleOffline(const uint8_t* data, size_t len) {
    switch (data[0]) {
        case kIdOpenConnectionCookie:
            if (len == 3 && state_ == State::OpenRequest) {
                cookie_ = static_cast<uint16_t>(data[1] | (data[2] << 8));
                if (!haveCookie_) log("cookie diterima (cara sapa " + std::to_string(openStage_ + 1) + ")");
                haveCookie_ = true;
                sendOpenRequest();
            }
            break;
        case kIdOpenConnectionReply:
            if (state_ == State::OpenRequest) {
                log("server menerima, minta sambungan");
                state_ = State::Requesting;
                connectStart_ = nowMs();
                uint8_t id = kIdConnectionRequest;
                queue(&id, 8, kReliable, 0);
                flush();
            }
            break;
        case kIdConnectionAttemptFailed:
            fail("sambungan ditolak server");
            break;
        case kIdConnectionBanned:
            fail("kamu diblokir dari server ini");
            break;
        case kIdNoFreeIncomingConnections:
            fail("server penuh");
            break;
        default:
            break;
    }
}

bool RakClient::alreadyReceived(uint16_t number) {
    uint16_t hole = static_cast<uint16_t>(number - receivedBase_);
    if (hole == 0) {
        receivedBase_++;
        while (!receivedAhead_.empty()) {
            bool got = receivedAhead_.front();
            receivedAhead_.erase(receivedAhead_.begin());
            if (!got) break;
            receivedBase_++;
        }
        return false;
    }
    if (hole >= 0x8000) return true;  // lebih tua dari yang sudah dihitung
    size_t idx = static_cast<size_t>(hole - 1);
    if (idx < receivedAhead_.size() && receivedAhead_[idx]) return true;
    if (idx >= kMaxAhead) {
        // lubang terlalu lebar (paket hilang permanen): geser jendela
        size_t shift = idx - kMaxAhead + 1;
        for (size_t i = 0; i < shift; i++) {
            if (!receivedAhead_.empty()) receivedAhead_.erase(receivedAhead_.begin());
            receivedBase_++;
        }
        idx -= shift;
    }
    if (receivedAhead_.size() <= idx) receivedAhead_.resize(idx + 1, false);
    receivedAhead_[idx] = true;
    return false;
}

void RakClient::handleDatagram(const uint8_t* data, size_t len) {
    if (len <= 1) return;
    BitStream bs(data, len);
    bool hasAcks = false;
    if (!bs.readBit(hasAcks)) return;
    if (hasAcks) {
        uint16_t count = 0;
        if (!bs.readCompressed(count)) return;
        int64_t now = nowMs();
        for (uint16_t i = 0; i < count; i++) {
            bool same = false;
            uint16_t mn = 0, mx = 0;
            if (!bs.readBit(same) || !bs.read(mn)) return;
            if (same) mx = mn;
            else if (!bs.read(mx)) return;
            for (uint32_t n = mn; n <= mx; n++) {
                auto it = resend_.find(static_cast<uint16_t>(n));
                if (it != resend_.end()) {
                    if (it->second.sends == 1) {
                        int64_t rtt = now - (it->second.nextSend - std::max<int64_t>(200, 2 * ping_ + 100));
                        if (rtt > 0 && rtt < 5000) ping_ = static_cast<uint32_t>((ping_ * 3 + rtt) / 4);
                    }
                    resend_.erase(it);
                }
            }
        }
    }

    while (bs.unreadBits() >= 16) {
        uint16_t number = 0;
        uint8_t rel = 0, channel = 0;
        uint16_t orderIndex = 0;
        bool split = false;
        uint16_t splitId = 0;
        uint32_t splitIndex = 0, splitCount = 0;
        uint16_t bits = 0;
        if (!bs.read(number)) break;
        if (!bs.readBits(&rel, 4, true)) break;
        if (isOrderedOrSequenced(rel)) {
            if (!bs.readBits(&channel, 5, true) || !bs.read(orderIndex)) break;
        }
        if (!bs.readBit(split)) break;
        if (split) {
            if (!bs.read(splitId) || !bs.readCompressed(splitIndex) || !bs.readCompressed(splitCount)) break;
        }
        if (!bs.readCompressed(bits) || bits == 0) break;
        std::vector<uint8_t> payload(static_cast<size_t>((bits + 7) >> 3));
        if (!bs.readAlignedBytes(payload.data(), payload.size())) break;

        if (isReliable(rel)) acksToSend_.push_back(number);
        if (alreadyReceived(number)) continue;

        if (split) {
            if (splitCount == 0 || splitCount > 4096 || splitIndex >= splitCount) continue;
            SplitBuf& sb = splits_[splitId];
            if (sb.parts.empty()) {
                sb.parts.resize(splitCount);
                sb.bits.assign(splitCount, 0);
                sb.rel = static_cast<Reliability>(rel);
                sb.channel = channel;
                sb.orderIndex = orderIndex;
                sb.created = nowMs();
            }
            if (sb.parts.size() != splitCount || !sb.parts[splitIndex].empty()) continue;
            sb.parts[splitIndex] = std::move(payload);
            sb.bits[splitIndex] = bits;
            sb.received++;
            if (sb.received == splitCount) {
                BitStream whole;
                for (uint32_t i = 0; i < splitCount; i++) whole.writeBits(sb.parts[i].data(), sb.bits[i], true);
                std::vector<uint8_t> all(whole.data(), whole.data() + whole.byteSize());
                int allBits = whole.bitsUsed();
                Reliability r = sb.rel;
                uint8_t ch = sb.channel;
                uint16_t oi = sb.orderIndex;
                splits_.erase(splitId);
                handleMessage(r, ch, oi, std::move(all), allBits);
            }
            continue;
        }
        handleMessage(static_cast<Reliability>(rel), channel, orderIndex, std::move(payload), bits);
        if (state_ == State::Disconnected) return;
    }

    // buang potongan split yang terlalu lama tidak lengkap
    int64_t now = nowMs();
    for (auto it = splits_.begin(); it != splits_.end();) {
        if (now - it->second.created > 30000) it = splits_.erase(it);
        else ++it;
    }
}

void RakClient::handleMessage(Reliability rel, uint8_t channel, uint16_t orderIndex, std::vector<uint8_t> data, int bits) {
    channel &= 31;
    if (rel == kReliableOrdered) {
        if (orderIndex == orderedRead_[channel]) {
            deliver(data, bits);
            orderedRead_[channel]++;
            auto& wait = orderedWait_[channel];
            for (auto it = wait.find(orderedRead_[channel]); it != wait.end(); it = wait.find(orderedRead_[channel])) {
                auto msg = std::move(it->second);
                wait.erase(it);
                deliver(msg.first, msg.second);
                orderedRead_[channel]++;
                if (state_ == State::Disconnected) return;
            }
        } else if (notOlder(orderIndex, orderedRead_[channel])) {
            orderedWait_[channel][orderIndex] = {std::move(data), bits};
        }
        return;
    }
    if (rel == kUnreliableSequenced || rel == kReliableSequenced) {
        if (notOlder(orderIndex, sequencedRead_[channel])) {
            sequencedRead_[channel] = static_cast<uint16_t>(orderIndex + 1);
            deliver(data, bits);
        }
        return;
    }
    deliver(data, bits);
}

void RakClient::deliver(const std::vector<uint8_t>& data, int bits) {
    if (data.empty() || bits < 8) return;
    switch (data[0]) {
        case kIdInternalPing:
        case kIdConnectedPong:
        case kIdAuthKey:
        case kIdConnectionRequestAccepted:
        case kIdDisconnectionNotification:
        case kIdConnectionBanned:
        case kIdInvalidPassword:
        case kIdNoFreeIncomingConnections:
        case kIdDetectLostConnections:
        case kIdConnectionAttemptFailed:
            handleInternal(data.data(), bits);
            return;
        default:
            if (onPacket_) onPacket_(data.data(), bits);
    }
}

void RakClient::handleInternal(const uint8_t* data, int bits) {
    BitStream bs(data, bits);
    uint8_t id = 0;
    bs.read(id);
    switch (id) {
        case kIdAuthKey: {
            uint8_t len = 0;
            bs.read(len);
            std::string key(len, '\0');
            if (len) bs.readBytes(&key[0], len);
            while (!key.empty() && key.back() == '\0') key.pop_back();
            if (key.empty()) {
                fail("server mengirim kunci auth kosong");
                return;
            }
            const std::string answer = authAnswer(key);
            BitStream out;
            out.write<uint8_t>(kIdAuthKey);
            out.write<uint8_t>(static_cast<uint8_t>(answer.size()));
            out.writeBytes(answer.data(), answer.size());
            queue(out.data(), out.bitsUsed(), kReliable, 0);
            state_ = State::Authenticating;
            log("kunci auth " + key + " dijawab");
            break;
        }
        case kIdConnectionRequestAccepted: {
            uint32_t addr = 0, token = 0;
            uint16_t port = 0, index = 0;
            if (!bs.read(addr) || !bs.read(port) || !bs.read(index) || !bs.read(token)) return;
            if (state_ == State::Connected) return;  // duplikat
            BitStream out;
            out.write<uint8_t>(kIdNewIncomingConnection);
            out.write<uint32_t>(serverAddr_);
            out.write<uint16_t>(serverPort_);
            queue(out.data(), out.bitsUsed(), kReliable, 0);
            state_ = State::Connected;
            lastPingSent_ = 0;
            log("tersambung, indeks pemain " + std::to_string(index));
            if (onConnected_) onConnected_(index, token);
            break;
        }
        case kIdInternalPing: {
            uint32_t sent = 0;
            if (!bs.read(sent)) return;
            BitStream out;
            out.write<uint8_t>(kIdConnectedPong);
            out.write<uint32_t>(sent);
            out.write<uint32_t>(static_cast<uint32_t>(nowMs()));
            queue(out.data(), out.bitsUsed(), kUnreliable, 0);
            break;
        }
        case kIdConnectedPong: {
            uint32_t sent = 0;
            if (!bs.read(sent)) return;
            uint32_t rtt = static_cast<uint32_t>(nowMs()) - sent;
            if (rtt < 10000) ping_ = (ping_ + rtt) / 2;
            break;
        }
        case kIdDisconnectionNotification:
            fail("server memutus sambungan");
            break;
        case kIdConnectionBanned:
            fail("kamu diblokir dari server ini");
            break;
        case kIdInvalidPassword:
            fail("password server salah");
            break;
        case kIdNoFreeIncomingConnections:
            fail("server penuh");
            break;
        case kIdConnectionAttemptFailed:
            fail("sambungan ditolak server");
            break;
        default:
            break;
    }
}

void RakClient::queue(const uint8_t* data, int bits, Reliability rel, uint8_t channel) {
    OutMsg m;
    m.data.assign(data, data + ((bits + 7) >> 3));
    m.bits = bits;
    m.rel = rel;
    m.channel = static_cast<uint8_t>(channel & 31);
    if (rel == kReliableOrdered) m.orderIndex = orderedWrite_[m.channel]++;
    else if (rel == kUnreliableSequenced || rel == kReliableSequenced) m.orderIndex = sequencedWrite_[m.channel]++;
    m.number = nextNumber_++;
    sendQueue_.push_back(std::move(m));
}

void RakClient::send(const BitStream& bs, Reliability rel, uint8_t channel) {
    if (state_ != State::Connected && state_ != State::Authenticating && state_ != State::Requesting) return;
    // paket game SA-MP (sinkron, id >= 200): script Lua (samp.events onSendPacket) boleh mengubah/membuang
    if (state_ == State::Connected && bs.bitsUsed() >= 8 && bs.data()[0] >= 200 && benyek::lua::active()) {
        BitStream p = bs;
        if (!benyek::lua::sendPacket(bs.data()[0], p)) return;
        queue(p.data(), p.bitsUsed(), rel, channel);
        return;
    }
    queue(bs.data(), bs.bitsUsed(), rel, channel);
}

void RakClient::sendRpc(uint8_t rpcId, const BitStream& paramsIn, Reliability rel, uint8_t channel) {
    // script Lua (samp.events onSendRpc: onSendChat, onSendCommand, onSendDialogResponse, ...)
    BitStream params = paramsIn;
    if (state_ == State::Connected && !benyek::lua::sendRpc(rpcId, params)) return;
    BitStream bs;
    bs.write<uint8_t>(kIdRpc);
    bs.write<uint8_t>(rpcId);
    bs.writeCompressed<uint32_t>(static_cast<uint32_t>(params.bitsUsed()));
    if (params.bitsUsed() > 0) bs.writeBits(params.data(), params.bitsUsed(), false);
    send(bs, rel, channel);
}

namespace {

void writeMessage(BitStream& dg, const uint8_t* data, int bits, uint16_t number, uint8_t rel, uint8_t channel,
                  uint16_t orderIndex) {
    dg.write<uint16_t>(number);
    dg.writeBits(&rel, 4, true);
    if (isOrderedOrSequenced(rel)) {
        dg.writeBits(&channel, 5, true);
        dg.write<uint16_t>(orderIndex);
    }
    dg.writeBit(false);  // client tidak pernah mengirim paket terpecah (server menolak)
    dg.writeCompressed<uint16_t>(static_cast<uint16_t>(bits));
    dg.writeAlignedBytes(data, static_cast<size_t>((bits + 7) >> 3));
}

size_t messageSize(int bits) { return 9 + static_cast<size_t>((bits + 7) >> 3); }

}  // namespace

void RakClient::flush() {
    int64_t now = nowMs();
    int64_t rto = std::max<int64_t>(200, 2 * static_cast<int64_t>(ping_) + 100);
    for (int guard = 0; guard < 64; guard++) {
        BitStream dg;
        bool any = false;
        if (!acksToSend_.empty()) {
            std::sort(acksToSend_.begin(), acksToSend_.end());
            acksToSend_.erase(std::unique(acksToSend_.begin(), acksToSend_.end()), acksToSend_.end());
            std::vector<std::pair<uint16_t, uint16_t>> ranges;
            for (uint16_t n : acksToSend_) {
                if (!ranges.empty() && ranges.back().second + 1 == n) ranges.back().second = n;
                else ranges.emplace_back(n, n);
            }
            if (ranges.size() > 100) ranges.resize(100);  // sisanya di datagram berikutnya
            dg.writeBit(true);
            dg.writeCompressed<uint16_t>(static_cast<uint16_t>(ranges.size()));
            size_t acked = 0;
            for (auto& r : ranges) {
                dg.writeBit(r.first == r.second);
                dg.write<uint16_t>(r.first);
                if (r.first != r.second) dg.write<uint16_t>(r.second);
                acked += static_cast<size_t>(r.second - r.first) + 1;
            }
            acksToSend_.erase(acksToSend_.begin(), acksToSend_.begin() + static_cast<long>(std::min(acked, acksToSend_.size())));
            any = true;
        } else {
            dg.writeBit(false);
        }

        // kirim ulang yang belum di-ACK
        for (auto& kv : resend_) {
            OutMsg& m = kv.second;
            if (m.nextSend > now) continue;
            if (dg.byteSize() + messageSize(m.bits) > kMaxDatagram) break;
            writeMessage(dg, m.data.data(), m.bits, m.number, m.rel, m.channel, m.orderIndex);
            m.nextSend = now + rto * std::min(m.sends + 1, 8);
            m.sends++;
            any = true;
        }
        // pesan baru
        while (!sendQueue_.empty()) {
            OutMsg& m = sendQueue_.front();
            if (dg.byteSize() + messageSize(m.bits) > kMaxDatagram) {
                if (dg.bitsUsed() <= 1) sendQueue_.pop_front();  // terlalu besar untuk satu datagram: buang
                break;
            }
            writeMessage(dg, m.data.data(), m.bits, m.number, m.rel, m.channel, m.orderIndex);
            any = true;
            if (isReliable(m.rel)) {
                m.nextSend = now + rto;
                m.sends = 1;
                resend_[m.number] = std::move(m);
            }
            sendQueue_.pop_front();
        }
        if (!any) break;
        sendRaw(dg.data(), dg.byteSize());
        bool moreDue = !acksToSend_.empty() || !sendQueue_.empty();
        if (!moreDue) break;
    }
    // terlalu banyak yang menggantung = sambungan rusak
    if (resend_.size() > 2000) fail("terlalu banyak paket tidak sampai");
}

}  // namespace benyek::net
