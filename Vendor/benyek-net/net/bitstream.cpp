#include "bitstream.h"

namespace benyek::net {

void BitStream::writeBits(const uint8_t* in, int bits, bool rightAligned) {
    if (bits <= 0) return;
    ensure(bitsUsed_ + bits);
    int offset = 0;
    while (bits > 0) {
        uint8_t byte = in[offset];
        if (bits < 8 && rightAligned) byte = static_cast<uint8_t>(byte << (8 - bits));
        int mod = bitsUsed_ & 7;
        size_t idx = static_cast<size_t>(bitsUsed_ >> 3);
        if (mod == 0) {
            buf_[idx] = byte;
        } else {
            buf_[idx] |= static_cast<uint8_t>(byte >> mod);
            if (8 - mod < bits) buf_[idx + 1] = static_cast<uint8_t>(byte << (8 - mod));
        }
        bitsUsed_ += bits >= 8 ? 8 : bits;
        bits -= 8;
        offset++;
    }
}

void BitStream::writeBit(bool b) {
    ensure(bitsUsed_ + 1);
    if (b) buf_[static_cast<size_t>(bitsUsed_ >> 3)] |= static_cast<uint8_t>(0x80 >> (bitsUsed_ & 7));
    else buf_[static_cast<size_t>(bitsUsed_ >> 3)] &= static_cast<uint8_t>(~(0x80 >> (bitsUsed_ & 7)));
    bitsUsed_++;
}

void BitStream::writeCompressedRaw(const uint8_t* in, int size) {
    int cur = size - 1;
    while (cur > 0) {
        if (in[cur] == 0) {
            writeBit(true);
        } else {
            writeBit(false);
            writeBits(in, (cur + 1) << 3, true);
            return;
        }
        cur--;
    }
    if ((in[cur] & 0xF0) == 0) {
        writeBit(true);
        writeBits(in + cur, 4, true);
    } else {
        writeBit(false);
        writeBits(in + cur, 8, true);
    }
}

void BitStream::writeStream(const BitStream& other, int bits) {
    BitStream src(other.data(), other.bitsUsed());
    for (int i = 0; i < bits; i++) {
        bool b = false;
        src.readBit(b);
        writeBit(b);
    }
}

void BitStream::writeStr8(const std::string& s) {
    size_t n = s.size() > 255 ? 255 : s.size();
    write<uint8_t>(static_cast<uint8_t>(n));
    writeBytes(s.data(), n);
}

void BitStream::writeStr32(const std::string& s) {
    write<uint32_t>(static_cast<uint32_t>(s.size()));
    writeBytes(s.data(), s.size());
}

bool BitStream::readBits(uint8_t* out, int bits, bool alignRight) {
    if (bits <= 0) return false;
    if (unreadBits() < bits) return false;
    std::memset(out, 0, static_cast<size_t>((bits + 7) >> 3));
    int mod = readOffset_ & 7;
    int offset = 0;
    while (bits > 0) {
        size_t idx = static_cast<size_t>(readOffset_ >> 3);
        out[offset] |= static_cast<uint8_t>(buf_[idx] << mod);
        if (mod > 0 && bits > 8 - mod) out[offset] |= static_cast<uint8_t>(buf_[idx + 1] >> (8 - mod));
        bits -= 8;
        if (bits < 0) {
            if (alignRight) out[offset] = static_cast<uint8_t>(out[offset] >> -bits);
            readOffset_ += 8 + bits;
        } else {
            readOffset_ += 8;
        }
        offset++;
    }
    return true;
}

bool BitStream::readBit(bool& b) {
    if (unreadBits() < 1) return false;
    b = (buf_[static_cast<size_t>(readOffset_ >> 3)] & (0x80 >> (readOffset_ & 7))) != 0;
    readOffset_++;
    return true;
}

bool BitStream::readCompressedRaw(uint8_t* out, int size) {
    int cur = size - 1;
    while (cur > 0) {
        bool b;
        if (!readBit(b)) return false;
        if (b) {
            out[cur] = 0;
            cur--;
        } else {
            return readBits(out, (cur + 1) << 3, true);
        }
    }
    bool b;
    if (!readBit(b)) return false;
    if (b) return readBits(out + cur, 4, true);
    return readBits(out + cur, 8, true);
}

bool BitStream::readStr8(std::string& s) {
    uint8_t n;
    if (!read(n)) return false;
    s.resize(n);
    return readBytes(&s[0], n);
}

bool BitStream::readStr32(std::string& s) {
    uint32_t n;
    if (!read(n) || n > 65536) return false;
    s.resize(n);
    return readBytes(&s[0], n);
}

}  // namespace benyek::net
