#include "huffman.h"

#include <list>
#include <mutex>
#include <vector>

#include "samp_tables.h"

namespace benyek::net {

namespace {

struct Node {
    int left = -1, right = -1, parent = -1;
    uint32_t weight = 0;
    uint8_t value = 0;
};

struct Tree {
    std::vector<Node> nodes;
    int root = -1;
    std::vector<bool> codes[256];

    Tree() {
        nodes.reserve(512);
        std::list<int> sorted;
        // sisipkan sebelum node pertama yang bobotnya >= bobot node baru
        auto insert = [&](int idx) {
            for (auto it = sorted.begin(); it != sorted.end(); ++it) {
                if (nodes[static_cast<size_t>(*it)].weight >= nodes[static_cast<size_t>(idx)].weight) {
                    sorted.insert(it, idx);
                    return;
                }
            }
            sorted.push_back(idx);
        };
        for (int c = 0; c < 256; c++) {
            Node n;
            n.value = static_cast<uint8_t>(c);
            n.weight = kStringFrequencies[c] ? kStringFrequencies[c] : 1;
            nodes.push_back(n);
            insert(c);
        }
        for (;;) {
            int lesser = sorted.front();
            sorted.pop_front();
            int greater = sorted.front();
            sorted.pop_front();
            Node n;
            n.left = lesser;
            n.right = greater;
            n.weight = nodes[static_cast<size_t>(lesser)].weight + nodes[static_cast<size_t>(greater)].weight;
            nodes.push_back(n);
            int idx = static_cast<int>(nodes.size()) - 1;
            nodes[static_cast<size_t>(lesser)].parent = idx;
            nodes[static_cast<size_t>(greater)].parent = idx;
            if (sorted.empty()) {
                root = idx;
                break;
            }
            insert(idx);
        }
        for (int c = 0; c < 256; c++) {
            std::vector<bool> rev;
            int cur = c;
            while (cur != root) {
                int p = nodes[static_cast<size_t>(cur)].parent;
                rev.push_back(nodes[static_cast<size_t>(p)].left != cur);
                cur = p;
            }
            codes[c].assign(rev.rbegin(), rev.rend());
        }
    }
};

const Tree& tree() {
    static Tree t;
    return t;
}

}  // namespace

bool readCompressedString(BitStream& bs, std::string& out, size_t maxChars) {
    out.clear();
    uint16_t bits = 0;
    if (!bs.readCompressed(bits)) return false;
    if (bs.unreadBits() < bits) return false;
    const Tree& t = tree();
    int cur = t.root;
    uint32_t start = 0;
    uint32_t lastStarts[2] = {0, 0};  // bit awal dua huruf terakhir
    for (uint32_t i = 0; i < bits; i++) {
        bool b = false;
        bs.readBit(b);
        if (out.size() >= maxChars) continue;  // lewati sisanya
        if (cur == t.root) start = i;
        const Node& n = t.nodes[static_cast<size_t>(cur)];
        cur = b ? n.right : n.left;
        const Node& m = t.nodes[static_cast<size_t>(cur)];
        if (m.left < 0 && m.right < 0) {
            out.push_back(static_cast<char>(m.value));
            lastStarts[0] = lastStarts[1];
            lastStarts[1] = start;
            cur = t.root;
        }
    }
    // Sebagian server mengisi sisa byte terakhir dengan bit 0 (bukan awalan kode
    // panjang seperti RakNet). "000" = 'e', jadi teks yang berakhir "\n" mendapat
    // baris "e" palsu. Buang 'e' yang seluruhnya berasal dari <= 7 bit terakhir
    // tepat setelah baris baru.
    size_t n = out.size();
    size_t keep = n;
    for (int k = 1; k >= 0 && keep > 0 && n - keep < 2; --k) {
        if (out[keep - 1] != 'e' || lastStarts[k] + 7 < bits) break;
        --keep;
    }
    if (keep < n && keep > 0 && out[keep - 1] == '\n') out.resize(keep);
    return true;
}

void writeCompressedString(BitStream& bs, const std::string& s) {
    const Tree& t = tree();
    BitStream enc;
    for (unsigned char c : s) {
        for (bool b : t.codes[c]) enc.writeBit(b);
    }
    if (enc.bitsUsed() % 8 != 0) {
        size_t remaining = static_cast<size_t>(8 - enc.bitsUsed() % 8);
        for (int c = 0; c < 256; c++) {
            if (t.codes[c].size() > remaining) {
                for (size_t i = 0; i < remaining; i++) enc.writeBit(t.codes[c][i]);
                break;
            }
        }
    }
    bs.writeCompressed<uint16_t>(static_cast<uint16_t>(enc.bitsUsed()));
    bs.writeStream(enc, enc.bitsUsed());
}

}  // namespace benyek::net
