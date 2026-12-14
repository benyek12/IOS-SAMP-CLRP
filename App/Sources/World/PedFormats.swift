import Foundation
import simd

// MARK: - Model karakter (DFF ber-tulang, versi HP)

/// Karakter GTA SA: kerangka tulang dari daftar frame, mesh dengan bobot tulang per titik.
/// Titik mesh ada di "ruang mesh" (sumbu-x ke atas); matriks invers dari plugin skin membawanya
/// ke ruang tiap tulang, jadi posisi akhir = dunia(tulang) * invers(tulang) * titik.
struct PedModel {
    struct Bone {
        var boneId: Int32      // id HAnim (sama dengan id di file animasi)
        var parent: Int        // indeks frame induk, -1 untuk akar
        var rot: simd_quatf    // rotasi lokal saat diam (bind)
        var pos: SIMD3<Float>  // posisi lokal saat diam
    }
    var frames: [Bone] = []
    /// Urutan node HAnim -> indeks frame. Indeks tulang di titik mesh memakai urutan ini.
    var nodeFrames: [Int] = []
    var inverseBind: [simd_float4x4] = []
    var mesh = ModelMesh()
    var weights: [SIMD4<Float>] = []
    var bones: [SIMD4<UInt16>] = []
}

enum PedReader {
    private static let rwVersion: UInt32 = 0x1803FFFF

    static func read(_ data: Data) -> PedModel? {
        let r = ByteReader(d: data)
        let end = data.count
        guard end > 24 else { return nil }
        var out = PedModel()

        // --- daftar frame (0x0E) beserta ekstensinya (nama & HAnim)
        guard let fl = find(r, 0x0E, from: 0, end: end) else { return nil }
        let fs = fl + 12
        guard r.u32(fs) == 1, fs + 16 <= end else { return nil }
        let nf = Int(r.u32(fs + 12))
        guard nf > 1, nf < 256, fs + 16 + 56 * nf <= end else { return nil }
        for i in 0..<nf {
            let b = fs + 16 + 56 * i
            let m = simd_float3x3(SIMD3(r.f32(b), r.f32(b + 4), r.f32(b + 8)),
                                  SIMD3(r.f32(b + 12), r.f32(b + 16), r.f32(b + 20)),
                                  SIMD3(r.f32(b + 24), r.f32(b + 28), r.f32(b + 32)))
            out.frames.append(.init(boneId: -1, parent: Int(r.i32(b + 48)), rot: simd_quatf(Self.orthonormal(m)),
                                    pos: SIMD3(r.f32(b + 36), r.f32(b + 40), r.f32(b + 44))))
        }
        var p = fs + 12 + Int(r.u32(fs + 4))
        var hanimNodes: [Int32] = []
        for i in 0..<nf {
            guard p + 12 <= end, r.u32(p) == 0x03 else { break }
            let s = Int(r.u32(p + 4))
            var k = p + 12
            let ke = min(end, k + s)
            while k + 12 <= ke {
                let t = r.u32(k), cs = Int(r.u32(k + 4))
                if t == 0x11E, k + 24 <= ke {
                    out.frames[i].boneId = r.i32(k + 16)
                    let n = Int(r.u32(k + 20))
                    if n > 0, n < 256, k + 32 + 12 * n <= ke {
                        hanimNodes = (0..<n).map { r.i32(k + 32 + 12 * $0) }
                    }
                }
                k += 12 + cs
            }
            p += 12 + s
        }
        guard !hanimNodes.isEmpty else { return nil }
        var byId: [Int32: Int] = [:]
        for (i, f) in out.frames.enumerated() where f.boneId >= 0 { byId[f.boneId] = i }
        out.nodeFrames = hanimNodes.map { byId[$0] ?? 0 }

        // --- geometri pertama
        guard let g = find(r, 0x0F, from: p, end: end) else { return nil }
        let gst = g + 12
        guard r.u32(gst) == 1 else { return nil }
        let nv = Int(r.i32(gst + 12 + 8))
        guard nv > 0, nv < 65000 else { return nil }
        // skin versi PC (model custom 0.3.DL): titik langsung di struktur geometri
        let gss = Int(r.u32(gst + 4))
        let isPC = r.u8(gst + 15) == 0 && gss > 16
        var pcTris: [(a: UInt16, b: UInt16, c: UInt16, mat: Int)] = []
        if isPC {
            let v = r.u32(8)
            let lib = ((v >> 14) & 0x3FF00) + 0x30000 | ((v >> 16) & 0x3F)
            guard let pc = DFFReader.pcGeometry(r, gst + 12, min(end, gst + 12 + gss), flags: r.u16(gst + 12),
                                                ntri: Int(r.i32(gst + 16)), nvert: nv, lib: lib) else { return nil }
            out.mesh.positions = pc.pos
            out.mesh.normals = pc.nrm
            out.mesh.uvs = pc.uv
            pcTris = pc.tris
        }
        var q = gst + 12 + Int(r.u32(gst + 4))
        // materi
        if let ml = find(r, 0x08, from: q, end: min(end, q + 64)) {
            let mle = ml + 12 + Int(r.u32(ml + 4))
            var k = ml + 12 + 12 + Int(r.u32(ml + 16))
            while k + 12 <= mle, r.u32(k) == 0x07 {
                let ms = Int(r.u32(k + 4))
                var mat = ModelMesh.Material(texture: nil, color: SIMD4(255, 255, 255, 255))
                let st = k + 12
                if r.u32(st) == 1, st + 20 <= end {
                    mat.color = SIMD4(r.u8(st + 16), r.u8(st + 17), r.u8(st + 18), r.u8(st + 19))
                }
                if let tx = find(r, 0x06, from: st, end: min(end, k + 12 + ms)), let nm = find(r, 0x02, from: tx + 12, end: min(end, k + 12 + ms)) {
                    mat.texture = string(r, nm + 12, Int(r.u32(nm + 4)))
                }
                out.mesh.materials.append(mat)
                k += 12 + ms
            }
            q = mle
        }
        let ge = g + 12 + Int(r.u32(g + 4))
        // ekstensi geometri: 0x50E mesh, 0x510 titik, 0x116 skin
        guard let ext = find(r, 0x03, from: q, end: ge) else { return nil }
        var k = ext + 12
        let ee = min(ge, k + Int(r.u32(ext + 4)))
        while k + 12 <= ee {
            let t = r.u32(k), cs = Int(r.u32(k + 4)), c = k + 12
            switch t {
            case 0x510:
                let na = Int(r.u32(c))
                guard na > 0, na < 16, c + 4 + 24 * na <= end else { break }
                let attrs = (0..<na).map { i -> (idx: UInt32, type: UInt32, norm: UInt32, count: UInt32, stride: Int, offset: Int) in
                    let b = c + 4 + 24 * i
                    return (r.u32(b), r.u32(b + 4), r.u32(b + 8), r.u32(b + 12), Int(r.u32(b + 16)), Int(r.u32(b + 20)))
                }
                let stride = attrs[0].stride
                let vo = c + 4 + 24 * na
                guard stride > 0, vo + nv * stride <= end else { break }
                var hasUV = false, hasN = false
                for at in attrs { if at.idx == 1 { hasUV = true }; if at.idx == 2 { hasN = true } }
                out.mesh.uvs = hasUV ? [] : nil
                out.mesh.normals = hasN ? [] : nil
                out.mesh.positions.reserveCapacity(nv)
                out.weights.reserveCapacity(nv)
                out.bones.reserveCapacity(nv)
                for i in 0..<nv {
                    let b = vo + i * stride
                    var w = SIMD4<Float>(1, 0, 0, 0)
                    var bi = SIMD4<UInt16>(0, 0, 0, 0)
                    for at in attrs {
                        let o = b + at.offset
                        switch at.idx {
                        case 0: out.mesh.positions.append(SIMD3(r.f32(o), r.f32(o + 4), r.f32(o + 8)))
                        case 1:
                            if at.type == 3 { out.mesh.uvs?.append(SIMD2(Float(r.i16(o)) / 512, Float(r.i16(o + 2)) / 512)) }
                            else if at.type == 0 { out.mesh.uvs?.append(SIMD2(r.f32(o), r.f32(o + 4))) }
                            else { out.mesh.uvs?.append(.zero) }
                        case 2:
                            if at.type == 1 {
                                let n = SIMD3(Float(Int8(bitPattern: r.u8(o))), Float(Int8(bitPattern: r.u8(o + 1))), Float(Int8(bitPattern: r.u8(o + 2))))
                                out.mesh.normals?.append(simd_length(n) > 0 ? simd_normalize(n) : SIMD3(0, 0, 1))
                            } else if at.type == 0 {
                                out.mesh.normals?.append(SIMD3(r.f32(o), r.f32(o + 4), r.f32(o + 8)))
                            } else { out.mesh.normals?.append(SIMD3(0, 0, 1)) }
                        case 4:
                            switch at.type {
                            case 4: w = SIMD4(Float(r.u16(o)), Float(r.u16(o + 2)), Float(r.u16(o + 4)), Float(r.u16(o + 6))) / 65535
                            case 2: w = SIMD4(Float(r.u8(o)), Float(r.u8(o + 1)), Float(r.u8(o + 2)), Float(r.u8(o + 3))) / 255
                            case 0: w = SIMD4(r.f32(o), r.f32(o + 4), r.f32(o + 8), r.f32(o + 12))
                            default: break
                            }
                        case 5:
                            if at.type == 2 {
                                bi = SIMD4(UInt16(r.u8(o)), UInt16(r.u8(o + 1)), UInt16(r.u8(o + 2)), UInt16(r.u8(o + 3)))
                            } else if at.type == 4 || at.type == 3 {
                                bi = SIMD4(r.u16(o), r.u16(o + 2), r.u16(o + 4), r.u16(o + 6))
                            }
                        default: break
                        }
                    }
                    let nb = UInt16(max(1, hanimNodes.count))
                    for j in 0..<4 where bi[j] >= nb { bi[j] = 0; w[j] = 0 }
                    let sum = w.x + w.y + w.z + w.w
                    if sum > 0.001 { w /= sum } else { w = SIMD4(1, 0, 0, 0) }
                    out.weights.append(w)
                    out.bones.append(bi)
                }
            case 0x50E:
                guard c + 12 <= end else { break }
                let strip = r.u32(c) == 1
                let nm = Int(r.u32(c + 4))
                var m = c + 12
                let nvv = UInt16(clamping: nv)
                let isz = isPC ? 4 : 2
                func at(_ i: Int) -> UInt16 { isPC ? UInt16(clamping: r.u32(m + 4 * i)) : r.u16(m + 2 * i) }
                for _ in 0..<min(nm, 64) {
                    guard m + 8 <= end else { break }
                    let ni = Int(r.u32(m)), mi = Int(r.u32(m + 4))
                    m += 8
                    guard m + isz * ni <= end else { break }
                    var idx: [UInt16] = []
                    idx.reserveCapacity(ni * 3)
                    if strip {
                        if ni >= 3 {
                            for i in 0..<(ni - 2) {
                                let a0 = at(i), a1 = at(i + 1), a2 = at(i + 2)
                                if a0 == a1 || a1 == a2 || a0 == a2 || a0 >= nvv || a1 >= nvv || a2 >= nvv { continue }
                                if i % 2 == 0 { idx += [a0, a1, a2] } else { idx += [a1, a0, a2] }
                            }
                        }
                    } else {
                        for i in 0..<(ni / 3) {
                            let a0 = at(3 * i), a1 = at(3 * i + 1), a2 = at(3 * i + 2)
                            if a0 >= nvv || a1 >= nvv || a2 >= nvv { continue }
                            idx += [a0, a1, a2]
                        }
                    }
                    if !idx.isEmpty { out.mesh.parts.append(.init(material: mi, indices: idx)) }
                    m += isz * ni
                }
            case 0x116 where isPC:
                // versi PC: u8 jumlah tulang, u8 tulang dipakai, u8 bobot maks, pad, daftar tulang dipakai,
                // indeks tulang 4 per titik, bobot 4 float per titik, lalu matriks invers per tulang
                let nbn = Int(r.u8(c)), used = Int(r.u8(c + 1))
                var s = c + 4 + used
                guard nbn > 0, s + nv * 20 <= end else { break }
                let nb = UInt16(max(1, hanimNodes.count))
                out.weights.reserveCapacity(nv)
                out.bones.reserveCapacity(nv)
                for i in 0..<nv {
                    var bi = SIMD4(UInt16(r.u8(s + 4 * i)), UInt16(r.u8(s + 4 * i + 1)), UInt16(r.u8(s + 4 * i + 2)), UInt16(r.u8(s + 4 * i + 3)))
                    let wo = s + nv * 4 + 16 * i
                    var w = SIMD4(r.f32(wo), r.f32(wo + 4), r.f32(wo + 8), r.f32(wo + 12))
                    for j in 0..<4 where bi[j] >= nb || !w[j].isFinite || w[j] < 0 { bi[j] = 0; w[j] = 0 }
                    let sum = w.x + w.y + w.z + w.w
                    if sum > 0.001 { w /= sum } else { w = SIMD4(1, 0, 0, 0) }
                    out.weights.append(w)
                    out.bones.append(bi)
                }
                s += nv * 20
                let old = used == 0   // format lama: 0xDEADDEAD sebelum tiap matriks
                for _ in 0..<nbn {
                    if old { s += 4 }
                    guard s + 64 <= end else { break }
                    let b = s
                    func col(_ o: Int, _ w: Float) -> SIMD4<Float> { SIMD4(r.f32(b + o), r.f32(b + o + 4), r.f32(b + o + 8), w) }
                    out.inverseBind.append(simd_float4x4(columns: (col(0, 0), col(16, 0), col(32, 0), col(48, 1))))
                    s += 64
                }
            case 0x116:
                // versi HP: [struct 0x01] u32 ?, u32 jumlah tulang, lalu matriks 4x4 per tulang
                var s = c
                if r.u32(s) == 1, r.u32(s + 8) == rwVersion { s += 12 }
                let n = Int(r.u32(s + 4))
                guard n > 0, n < 256, s + 8 + 64 * n <= end else { break }
                for i in 0..<n {
                    let b = s + 8 + 64 * i
                    func col(_ o: Int, _ w: Float) -> SIMD4<Float> { SIMD4(r.f32(b + o), r.f32(b + o + 4), r.f32(b + o + 8), w) }
                    out.inverseBind.append(simd_float4x4(columns: (col(0, 0), col(16, 0), col(32, 0), col(48, 1))))
                }
            default: break
            }
            k += 12 + cs
        }
        if isPC && out.mesh.parts.isEmpty {
            var byMat: [Int: [UInt16]] = [:]
            for t in pcTris where Int(t.a) < nv && Int(t.b) < nv && Int(t.c) < nv { byMat[t.mat, default: []] += [t.a, t.b, t.c] }
            for k in byMat.keys.sorted() { out.mesh.parts.append(.init(material: k, indices: byMat[k]!)) }
        }
        guard !out.mesh.positions.isEmpty, out.weights.count == out.mesh.positions.count, !out.mesh.parts.isEmpty else { return nil }
        // tulang tanpa matriks invers: hitung dari pose diam
        if out.inverseBind.count < hanimNodes.count {
            let world = bindWorld(out.frames)
            while out.inverseBind.count < hanimNodes.count {
                out.inverseBind.append(world[out.nodeFrames[out.inverseBind.count]].inverse)
            }
        }
        return out
    }

    static func bindWorld(_ frames: [PedModel.Bone]) -> [simd_float4x4] {
        var w = [simd_float4x4](repeating: matrix_identity_float4x4, count: frames.count)
        for (i, f) in frames.enumerated() {
            var m = simd_float4x4(f.rot)
            m.columns.3 = SIMD4(f.pos, 1)
            w[i] = f.parent >= 0 && f.parent < i ? w[f.parent] * m : m
        }
        return w
    }

    private static func orthonormal(_ m: simd_float3x3) -> simd_float3x3 {
        var x = m.columns.0, y = m.columns.1
        if simd_length(x) < 1e-5 || simd_length(y) < 1e-5 { return matrix_identity_float3x3 }
        x = simd_normalize(x)
        y = simd_normalize(y - x * simd_dot(x, y))
        let z = simd_cross(x, y)
        return simd_float3x3(x, y, z)
    }

    private static func string(_ r: ByteReader, _ at: Int, _ max: Int) -> String {
        var s = ""
        var k = at
        while k < at + max && k < r.d.count {
            let c = r.u8(k)
            if c == 0 { break }
            s.append(Character(UnicodeScalar(c)))
            k += 1
        }
        return s.lowercased()
    }

    /// Cari chunk RW dengan tipe tertentu mulai dari `from`.
    private static func find(_ r: ByteReader, _ type: UInt32, from: Int, end: Int) -> Int? {
        var p = max(0, from)
        while p + 12 <= end {
            if r.u32(p) == type && r.u32(p + 8) == rwVersion { return p }
            p += 1
        }
        return nil
    }
}

// MARK: - Animasi (IFP ANP3)

final class PedAnim {
    struct Track {
        var times: [Float]
        var rots: [simd_quatf]
        var trans: [SIMD3<Float>]?
    }
    let duration: Float
    let tracks: [Int32: Track]
    /// Kecepatan maju alami (m/s) dari gerak akar; 0 untuk animasi diam.
    let speed: Float

    init(duration: Float, tracks: [Int32: Track]) {
        self.duration = max(duration, 0.001)
        self.tracks = tracks
        if let root = tracks[0], let t = root.trans, t.count > 1, duration > 0.05 {
            speed = abs(t[t.count - 1].y - t[0].y) / duration
        } else {
            speed = 0
        }
    }

    func sample(_ tr: Track, _ t: Float) -> (simd_quatf, SIMD3<Float>?) {
        let n = tr.times.count
        if n == 1 || t <= tr.times[0] { return (tr.rots[0], tr.trans?[0]) }
        if t >= tr.times[n - 1] { return (tr.rots[n - 1], tr.trans?[n - 1]) }
        var lo = 0, hi = n - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if tr.times[mid] <= t { lo = mid } else { hi = mid }
        }
        let span = tr.times[hi] - tr.times[lo]
        let f = span > 0 ? (t - tr.times[lo]) / span : 0
        let a = tr.rots[lo]
        var b = tr.rots[hi]
        if simd_dot(a.vector, b.vector) < 0 { b = simd_quatf(vector: -b.vector) }
        var p: SIMD3<Float>?
        if let tt = tr.trans { p = tt[lo] + (tt[hi] - tt[lo]) * f }
        return (simd_slerp(a, b, f), p)
    }
}

/// File animasi ped.ifp: dibaca daftar namanya dulu, animasi dibuka saat dibutuhkan.
final class AnimLibrary {
    private let data: Data
    private var offsets: [String: Int] = [:]
    private var lower: [String: String] = [:]
    private var cache: [String: PedAnim] = [:]
    private let lock = NSLock()

    init?(_ data: Data) {
        guard data.count > 40, data.prefix(4) == Data("ANP3".utf8) else { return nil }
        self.data = data
        let r = ByteReader(d: data)
        let na = Int(r.u32(32))
        var p = 36
        for _ in 0..<min(na, 4000) {
            guard p + 36 <= data.count else { break }
            let name = Self.name(r, p)
            let nobj = Int(r.u32(p + 24))
            offsets[name] = p
            lower[name.lowercased()] = name
            p += 36
            for _ in 0..<nobj {
                guard p + 36 <= data.count else { return }
                let ft = r.u32(p + 24), nfr = Int(r.u32(p + 28))
                p += 36 + nfr * (ft == 4 ? 16 : ft == 2 ? 16 : 10)
            }
        }
        if offsets.isEmpty { return nil }
    }

    func has(_ name: String) -> Bool { offsets[name] != nil }

    /// Nama asli di file untuk nama dari server (huruf besar/kecil diabaikan).
    func find(_ name: String) -> String? { offsets[name] != nil ? name : lower[name.lowercased()] }

    func anim(_ name: String) -> PedAnim? {
        lock.lock(); defer { lock.unlock() }
        if let a = cache[name] { return a }
        guard let start = offsets[name] else { return nil }
        let r = ByteReader(d: data)
        let nobj = Int(r.u32(start + 24))
        var p = start + 36
        var tracks: [Int32: PedAnim.Track] = [:]
        var duration: Float = 0
        for _ in 0..<nobj {
            guard p + 36 <= data.count else { break }
            let ft = r.u32(p + 24), nfr = Int(r.u32(p + 28)), bid = r.i32(p + 32)
            p += 36
            let sz = ft == 4 || ft == 2 ? 16 : 10
            guard nfr > 0, p + nfr * sz <= data.count else { p += nfr * sz; continue }
            var tr = PedAnim.Track(times: [], rots: [], trans: sz == 16 ? [] : nil)
            tr.times.reserveCapacity(nfr)
            tr.rots.reserveCapacity(nfr)
            for i in 0..<nfr {
                let b = p + i * sz
                let q = simd_quatf(ix: Float(r.i16(b)) / 4096, iy: Float(r.i16(b + 2)) / 4096, iz: Float(r.i16(b + 4)) / 4096, r: Float(r.i16(b + 6)) / 4096)
                tr.rots.append(simd_length(q.vector) > 0.0001 ? simd_normalize(q) : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
                tr.times.append(Float(r.i16(b + 8)) / 60)
                if sz == 16 { tr.trans?.append(SIMD3(Float(r.i16(b + 10)), Float(r.i16(b + 12)), Float(r.i16(b + 14))) / 1024) }
            }
            duration = max(duration, tr.times.last ?? 0)
            tracks[bid] = tr
            p += nfr * sz
        }
        let a = PedAnim(duration: duration, tracks: tracks)
        cache[name] = a
        return a
    }

    private static func name(_ r: ByteReader, _ p: Int) -> String {
        var s = ""
        for i in 0..<24 {
            let c = r.u8(p + i)
            if c == 0 { break }
            s.append(Character(UnicodeScalar(c)))
        }
        return s.lowercased()
    }
}

// MARK: - Daftar skin (peds.ide)

struct PedCatalog {
    struct Entry { var model: String; var txd: String; var animGroup: String }
    var skins: [Int: Entry] = [:]

    mutating func add(_ text: String) {
        var inPeds = false
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if line.isEmpty { continue }
            let low = line.lowercased()
            if low == "peds" { inPeds = true; continue }
            if low == "end" { inPeds = false; continue }
            guard inPeds else { continue }
            let p = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard p.count >= 6, let id = Int(p[0]), p[1] != "null" else { continue }
            skins[id] = Entry(model: p[1], txd: p[2], animGroup: p[5])
        }
    }

    func entry(_ skin: Int) -> Entry? {
        if let e = skins[skin] { return e }
        return skins[7] ?? skins.values.first
    }
}

/// Set animasi jalan untuk satu kelompok gaya jalan GTA (kolom animGroup di peds.ide).
struct PedMoveSet {
    var idle: String, walk: String, run: String, sprint: String

    static func forGroup(_ g: String) -> PedMoveSet {
        switch g {
        case "woman", "busywoman", "jogwoman", "sexywoman", "pro":
            let walk = g == "sexywoman" ? "woman_walksexy" : g == "pro" ? "woman_walkpro" : g == "busywoman" ? "woman_walkbusy" : "woman_walknorm"
            return .init(idle: "woman_idlestance", walk: walk, run: g == "sexywoman" ? "woman_runsexy" : "woman_run", sprint: "woman_runpanic")
        case "oldwoman":
            return .init(idle: "woman_idlestance", walk: "woman_walkold", run: "woman_runfatold", sprint: "woman_runfatold")
        case "oldfatwoman", "fatwoman":
            return .init(idle: "woman_idlestance", walk: "woman_walkfatold", run: "woman_runfatold", sprint: "woman_runfatold")
        case "fatman":
            return .init(idle: "idlestance_fat", walk: "walk_fat", run: "run_fat", sprint: "sprint_civi")
        case "oldman":
            return .init(idle: "idlestance_old", walk: "walk_old", run: "run_old", sprint: "run_old")
        case "gang1", "gang2":
            return .init(idle: "idle_stance", walk: g == "gang2" ? "walk_gang2" : "walk_gang1", run: "run_gang1", sprint: "sprint_civi")
        case "player":
            return .init(idle: "idle_stance", walk: "walk_player", run: "run_player", sprint: "sprint_civi")
        default:
            return .init(idle: "idle_stance", walk: "walk_civi", run: "run_civi", sprint: "sprint_civi")
        }
    }
}
