// BitStream yang kompatibel dengan format kabel RakNet 2.x (dipakai SA-MP).
// Ditulis sendiri oleh Benyek Store.
//
// Aturan format:
// - bit ditulis dari bit tertinggi (MSB) tiap byte;
// - nilai multi-byte ditulis little-endian (urutan byte memori arm/x86);
// - nilai bertipe 1 byte / kurang dari 8 bit "rata kanan";
// - "compressed": byte atas yang 0 diganti 1 bit (lihat writeCompressed).
#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <type_traits>
#include <vector>

namespace benyek::net {

class BitStream {
public:
    BitStream() = default;
    BitStream(const uint8_t* data, size_t bytes) : buf_(data, data + bytes), bitsUsed_(static_cast<int>(bytes * 8)) {}
    BitStream(const uint8_t* data, int bits)
        : buf_(data, data + ((bits + 7) >> 3)), bitsUsed_(bits) {}

    // ---------- tulis ----------
    void writeBits(const uint8_t* in, int bits, bool rightAligned = true);
    void writeBit(bool b);
    void writeBool(bool b) { writeBit(b); }

    template <class T>
    void write(T v) {
        static_assert(std::is_trivially_copyable<T>::value, "tipe sederhana saja");
        uint8_t tmp[sizeof(T)];
        std::memcpy(tmp, &v, sizeof(T));
        writeBits(tmp, static_cast<int>(sizeof(T) * 8), true);
    }
    void writeBytes(const void* p, size_t n) {
        if (n) writeBits(static_cast<const uint8_t*>(p), static_cast<int>(n * 8), true);
    }
    void alignWrite() { bitsUsed_ = (bitsUsed_ + 7) & ~7; ensure(bitsUsed_); }
    void writeAlignedBytes(const void* p, size_t n) {
        alignWrite();
        writeBytes(p, n);
    }
    // Nilai unsigned terkompresi (RakNet WriteCompressed, unsignedData = true).
    template <class T>
    void writeCompressed(T v) {
        static_assert(std::is_unsigned<T>::value, "unsigned saja");
        uint8_t tmp[sizeof(T)];
        std::memcpy(tmp, &v, sizeof(T));
        writeCompressedRaw(tmp, static_cast<int>(sizeof(T)));
    }
    // Salin `bits` bit pertama dari stream lain.
    void writeStream(const BitStream& other, int bits);
    // String dengan panjang 1 byte di depan (format SA-MP "DynStr8").
    void writeStr8(const std::string& s);
    // String dengan panjang 4 byte di depan (DynStr32).
    void writeStr32(const std::string& s);

    // ---------- baca ----------
    bool readBits(uint8_t* out, int bits, bool alignRight = true);
    bool readBit(bool& b);
    bool readBool(bool& b) { return readBit(b); }

    template <class T>
    bool read(T& v) {
        static_assert(std::is_trivially_copyable<T>::value, "tipe sederhana saja");
        uint8_t tmp[sizeof(T)];
        if (!readBits(tmp, static_cast<int>(sizeof(T) * 8), true)) return false;
        std::memcpy(&v, tmp, sizeof(T));
        return true;
    }
    bool readBytes(void* p, size_t n) {
        return n == 0 || readBits(static_cast<uint8_t*>(p), static_cast<int>(n * 8), true);
    }
    void alignRead() { readOffset_ = (readOffset_ + 7) & ~7; }
    bool readAlignedBytes(void* p, size_t n) {
        alignRead();
        return readBytes(p, n);
    }
    template <class T>
    bool readCompressed(T& v) {
        static_assert(std::is_unsigned<T>::value, "unsigned saja");
        uint8_t tmp[sizeof(T)] = {};
        if (!readCompressedRaw(tmp, static_cast<int>(sizeof(T)))) return false;
        std::memcpy(&v, tmp, sizeof(T));
        return true;
    }
    bool readStr8(std::string& s);
    bool readStr32(std::string& s);
    bool skipBits(int bits) {
        if (unreadBits() < bits) return false;
        readOffset_ += bits;
        return true;
    }

    // ---------- info ----------
    const uint8_t* data() const { return buf_.data(); }
    int bitsUsed() const { return bitsUsed_; }
    size_t byteSize() const { return static_cast<size_t>((bitsUsed_ + 7) >> 3); }
    int readOffset() const { return readOffset_; }
    void setReadOffset(int bits) { readOffset_ = bits; }
    // Tulisan berikutnya mulai dari bit ini (isi sesudahnya dianggap tidak dipakai), seperti
    // RakNet::BitStream::SetWriteOffset.
    void setWriteOffset(int bits) {
        bitsUsed_ = bits < 0 ? 0 : bits;
        ensure(bitsUsed_);
        if (readOffset_ > bitsUsed_) readOffset_ = bitsUsed_;
    }
    int unreadBits() const { return bitsUsed_ - readOffset_; }
    void reset() {
        buf_.clear();
        bitsUsed_ = 0;
        readOffset_ = 0;
    }

private:
    void ensure(int bits) {
        size_t need = static_cast<size_t>((bits + 7) >> 3);
        if (buf_.size() < need) buf_.resize(need, 0);
    }
    void writeCompressedRaw(const uint8_t* in, int size);
    bool readCompressedRaw(uint8_t* out, int size);

    std::vector<uint8_t> buf_;
    int bitsUsed_ = 0;
    int readOffset_ = 0;
};

}  // namespace benyek::net
