import Foundation
import simd

// Pembaca file GTA SA versi HP (paket SAMP CLRP yang sama dengan client Android):
// - IMG VER2 (texdb/gta3.img): model DFF dan penempatan biner (IPL "bnry")
// - DFF versi HP: geometri disimpan sebagai "native data" (atribut ala OpenGL ES), bukan daftar segitiga PC
// - database tekstur HP (texdb/gta3/gta3.txt + .toc + .dxt.dat): DXT1/DXT5/RGB565 dengan RLE per blok
// - gta.dat, IDE (objs/tobj/anim), IPL teks (inst)
// Semua koordinat di sini masih koordinat GTA (Z ke atas).

/// Baca sebagian file tanpa memuat semuanya (pread aman dipakai dari banyak thread).
final class RandomFile {
    let fd: Int32
    let size: Int64
    init?(_ url: URL) {
        fd = open(url.path, O_RDONLY)
        if fd < 0 { return nil }
        var st = stat()
        fstat(fd, &st)
        size = Int64(st.st_size)
    }
    deinit { if fd >= 0 { close(fd) } }
    func read(_ offset: Int64, _ count: Int) -> Data? {
        guard count > 0, offset >= 0, offset + Int64(count) <= size else { return nil }
        var d = Data(count: count)
        let n = d.withUnsafeMutableBytes { pread(fd, $0.baseAddress, count, off_t(offset)) }
        return n == count ? d : nil
    }
}

// MARK: - pembaca byte

struct ByteReader {
    let d: Data
    @inline(__always) func u8(_ o: Int) -> UInt8 { d[d.startIndex + o] }
    @inline(__always) func u16(_ o: Int) -> UInt16 { UInt16(u8(o)) | UInt16(u8(o + 1)) << 8 }
    @inline(__always) func i16(_ o: Int) -> Int16 { Int16(bitPattern: u16(o)) }
    @inline(__always) func u32(_ o: Int) -> UInt32 { UInt32(u16(o)) | UInt32(u16(o + 2)) << 16 }
    @inline(__always) func i32(_ o: Int) -> Int32 { Int32(bitPattern: u32(o)) }
    @inline(__always) func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }
    var count: Int { d.count }
}

// MARK: - IMG

final class ImgArchive {
    struct Item { let file: Int; let offset: Int64; let size: Int }
    let files: [RandomFile]
    private(set) var items: [String: Item] = [:]

    convenience init?(_ url: URL) { self.init([url]) }

    /// Beberapa arsip IMG dibaca sebagai satu. Nama yang sama: arsip pertama yang menang.
    init?(_ urls: [URL]) {
        var fs: [RandomFile] = []
        for url in urls {
            guard let f = RandomFile(url), let head = f.read(0, 8) else { continue }
            let h = ByteReader(d: head)
            guard head.prefix(4) == Data("VER2".utf8) else { continue }
            let n = Int(h.u32(4))
            guard n > 0, n < 200_000, let dir = f.read(8, n * 32) else { continue }
            let r = ByteReader(d: dir)
            let fi = fs.count
            fs.append(f)
            items.reserveCapacity(items.count + n)
            for i in 0..<n {
                let b = i * 32
                let off = Int64(r.u32(b)) * 2048
                let sz = Int(r.u16(b + 4)) * 2048
                var name = ""
                for k in 0..<24 {
                    let c = r.u8(b + 8 + k)
                    if c == 0 { break }
                    name.append(Character(UnicodeScalar(c)))
                }
                let key = name.lowercased()
                if items[key] == nil { items[key] = Item(file: fi, offset: off, size: sz) }
            }
        }
        guard !fs.isEmpty else { return nil }
        files = fs
    }

    /// Potongan mentah dari salah satu arsip (dipakai pembaca collision).
    func raw(_ it: Item, from: Int64 = 0, count: Int? = nil) -> Data? {
        let f = files[it.file]
        let start = it.offset + from
        guard start < f.size else { return nil }
        let n = min(count ?? (it.size - Int(from)), Int(f.size - start))
        return n > 0 ? f.read(start, n) : nil
    }

    func read(_ name: String) -> Data? {
        guard let it = items[name.lowercased()] else { return nil }
        return raw(it)
    }
}

// MARK: - tekstur
/// Beberapa database tekstur (gta3, gta_int, samp) dicari berurutan. Kunci hasil resolve diberi awalan nomor database.
final class TexSet {
    let dbs: [TexDB]
    init(_ dbs: [TexDB]) { self.dbs = dbs }

    func resolve(_ name: String, txd: String?) -> String? {
        // "nama_txd" di semua database dulu, baru nama saja, supaya nama umum tidak salah ambil dari database lain
        var cands: [String] = []
        if let txd, !txd.isEmpty { cands.append("\(name)_\(txd)") }
        cands.append(name)
        for c in cands {
            for (i, db) in dbs.enumerated() {
                if let k = db.resolve(c, txd: nil) { return "\(i)|\(k)" }
            }
        }
        return nil
    }

    func load(_ key: String) -> TexImage? {
        guard let bar = key.firstIndex(of: "|"), let i = Int(key[..<bar]), i < dbs.count else { return nil }
        return dbs[i].load(String(key[key.index(after: bar)...]))
    }
}


struct TexImage {
    enum Format { case dxt1, dxt5, rgb565 }
    let format: Format
    let width: Int
    let height: Int
    let mipCount: Int
    let data: [UInt8]       // semua mip berurutan
    let hasAlpha: Bool

    func mipSize(_ level: Int) -> (w: Int, h: Int, bytes: Int, rowBytes: Int) {
        let w = max(1, width >> level), h = max(1, height >> level)
        switch format {
        case .dxt1: let bw = max(1, (w + 3) / 4), bh = max(1, (h + 3) / 4); return (w, h, bw * bh * 8, bw * 8)
        case .dxt5: let bw = max(1, (w + 3) / 4), bh = max(1, (h + 3) / 4); return (w, h, bw * bh * 16, bw * 16)
        case .rgb565: return (w, h, w * h * 2, w * 2)
        }
    }
}

final class TexDB {
    private let dat: RandomFile
    private var offsets: [String: UInt32] = [:]
    private var alias: [String: String] = [:]
    private var alphaNames = Set<String>()

    init?(txt: Data, toc: Data, dat datURL: URL) {
        guard let f = RandomFile(datURL) else { return nil }
        dat = f
        let t = ByteReader(d: toc)
        let tocCount = toc.count / 4
        let lines = String(decoding: txt, as: UTF8.self).components(separatedBy: "\n")
        var i = 0
        for (li, raw) in lines.enumerated() where li > 0 {
            defer { i += 1 }
            guard i + 1 < tocCount else { break }
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            guard let q1 = line.firstIndex(of: "\""), let q2 = line[line.index(after: q1)...].firstIndex(of: "\"") else { continue }
            let name = String(line[line.index(after: q1)..<q2]).lowercased()
            if let r = line.range(of: "affiliate=") {
                let rest = line[r.upperBound...]
                let target = rest.prefix { $0 != "\"" && $0 != " " }
                if !target.isEmpty, alias[name] == nil { alias[name] = target.lowercased() }
                continue
            }
            if line.contains("alphamode=") { alphaNames.insert(name) }
            let off = t.u32((i + 1) * 4)
            if off != 0xFFFFFFFF, offsets[name] == nil { offsets[name] = off }
        }
    }

    /// Cari dengan "nama_txd" dulu (cara texdb membedakan nama kembar), lalu nama saja.
    func resolve(_ name: String, txd: String?) -> String? {
        var cands: [String] = []
        if let txd, !txd.isEmpty { cands.append("\(name)_\(txd)") }
        cands.append(name)
        for c in cands {
            var n = c
            for _ in 0..<4 {
                if offsets[n] != nil { return n }
                guard let a = alias[n] else { break }
                n = a
            }
        }
        return nil
    }

    func load(_ key: String) -> TexImage? {
        guard let off = offsets[key], let hd = dat.read(Int64(off), 16) else { return nil }
        let h = ByteReader(d: hd)
        let fmtCode = h.u8(2)
        let w = Int(h.u16(4))
        let hraw = h.u16(6)
        let hh = Int(hraw & 0x7FFF)
        let mips = (hraw & 0x8000) != 0
        let size = Int(h.u32(8))
        let esc = h.u32(12)
        guard w > 0, hh > 0, w <= 4096, hh <= 4096, size >= 4, size < 32 << 20,
              let payload = dat.read(Int64(off) + 16, size - 4) else { return nil }
        let format: TexImage.Format
        let unit: Int
        switch fmtCode {
        case 0xF0: format = .dxt1; unit = 8
        case 0xF3: format = .dxt5; unit = 16
        case 0x63: format = .rgb565; unit = 4
        default: return nil
        }
        var levels = 1
        if mips { var a = w, b = hh; while a > 1 || b > 1 { a = max(1, a / 2); b = max(1, b / 2); levels += 1 } }
        var expected = 0
        let probe = TexImage(format: format, width: w, height: hh, mipCount: levels, data: [], hasAlpha: false)
        for l in 0..<levels { expected += probe.mipSize(l).bytes }
        var bytes: [UInt8]
        if esc == 0 {
            bytes = [UInt8](payload)
        } else {
            bytes = Self.unRLE(payload, esc: UInt8(truncatingIfNeeded: esc), unit: unit, limit: expected + unit)
        }
        if bytes.count < expected { bytes += [UInt8](repeating: 0, count: expected - bytes.count) }
        if bytes.count > expected { bytes.removeLast(bytes.count - expected) }
        return TexImage(format: format, width: w, height: hh, mipCount: levels, data: bytes,
                        hasAlpha: format == .dxt5 || alphaNames.contains(key))
    }

    /// RLE per blok: [esc][jumlah][blok] = blok diulang; selain itu blok apa adanya.
    static func unRLE(_ p: Data, esc: UInt8, unit: Int, limit: Int) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(limit)
        p.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let s = raw.bindMemory(to: UInt8.self)
            var i = 0
            let n = s.count
            while i < n && out.count < limit {
                if s[i] == esc {
                    guard i + 2 + unit <= n else { break }
                    let c = Int(s[i + 1])
                    for _ in 0..<c { out.append(contentsOf: s[(i + 2)..<(i + 2 + unit)]) }
                    i += 2 + unit
                } else {
                    guard i + unit <= n else { break }
                    out.append(contentsOf: s[i..<(i + unit)])
                    i += unit
                }
            }
        }
        return out
    }
}

/// Buka DXT/565 jadi RGBA8 (untuk HP yang GPU-nya tidak mendukung BC). `level` = mip yang dibuka.
enum TexDecode {
    static func rgba(_ t: TexImage, level: Int) -> (w: Int, h: Int, pixels: [UInt8]) {
        var off = 0
        for l in 0..<level { off += t.mipSize(l).bytes }
        let m = t.mipSize(level)
        var out = [UInt8](repeating: 255, count: m.w * m.h * 4)
        t.data.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                switch t.format {
                case .rgb565:
                    for i in 0..<(m.w * m.h) {
                        let c = UInt16(src[off + i * 2]) | UInt16(src[off + i * 2 + 1]) << 8
                        let (r, g, b) = c565(c)
                        dst[i * 4] = r; dst[i * 4 + 1] = g; dst[i * 4 + 2] = b; dst[i * 4 + 3] = 255
                    }
                case .dxt1, .dxt5:
                    let bs = t.format == .dxt1 ? 8 : 16
                    let bw = max(1, (m.w + 3) / 4), bh = max(1, (m.h + 3) / 4)
                    var p = off
                    for by in 0..<bh {
                        for bx in 0..<bw {
                            decodeBlock(src, p, bs, dst, bx * 4, by * 4, m.w, m.h)
                            p += bs
                        }
                    }
                }
            }
        }
        return (m.w, m.h, out)
    }

    @inline(__always) static func c565(_ c: UInt16) -> (UInt8, UInt8, UInt8) {
        let r = UInt8((UInt32(c >> 11) & 31) * 255 / 31)
        let g = UInt8((UInt32(c >> 5) & 63) * 255 / 63)
        let b = UInt8((UInt32(c) & 31) * 255 / 31)
        return (r, g, b)
    }

    private static func decodeBlock(_ s: UnsafeBufferPointer<UInt8>, _ p: Int, _ bs: Int,
                                    _ d: UnsafeMutableBufferPointer<UInt8>, _ x0: Int, _ y0: Int, _ w: Int, _ h: Int) {
        let cp = bs == 16 ? p + 8 : p
        guard cp + 8 <= s.count else { return }
        let c0 = UInt16(s[cp]) | UInt16(s[cp + 1]) << 8
        let c1 = UInt16(s[cp + 2]) | UInt16(s[cp + 3]) << 8
        let idx = UInt32(s[cp + 4]) | UInt32(s[cp + 5]) << 8 | UInt32(s[cp + 6]) << 16 | UInt32(s[cp + 7]) << 24
        let a = c565(c0), b = c565(c1)
        var col = [(UInt8, UInt8, UInt8, UInt8)](repeating: (0, 0, 0, 255), count: 4)
        col[0] = (a.0, a.1, a.2, 255); col[1] = (b.0, b.1, b.2, 255)
        if bs == 16 || c0 > c1 {
            col[2] = (UInt8((2 * Int(a.0) + Int(b.0)) / 3), UInt8((2 * Int(a.1) + Int(b.1)) / 3), UInt8((2 * Int(a.2) + Int(b.2)) / 3), 255)
            col[3] = (UInt8((Int(a.0) + 2 * Int(b.0)) / 3), UInt8((Int(a.1) + 2 * Int(b.1)) / 3), UInt8((Int(a.2) + 2 * Int(b.2)) / 3), 255)
        } else {
            col[2] = (UInt8((Int(a.0) + Int(b.0)) / 2), UInt8((Int(a.1) + Int(b.1)) / 2), UInt8((Int(a.2) + Int(b.2)) / 2), 255)
            col[3] = (0, 0, 0, 0)
        }
        var alpha = [UInt8](repeating: 255, count: 8)
        var abits: UInt64 = 0
        if bs == 16 {
            let a0 = Int(s[p]), a1 = Int(s[p + 1])
            alpha[0] = UInt8(a0); alpha[1] = UInt8(a1)
            if a0 > a1 {
                for i in 0..<6 { alpha[2 + i] = UInt8(((6 - i) * a0 + (i + 1) * a1) / 7) }
            } else {
                for i in 0..<4 { alpha[2 + i] = UInt8(((4 - i) * a0 + (i + 1) * a1) / 5) }
                alpha[6] = 0; alpha[7] = 255
            }
            for k in 0..<6 { abits |= UInt64(s[p + 2 + k]) << (8 * UInt64(k)) }
        }
        for y in 0..<4 {
            let py = y0 + y
            if py >= h { break }
            for x in 0..<4 {
                let px = x0 + x
                if px >= w { continue }
                let k = Int((idx >> (2 * UInt32(y * 4 + x))) & 3)
                let c = col[k]
                let o = (py * w + px) * 4
                d[o] = c.0; d[o + 1] = c.1; d[o + 2] = c.2
                d[o + 3] = bs == 16 ? alpha[Int((abits >> (3 * UInt64(y * 4 + x))) & 7)] : c.3
            }
        }
    }
}

// MARK: - DFF versi HP

struct ModelMesh {
    struct Part { var material: Int; var indices: [UInt16] }
    struct Material { var texture: String?; var color: SIMD4<UInt8> }
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>]? = nil
    var uvs: [SIMD2<Float>]? = nil
    var colors: [SIMD4<UInt8>]? = nil
    var materials: [Material] = []
    var parts: [Part] = []
}

enum DFFReader {
    private static let containers: Set<UInt32> = [0x10, 0x0E, 0x1A, 0x0F, 0x08, 0x07, 0x06, 0x03, 0x14]
    private static let rwVersion: UInt32 = 0x1803FFFF

    /// Hasil: satu ModelMesh per atomik yang tampil, sudah dikalikan matriks frame-nya (koordinat model GTA).
    static func read(_ data: Data) -> [ModelMesh] { readNamed(data).meshes.map { $0.mesh } }

    /// Sama dengan `read`, ditambah nama frame tiap atomik dan posisi (koordinat model) semua frame bernama.
    static func readNamed(_ data: Data) -> (meshes: [(name: String, mesh: ModelMesh)], frames: [String: SIMD3<Float>]) {
        let r = ByteReader(d: data)
        let end = data.count
        var frames: [(rot: simd_float3x3, pos: SIMD3<Float>, parent: Int)] = []
        var frameNames: [String] = []
        struct Geo {
            var st: (flags: UInt16, ntri: Int, nvert: Int)?
            var mats: [ModelMesh.Material] = []
            var attrs: [(idx: UInt32, type: UInt32, norm: UInt32, count: UInt32, stride: UInt32, offset: UInt32)] = []
            var vo = 0, nv = 0, stride = 0
            var meshes: [(mat: Int, strip: Bool, at: Int, n: Int)] = []
        }
        var geos: [Geo] = []
        var atoms: [(frame: Int, geo: Int)] = []
        var last: UInt32 = 0
        var inTexture = false, inAtomic = false
        var p = 0
        var guardSteps = 0
        while p + 12 <= end && guardSteps < 200_000 {
            guardSteps += 1
            let t = r.u32(p), s = Int(r.u32(p + 4)), v = r.u32(p + 8)
            if v != rwVersion {
                guard let k = find(data, from: p + 1, end: end) else { break }
                p = k
                continue
            }
            let q = p + 12
            if containers.contains(t) {
                last = t
                if t == 0x0F { geos.append(Geo()) }
                if t == 0x07, !geos.isEmpty { geos[geos.count - 1].mats.append(.init(texture: nil, color: SIMD4(255, 255, 255, 255))) }
                if t == 0x06 { inTexture = true }
                if t == 0x14 { inAtomic = true }
                p = q
                continue
            }
            switch t {
            case 0x01:
                if last == 0x0E, q + 4 <= end {
                    let nf = Int(r.u32(q))
                    for i in 0..<min(nf, 512) {
                        let b = q + 4 + 56 * i
                        guard b + 56 <= end else { break }
                        let m = simd_float3x3(SIMD3(r.f32(b), r.f32(b + 4), r.f32(b + 8)),
                                              SIMD3(r.f32(b + 12), r.f32(b + 16), r.f32(b + 20)),
                                              SIMD3(r.f32(b + 24), r.f32(b + 28), r.f32(b + 32)))
                        frames.append((m, SIMD3(r.f32(b + 36), r.f32(b + 40), r.f32(b + 44)), Int(r.i32(b + 48))))
                    }
                } else if last == 0x0F, !geos.isEmpty, geos[geos.count - 1].st == nil, q + 16 <= end {
                    geos[geos.count - 1].st = (r.u16(q), Int(r.i32(q + 4)), Int(r.i32(q + 8)))
                } else if last == 0x07, !geos.isEmpty, !geos[geos.count - 1].mats.isEmpty, q + 8 <= end {
                    let c = SIMD4(r.u8(q + 4), r.u8(q + 5), r.u8(q + 6), r.u8(q + 7))
                    geos[geos.count - 1].mats[geos[geos.count - 1].mats.count - 1].color = c
                } else if last == 0x14, inAtomic, q + 8 <= end {
                    atoms.append((Int(r.i32(q)), Int(r.i32(q + 4))))
                    inAtomic = false
                }
                last = 0
                p = q + s
            case 0x02:
                if inTexture, !geos.isEmpty, !geos[geos.count - 1].mats.isEmpty {
                    var name = ""
                    var k = q
                    while k < min(q + s, end) {
                        let c = r.u8(k)
                        if c == 0 { break }
                        name.append(Character(UnicodeScalar(c)))
                        k += 1
                    }
                    geos[geos.count - 1].mats[geos[geos.count - 1].mats.count - 1].texture = name.lowercased()
                    inTexture = false
                }
                p = q + s
            case 0x253F2FE:
                var name = ""
                var k = q
                while k < min(q + s, end) {
                    let c = r.u8(k)
                    if c == 0 { break }
                    name.append(Character(UnicodeScalar(c)))
                    k += 1
                }
                frameNames.append(name.lowercased())
                p = q + s
            case 0x510:
                guard !geos.isEmpty, let st = geos[geos.count - 1].st, q + 4 <= end else { p = q + s; break }
                let na = Int(r.u32(q))
                guard na > 0, na < 16, q + 4 + 24 * na <= end else { p = q + s; break }
                var at: [(UInt32, UInt32, UInt32, UInt32, UInt32, UInt32)] = []
                for i in 0..<na {
                    let b = q + 4 + 24 * i
                    at.append((r.u32(b), r.u32(b + 4), r.u32(b + 8), r.u32(b + 12), r.u32(b + 16), r.u32(b + 20)))
                }
                let stride = Int(at[0].4)
                geos[geos.count - 1].attrs = at.map { (idx: $0.0, type: $0.1, norm: $0.2, count: $0.3, stride: $0.4, offset: $0.5) }
                geos[geos.count - 1].vo = q + 4 + 24 * na
                geos[geos.count - 1].nv = st.nvert
                geos[geos.count - 1].stride = stride
                p = q + 4 + 24 * na + st.nvert * stride
            case 0x50E:
                guard !geos.isEmpty, q + 12 <= end else { p = q + s; break }
                let strip = r.u32(q) == 1
                let nm = Int(r.u32(q + 4))
                var k = q + 12
                for _ in 0..<min(nm, 256) {
                    guard k + 8 <= end else { break }
                    let ni = Int(r.u32(k)), mi = Int(r.u32(k + 4))
                    k += 8
                    guard k + 2 * ni <= end else { break }
                    geos[geos.count - 1].meshes.append((mi, strip, k, ni))
                    k += 2 * ni
                }
                p = k
            default:
                p = q + s
            }
        }

        // posisi gabungan setiap frame (untuk dummy roda, kursi, dll.)
        var framePos: [String: SIMD3<Float>] = [:]
        for i in frames.indices where i < frameNames.count {
            var pos = SIMD3<Float>(repeating: 0)
            var f = i, hops = 0
            while f >= 0 && f < frames.count && hops < 32 {
                pos = frames[f].rot * pos + frames[f].pos
                f = frames[f].parent
                hops += 1
            }
            if framePos[frameNames[i]] == nil { framePos[frameNames[i]] = pos }
        }
        var out: [(name: String, mesh: ModelMesh)] = []
        for a in atoms {
            guard a.geo >= 0, a.geo < geos.count, a.frame >= 0, a.frame < frames.count else { continue }
            if a.frame < frameNames.count {
                let n = frameNames[a.frame]
                if n.hasSuffix("_dam") || n.hasSuffix("_vlo") || n.contains("_l1") || n.contains("_l2") { continue }
            }
            let g = geos[a.geo]
            guard !g.attrs.isEmpty, g.nv > 0, g.stride > 0, g.vo + g.nv * g.stride <= end else { continue }
            // matriks gabungan frame (anak dikali induk)
            var rot = matrix_identity_float3x3
            var pos = SIMD3<Float>(repeating: 0)
            var f = a.frame
            var hops = 0
            while f >= 0 && f < frames.count && hops < 32 {
                let fr = frames[f]
                // titik = right*x + up*y + at*z + pos (simd_float3x3 menerima kolom)
                let R = fr.rot
                pos = R * pos + fr.pos
                rot = R * rot
                f = fr.parent
                hops += 1
            }
            var m = ModelMesh()
            m.materials = g.mats
            m.positions.reserveCapacity(g.nv)
            var hasN = false, hasUV = false, hasC = false
            for at in g.attrs { if at.idx == 2 { hasN = true }; if at.idx == 1 { hasUV = true }; if at.idx == 3 { hasC = true } }
            if hasN { m.normals = [] }
            if hasUV { m.uvs = [] }
            if hasC { m.colors = [] }
            for i in 0..<g.nv {
                let b = g.vo + i * g.stride
                for at in g.attrs {
                    let o = b + Int(at.offset)
                    switch at.idx {
                    case 0:
                        let v = SIMD3(r.f32(o), r.f32(o + 4), r.f32(o + 8))
                        m.positions.append(rot * v + pos)
                    case 1:
                        if at.type == 3 { m.uvs?.append(SIMD2(Float(r.i16(o)) / 512, Float(r.i16(o + 2)) / 512)) }
                        else if at.type == 0 { m.uvs?.append(SIMD2(r.f32(o), r.f32(o + 4))) }
                        else { m.uvs?.append(.zero) }
                    case 2:
                        if at.type == 1 {
                            let n = SIMD3(Float(Int8(bitPattern: r.u8(o))), Float(Int8(bitPattern: r.u8(o + 1))), Float(Int8(bitPattern: r.u8(o + 2)))) / 127
                            m.normals?.append(simd_normalize(rot * n))
                        } else if at.type == 0 {
                            m.normals?.append(simd_normalize(rot * SIMD3(r.f32(o), r.f32(o + 4), r.f32(o + 8))))
                        } else { m.normals?.append(SIMD3(0, 0, 1)) }
                    case 3:
                        m.colors?.append(SIMD4(r.u8(o), r.u8(o + 1), r.u8(o + 2), r.u8(o + 3)))
                    default: break
                    }
                }
            }
            let nv = UInt16(clamping: m.positions.count)
            for mesh in g.meshes where mesh.n >= 3 {
                var idx: [UInt16] = []
                idx.reserveCapacity(mesh.n * 3)
                if mesh.strip {
                    for i in 0..<(mesh.n - 2) {
                        let a0 = r.u16(mesh.at + 2 * i), a1 = r.u16(mesh.at + 2 * i + 2), a2 = r.u16(mesh.at + 2 * i + 4)
                        if a0 == a1 || a1 == a2 || a0 == a2 || a0 >= nv || a1 >= nv || a2 >= nv { continue }
                        if i % 2 == 0 { idx += [a0, a1, a2] } else { idx += [a1, a0, a2] }
                    }
                } else {
                    for i in 0..<(mesh.n / 3) {
                        let a0 = r.u16(mesh.at + 6 * i), a1 = r.u16(mesh.at + 6 * i + 2), a2 = r.u16(mesh.at + 6 * i + 4)
                        if a0 >= nv || a1 >= nv || a2 >= nv { continue }
                        idx += [a0, a1, a2]
                    }
                }
                if !idx.isEmpty { m.parts.append(.init(material: mesh.mat, indices: idx)) }
            }
            if !m.parts.isEmpty { out.append((a.frame < frameNames.count ? frameNames[a.frame] : "", m)) }
        }
        return (out, framePos)
    }

    private static func find(_ d: Data, from: Int, end: Int) -> Int? {
        let pat: [UInt8] = [0xFF, 0xFF, 0x03, 0x18]
        var i = max(from + 8, 8)
        while i + 4 <= end {
            if d[d.startIndex + i] == pat[0] && d[d.startIndex + i + 1] == pat[1] && d[d.startIndex + i + 2] == pat[2] && d[d.startIndex + i + 3] == pat[3] {
                return i - 8
            }
            i += 1
        }
        return nil
    }
}

// MARK: - peta (IDE + IPL)

struct WorldModel {
    let name: String
    let txd: String
    let drawDist: Float
    var isLOD: Bool { name.hasPrefix("lod") }
}

struct WorldInstance {
    let model: Int32
    let area: Int32
    let pos: SIMD3<Float>
    let rot: simd_quatf      // sudah dibalik seperti aturan IPL SA
    var lod: Int32           // indeks global instance LOD, -1 kalau tidak ada
}

final class WorldIndex {
    private(set) var models: [Int32: WorldModel] = [:]
    private(set) var instances: [WorldInstance] = []
    private(set) var childRange: [Float] = []      // untuk instance LOD: jarak pandang terjauh anak-anaknya
    let cellSize: Float = 100
    private(set) var cells: [Int64: [Int32]] = [:]

    static func cellKey(_ x: Int32, _ y: Int32) -> Int64 { Int64(x) << 32 | Int64(UInt32(bitPattern: y)) }

    func addIDE(_ text: String) {
        var sec = ""
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            var line = String(raw)
            if let h = line.firstIndex(of: "#") { line = String(line[..<h]) }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line == "end" { sec = ""; continue }
            if !line.contains(",") && !line.contains(" ") { sec = line.lowercased(); continue }
            guard sec == "objs" || sec == "tobj" || sec == "anim" else { continue }
            let p = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count >= 4, let id = Int32(p[0]) else { continue }
            let ddIndex = sec == "anim" ? 4 : 3
            guard p.count > ddIndex, let dd = Float(p[ddIndex]) else { continue }
            models[id] = WorldModel(name: p[1].lowercased(), txd: p[2].lowercased(), drawDist: dd)
        }
    }

    /// IPL teks; kembalikan indeks global instance pertamanya (untuk menyambung LOD dari IPL biner).
    @discardableResult
    func addIPL(_ text: String) -> (first: Int, count: Int) {
        let first = instances.count
        var local: [Int32] = []
        var sec = ""
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            var line = String(raw)
            if let h = line.firstIndex(of: "#") { line = String(line[..<h]) }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line == "end" { sec = ""; continue }
            if !line.contains(",") { sec = line.lowercased(); continue }
            guard sec == "inst" else { continue }
            let p = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count >= 10, let id = Int32(p[0]), let area = Int32(p[2]),
                  let x = Float(p[3]), let y = Float(p[4]), let z = Float(p[5]),
                  let qx = Float(p[6]), let qy = Float(p[7]), let qz = Float(p[8]), let qw = Float(p[9]) else { continue }
            let lod = p.count > 10 ? Int32(p[10]) ?? -1 : -1
            local.append(lod)
            instances.append(WorldInstance(model: id, area: area & 0xFF, pos: SIMD3(x, y, z),
                                           rot: simd_quatf(ix: -qx, iy: -qy, iz: -qz, r: qw), lod: -1))
        }
        for (i, l) in local.enumerated() where l >= 0 && Int(l) < local.count {
            instances[first + i].lod = Int32(first + Int(l))
        }
        return (first, local.count)
    }

    /// IPL biner dari IMG ("bnry"); `parentFirst` = indeks awal IPL teks induknya (untuk LOD).
    func addBinaryIPL(_ d: Data, parentFirst: Int?, parentCount: Int) {
        let r = ByteReader(d: d)
        guard d.count >= 76, d.prefix(4) == Data("bnry".utf8) else { return }
        let n = Int(r.i32(4)), io = Int(r.i32(0x1C))
        guard n > 0, io >= 0, io + n * 40 <= d.count else { return }
        for j in 0..<n {
            let b = io + 40 * j
            let lod = r.i32(b + 36)
            var g: Int32 = -1
            if let pf = parentFirst, lod >= 0, Int(lod) < parentCount { g = Int32(pf + Int(lod)) }
            instances.append(WorldInstance(model: r.i32(b + 28), area: r.i32(b + 32) & 0xFF,
                                           pos: SIMD3(r.f32(b), r.f32(b + 4), r.f32(b + 8)),
                                           rot: simd_quatf(ix: -r.f32(b + 12), iy: -r.f32(b + 16), iz: -r.f32(b + 20), r: r.f32(b + 24)),
                                           lod: g))
        }
    }

    func finish() {
        childRange = [Float](repeating: 0, count: instances.count)
        for inst in instances where inst.lod >= 0 && Int(inst.lod) < instances.count {
            let dd = min(models[inst.model]?.drawDist ?? 150, 300)
            childRange[Int(inst.lod)] = max(childRange[Int(inst.lod)], dd)
        }
        cells.removeAll()
        for (i, inst) in instances.enumerated() {
            guard models[inst.model] != nil else { continue }
            let k = Self.cellKey(Int32((inst.pos.x / cellSize).rounded(.down)), Int32((inst.pos.y / cellSize).rounded(.down)))
            cells[k, default: []].append(Int32(i))
        }
    }

    /// Indeks instance di sekitar titik (persegi radius r).
    func around(_ x: Float, _ y: Float, radius: Float) -> [Int32] {
        let x0 = Int32(((x - radius) / cellSize).rounded(.down)), x1 = Int32(((x + radius) / cellSize).rounded(.down))
        let y0 = Int32(((y - radius) / cellSize).rounded(.down)), y1 = Int32(((y + radius) / cellSize).rounded(.down))
        var out: [Int32] = []
        for cx in x0...x1 { for cy in y0...y1 { if let c = cells[Self.cellKey(cx, cy)] { out += c } } }
        return out
    }
}

// MARK: - tabrakan (COL2/COL3 di dalam IMG, sama dengan versi PC)

struct ColModel {
    var verts: [SIMD3<Float>] = []
    var faces: [SIMD3<UInt16>] = []
    var boxes: [(min: SIMD3<Float>, max: SIMD3<Float>)] = []
}

final class ColLibrary {
    private let img: ImgArchive
    private var where_: [String: (item: ImgArchive.Item, offset: Int64, size: Int)] = [:]

    init(img: ImgArchive) {
        self.img = img
        for (name, it) in img.items where name.hasSuffix(".col") {
            guard let d = img.raw(it) else { continue }
            let r = ByteReader(d: d)
            var p = 0
            while p + 32 <= d.count {
                let tag = d.subdata(in: (d.startIndex + p)..<(d.startIndex + p + 4))
                guard tag == Data("COL2".utf8) || tag == Data("COL3".utf8) || tag == Data("COLL".utf8) || tag == Data("COL4".utf8) else { break }
                let size = Int(r.u32(p + 4))
                if tag != Data("COLL".utf8) {
                    var nm = ""
                    for k in 0..<22 {
                        let c = r.u8(p + 8 + k)
                        if c == 0 { break }
                        nm.append(Character(UnicodeScalar(c)))
                    }
                    let key = nm.lowercased()
                    if where_[key] == nil { where_[key] = (it, Int64(p), size + 8) }
                }
                p += 8 + size
            }
        }
    }

    var count: Int { where_.count }

    func load(_ name: String) -> ColModel? {
        guard let w = where_[name], let d = img.raw(w.item, from: w.offset, count: w.size), d.count >= 120 else { return nil }
        let r = ByteReader(d: d)
        let base = 4
        let nb = Int(r.u16(74)), nf = Int(r.u16(76))
        let ob = Int(r.u32(88)), ov = Int(r.u32(96)), of = Int(r.u32(100))
        var m = ColModel()
        var maxIdx = -1
        if nf > 0 && base + of + nf * 8 <= d.count {
            m.faces.reserveCapacity(nf)
            for i in 0..<nf {
                let o = base + of + 8 * i
                let f = SIMD3(r.u16(o), r.u16(o + 2), r.u16(o + 4))
                m.faces.append(f)
                maxIdx = max(maxIdx, Int(max(f.x, max(f.y, f.z))))
            }
        }
        if maxIdx >= 0 && base + ov + (maxIdx + 1) * 6 <= d.count {
            m.verts.reserveCapacity(maxIdx + 1)
            for i in 0...maxIdx {
                let o = base + ov + 6 * i
                m.verts.append(SIMD3(Float(r.i16(o)), Float(r.i16(o + 2)), Float(r.i16(o + 4))) / 128)
            }
        } else {
            m.faces.removeAll()
        }
        if nb > 0 && base + ob + nb * 28 <= d.count {
            for i in 0..<nb {
                let o = base + ob + 28 * i
                m.boxes.append((SIMD3(r.f32(o), r.f32(o + 4), r.f32(o + 8)), SIMD3(r.f32(o + 12), r.f32(o + 16), r.f32(o + 20))))
            }
        }
        return m
    }
}
