import Foundation

// Pembaca berkas peta yang hanya memakai Foundation, jadi bisa dites tanpa iPhone (tools/uji/tes-kota.sh).

/// Data dunia 3D yang sudah dibuka (dipakai bersama oleh tampilan 3D). Tidak diubah lagi setelah dimuat.
final class WorldData {
    let index: WorldIndex
    let img: ImgArchive
    let tex: TexSet
    let cols: ColLibrary
    init(index: WorldIndex, img: ImgArchive, tex: TexSet, cols: ColLibrary) {
        self.index = index; self.img = img; self.tex = tex; self.cols = cols
    }
}

struct MapZone: Codable {
    var name: String
    var boxes: [[Float]]  // x0, y0, x1, y1
}

enum MapDecode {
    enum Bad: LocalizedError {
        case txd
        var errorDescription: String? { "Gambar peta tidak bisa dibaca" }
    }

    /// samaps.txd -> piksel RGBA 1024x1024 (ubin 1 kiri atas, 2 kanan atas, 3 kiri bawah, 4 kanan bawah).
    static let sisiPeta = 1024
    static func samapsRGBA(_ d: Data) throws -> [UInt8] {
        let side = sisiPeta
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        var found = 0
        var o = 28  // TXD: header 12 + struct 12 + 4
        while o + 24 <= d.count {
            let type = d.u32(o), size = Int(d.u32(o + 4))   // jenis, ukuran, versi
            guard type == 0x15, o + 12 + size <= d.count else { break }
            let so = o + 24
            if so + 92 <= d.count {
                let name = String(decoding: d.subdata(in: so + 8..<so + 40).prefix { $0 != 0 }, as: UTF8.self)
                let w = Int(d.u16(so + 80)), h = Int(d.u16(so + 82))
                let len = Int(d.u32(so + 88))
                let four = d.subdata(in: so + 76..<so + 80)
                if name.hasPrefix("gtasamapbit"), let idx = Int(name.dropFirst(11)), (1...4).contains(idx),
                   w == 512, h == 512, four == Data("DXT1".utf8), so + 92 + len <= d.count, len >= w * h / 2 {
                    let ox = ((idx - 1) % 2) * 512, oy = ((idx - 1) / 2) * 512
                    dxt1(d, at: so + 92, w: w, h: h, into: &rgba, side: side, ox: ox, oy: oy)
                    found += 1
                }
            }
            o += 12 + size
        }
        guard found == 4 else { throw Bad.txd }
        return rgba
    }

    private static func dxt1(_ d: Data, at start: Int, w: Int, h: Int, into px: inout [UInt8], side: Int, ox: Int, oy: Int) {
        d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            var p = start
            var cols = [(UInt8, UInt8, UInt8)](repeating: (0, 0, 0), count: 4)
            func rgb(_ c: UInt16) -> (UInt8, UInt8, UInt8) {
                (UInt8((Int(c >> 11) & 31) * 255 / 31), UInt8((Int(c >> 5) & 63) * 255 / 63), UInt8((Int(c) & 31) * 255 / 31))
            }
            for by in stride(from: 0, to: h, by: 4) {
                for bx in stride(from: 0, to: w, by: 4) {
                    let c0 = UInt16(b[p]) | UInt16(b[p + 1]) << 8
                    let c1 = UInt16(b[p + 2]) | UInt16(b[p + 3]) << 8
                    let bits = UInt32(b[p + 4]) | UInt32(b[p + 5]) << 8 | UInt32(b[p + 6]) << 16 | UInt32(b[p + 7]) << 24
                    p += 8
                    let a = rgb(c0), z = rgb(c1)
                    cols[0] = a; cols[1] = z
                    if c0 > c1 {
                        cols[2] = (UInt8((2 * Int(a.0) + Int(z.0)) / 3), UInt8((2 * Int(a.1) + Int(z.1)) / 3), UInt8((2 * Int(a.2) + Int(z.2)) / 3))
                        cols[3] = (UInt8((Int(a.0) + 2 * Int(z.0)) / 3), UInt8((Int(a.1) + 2 * Int(z.1)) / 3), UInt8((Int(a.2) + 2 * Int(z.2)) / 3))
                    } else {
                        cols[2] = (UInt8((Int(a.0) + Int(z.0)) / 2), UInt8((Int(a.1) + Int(z.1)) / 2), UInt8((Int(a.2) + Int(z.2)) / 2))
                        cols[3] = (0, 0, 0)
                    }
                    for i in 0..<16 {
                        let c = cols[Int((bits >> (2 * UInt32(i))) & 3)]
                        let q = ((oy + by + i / 4) * side + ox + bx + i % 4) * 4
                        px[q] = c.0; px[q + 1] = c.1; px[q + 2] = c.2; px[q + 3] = 255
                    }
                }
            }
        }
    }

    /// Tabel MAIN dari american.gxt: JAMCRC kunci -> teks.
    static func gxt(_ d: Data) -> [UInt32: String] {
        guard d.count > 24, d.subdata(in: 4..<8) == Data("TABL".utf8) else { return [:] }
        let bits = Int(d.u16(2))
        let mainOff = Int(d.u32(12 + 8))
        guard mainOff + 8 < d.count, d.subdata(in: mainOff..<mainOff + 4) == Data("TKEY".utf8) else { return [:] }
        let keySize = Int(d.u32(mainOff + 4))
        let keys = mainOff + 8
        let datHead = keys + keySize
        guard datHead + 8 <= d.count, d.subdata(in: datHead..<datHead + 4) == Data("TDAT".utf8) else { return [:] }
        let dat = datHead + 8
        var out: [UInt32: String] = [:]
        for i in 0..<(keySize / 8) {
            let so = Int(d.u32(keys + i * 8)), crc = d.u32(keys + i * 8 + 4)
            var s = dat + so
            guard s >= 0, s < d.count else { continue }
            var str = ""
            if bits == 16 {
                while s + 1 < d.count { let ch = d.u16(s); if ch == 0 { break }; if let u = UnicodeScalar(ch) { str.unicodeScalars.append(u) }; s += 2 }
            } else {
                while s < d.count, d[s] != 0 { str.unicodeScalars.append(UnicodeScalar(d[s])); s += 1 }
            }
            out[crc] = str
        }
        return out
    }

    static func zones(_ d: Data, _ gxt: [UInt32: String]) -> [MapZone] {
        var groups: [(String, [[Float]])] = []
        var index: [String: Int] = [:]
        var inZone = false
        for raw in String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let t = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if t.isEmpty { continue }
            if t.lowercased() == "zone" { inZone = true; continue }
            if t.lowercased() == "end" { inZone = false; continue }
            guard inZone else { continue }
            let f = t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 10, let x1 = Float(f[2]), let y1 = Float(f[3]), let x2 = Float(f[5]), let y2 = Float(f[6]) else { continue }
            let label = f[9].uppercased()
            let box = [min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)]
            if let i = index[label] { groups[i].1.append(box) } else { index[label] = groups.count; groups.append((label, [box])) }
        }
        return groups.compactMap { label, boxes in
            guard let name = gxt[CRC32.of(label) ^ 0xFFFFFFFF] else { return nil }
            let clean = name.replacingOccurrences(of: "~[a-zA-Z]~", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            return clean.isEmpty ? nil : MapZone(name: clean, boxes: boxes)
        }
    }
}

// MARK: - byte dan CRC

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func of(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        d.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            for x in b { c = table[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFFFFFF
    }
    static func of(_ s: String) -> UInt32 { of(Data(s.utf8)) }
    /// Lanjutkan CRC berjalan (mulai dari 0xFFFFFFFF, hasil akhir di-XOR 0xFFFFFFFF).
    static func update(_ start: UInt32, _ b: UnsafeRawBufferPointer) -> UInt32 {
        var c = start
        for x in b { c = table[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) }
        return c
    }
}

extension Data {
    func u16(_ o: Int) -> UInt16 { UInt16(self[startIndex + o]) | UInt16(self[startIndex + o + 1]) << 8 }
    func u32(_ o: Int) -> UInt32 { UInt32(u16(o)) | UInt32(u16(o + 2)) << 16 }
    func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }
    /// Posisi terakhir urutan byte (relatif ke awal Data).
    func lastIndex(of pattern: [UInt8]) -> Int? {
        guard count >= pattern.count else { return nil }
        var i = count - pattern.count
        while i >= 0 {
            var ok = true
            for (k, b) in pattern.enumerated() where self[startIndex + i + k] != b { ok = false; break }
            if ok { return i }
            i -= 1
        }
        return nil
    }
}
