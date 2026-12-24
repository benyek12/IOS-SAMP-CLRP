import Foundation
import simd

/// Segitiga tabrakan kota di sekitar pemain (dari file COL di paket), dikelompokkan per sel 100 m
/// mengikuti WorldIndex, lalu per kotak 8 m supaya pencarian cepat.
final class CollisionCell {
    struct Tri { var a, b, c: SIMD3<Float>; var n: SIMD3<Float>; var top: Float }
    var tris: [Tri] = []
    var buckets: [Int64: [Int32]] = [:]
    static let bucket: Float = 8

    static func key(_ x: Float, _ y: Float) -> Int64 {
        WorldIndex.cellKey(Int32((x / bucket).rounded(.down)), Int32((y / bucket).rounded(.down)))
    }

    func add(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        let cr = simd_cross(b - a, c - a)
        let len = simd_length(cr)
        guard len > 1e-6 else { return }
        let i = Int32(tris.count)
        tris.append(Tri(a: a, b: b, c: c, n: cr / len, top: max(a.z, max(b.z, c.z))))
        let lo = simd_min(a, simd_min(b, c)), hi = simd_max(a, simd_max(b, c))
        let x0 = Int32((lo.x / Self.bucket).rounded(.down)), x1 = Int32((hi.x / Self.bucket).rounded(.down))
        let y0 = Int32((lo.y / Self.bucket).rounded(.down)), y1 = Int32((hi.y / Self.bucket).rounded(.down))
        guard (x1 - x0) * (y1 - y0) < 4000 else { return }
        for x in x0...x1 { for y in y0...y1 { buckets[WorldIndex.cellKey(x, y), default: []].append(i) } }
    }
}

/// Gedung bawaan yang dihapus server (RemoveBuildingForPlayer): model -1 = semua model.
struct WorldRemoval {
    let model: Int32
    let pos: SIMD3<Float>
    let radius: Float

    static func hides(_ list: [WorldRemoval], _ inst: WorldInstance) -> Bool {
        for r in list where (r.model == -1 || r.model == inst.model) && simd_distance(r.pos, inst.pos) <= r.radius { return true }
        return false
    }
}

final class WorldCollision {
    private let world: WorldData
    private let cols: ColLibrary
    private var colCache: [String: ColModel?] = [:]
    // main thread
    private(set) var cells: [Int64: CollisionCell] = [:]
    private var building = Set<Int64>()
    private var area: Int32 = -1
    /// Objek dari server (CreateObject), satu sel per objek.
    private(set) var objectCells: [Int: CollisionCell] = [:]
    private var objectGen: [Int: Int] = [:]
    /// Gedung yang dihapus server (RemoveBuildingForPlayer).
    private var removals: [WorldRemoval] = []
    private var cellsAll: [CollisionCell] = []
    private var cellsDirty = true
    private let lock = NSLock()

    init(world: WorldData, cols: ColLibrary) {
        self.world = world
        self.cols = cols
    }

    /// Panggil di main thread; sel dibangun di `queue`.
    func update(center: SIMD2<Float>, area newArea: Int32, queue: DispatchQueue) {
        if newArea != area { cells.removeAll(); area = newArea; cellsDirty = true }
        let cs = world.index.cellSize
        let cx = Int32((center.x / cs).rounded(.down)), cy = Int32((center.y / cs).rounded(.down))
        var want = Set<Int64>()
        for x in (cx - 2)...(cx + 2) { for y in (cy - 2)...(cy + 2) { want.insert(WorldIndex.cellKey(x, y)) } }
        for k in cells.keys where !want.contains(k) { cells[k] = nil; cellsDirty = true }
        let a = area
        let rem = removals
        for k in want where cells[k] == nil && !building.contains(k) {
            building.insert(k)
            queue.async { [weak self] in
                guard let self else { return }
                let cell = self.build(k, area: a, removals: rem)
                DispatchQueue.main.async {
                    self.building.remove(k)
                    if self.area == a && self.removals.count == rem.count { self.cells[k] = cell; self.cellsDirty = true }
                }
            }
        }
    }

    /// Semua sel yang dipakai untuk tabrakan: kota di sekitar pemain dan objek server.
    var allCells: [CollisionCell] {
        if cellsDirty { cellsAll = Array(cells.values) + Array(objectCells.values); cellsDirty = false }
        return cellsAll
    }

    /// Daftar gedung yang dihapus server berubah: sel kota dibangun ulang.
    func setRemovals(_ list: [WorldRemoval]) {
        removals = list
        cells.removeAll()
        cellsDirty = true
    }

    /// Pasang / pindahkan collision objek server. Dibangun di `queue`.
    func setObject(_ id: Int, model: String, pos: SIMD3<Float>, rot: simd_quatf, queue: DispatchQueue) {
        setObject(id, pos: pos, rot: rot, queue: queue) { [weak self] in self?.colModel(model) }
    }

    /// Collision objek dari sumber lain (model custom 0.3.DL); `load` dijalankan di antrean build.
    func setObject(_ id: Int, pos: SIMD3<Float>, rot: simd_quatf, queue: DispatchQueue, load: @escaping () -> ColModel?) {
        let gen = (objectGen[id] ?? 0) + 1
        objectGen[id] = gen
        queue.async { [weak self] in
            guard let self, let col = load() else { return }
            let cell = CollisionCell()
            Self.add(col, rot: rot, pos: pos, to: cell)
            DispatchQueue.main.async {
                guard self.objectGen[id] == gen else { return }
                self.objectCells[id] = cell
                self.cellsDirty = true
            }
        }
    }

    func removeObject(_ id: Int) {
        objectGen[id] = (objectGen[id] ?? 0) + 1
        if objectCells.removeValue(forKey: id) != nil { cellsDirty = true }
    }

    func removeAllObjects() {
        for k in objectCells.keys { objectGen[k] = (objectGen[k] ?? 0) + 1 }
        objectCells.removeAll()
        cellsDirty = true
    }

    func baseCol(_ name: String) -> ColModel? { colModel(name) }

    private func colModel(_ name: String) -> ColModel? {
        lock.lock()
        if let c = colCache[name] { lock.unlock(); return c }
        lock.unlock()
        let c = cols.load(name)
        lock.lock(); colCache[name] = c; lock.unlock()
        return c
    }

    private static func add(_ col: ColModel, rot q: simd_quatf, pos t: SIMD3<Float>, to cell: CollisionCell) {
        func w(_ v: SIMD3<Float>) -> SIMD3<Float> { q.act(v) + t }
        let wv = col.verts.map(w)
        for f in col.faces {
            let ia = Int(f.x), ib = Int(f.y), ic = Int(f.z)
            guard ia < wv.count, ib < wv.count, ic < wv.count else { continue }
            cell.add(wv[ia], wv[ib], wv[ic])
        }
        for b in col.boxes {
            let lo = b.min, hi = b.max
            let p = (0..<8).map { k in w(SIMD3(k & 1 == 0 ? lo.x : hi.x, k & 2 == 0 ? lo.y : hi.y, k & 4 == 0 ? lo.z : hi.z)) }
            let quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
            for (a, b2, c, d) in quads { cell.add(p[a], p[b2], p[c]); cell.add(p[a], p[c], p[d]) }
        }
    }

    /// Sel di sekitar titik sudah dimuat (kalau belum, pemain ditahan supaya tidak jatuh / tembus).
    func ready(_ p: SIMD2<Float>) -> Bool {
        let cs = world.index.cellSize
        let cx = Int32((p.x / cs).rounded(.down)), cy = Int32((p.y / cs).rounded(.down))
        for x in (cx - 1)...(cx + 1) { for y in (cy - 1)...(cy + 1) where cells[WorldIndex.cellKey(x, y)] == nil { return false } }
        return true
    }

    private func build(_ key: Int64, area: Int32, removals: [WorldRemoval]) -> CollisionCell {
        let cell = CollisionCell()
        let idx = world.index
        for i in idx.cells[key] ?? [] {
            let inst = idx.instances[Int(i)]
            let visible = area == 0 ? (inst.area == 0 || inst.area == 13) : inst.area == area
            guard visible, let m = idx.models[inst.model], !m.isLOD else { continue }
            if WorldRemoval.hides(removals, inst) { continue }
            guard let col = colModel(m.name) else { continue }
            Self.add(col, rot: inst.rot, pos: inst.pos, to: cell)
        }
        lock.lock()
        if colCache.count > 4000 { colCache.removeAll() }
        lock.unlock()
        return cell
    }

    // MARK: pertanyaan (main thread)

    /// Permukaan tertinggi di bawah `maxZ` pada titik (x, y).
    func ground(_ x: Float, _ y: Float, maxZ: Float) -> Float? {
        let k = CollisionCell.key(x, y)
        var best: Float?
        for cell in allCells {
            guard let list = cell.buckets[k] else { continue }
            for i in list {
                let t = cell.tris[Int(i)]
                if abs(t.n.z) < 0.08 { continue }
                let a = t.a, b = t.b, c = t.c
                let d = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
                if abs(d) < 1e-9 { continue }
                let l1 = ((b.y - c.y) * (x - c.x) + (c.x - b.x) * (y - c.y)) / d
                let l2 = ((c.y - a.y) * (x - c.x) + (a.x - c.x) * (y - c.y)) / d
                let l3 = 1 - l1 - l2
                if l1 < -1e-4 || l2 < -1e-4 || l3 < -1e-4 { continue }
                let z = l1 * a.z + l2 * b.z + l3 * c.z
                if z <= maxZ, best == nil || z > best! { best = z }
            }
        }
        return best
    }

    /// Dorong bola keluar dari dinding (hanya arah mendatar). `minTop`: abaikan segitiga yang
    /// puncaknya di bawah ini (trotoar dan anak tangga bisa dilangkahi).
    func pushOut(_ c: inout SIMD3<Float>, radius r: Float, minTop: Float) {
        let x0 = Int32(((c.x - r) / CollisionCell.bucket).rounded(.down)), x1 = Int32(((c.x + r) / CollisionCell.bucket).rounded(.down))
        let y0 = Int32(((c.y - r) / CollisionCell.bucket).rounded(.down)), y1 = Int32(((c.y + r) / CollisionCell.bucket).rounded(.down))
        for _ in 0..<2 {
            for cell in allCells {
                var seen = Set<Int32>()
                for bx in x0...x1 {
                    for by in y0...y1 {
                        guard let list = cell.buckets[WorldIndex.cellKey(bx, by)] else { continue }
                        for i in list {
                            if !seen.insert(i).inserted { continue }
                            let t = cell.tris[Int(i)]
                            if abs(t.n.z) > 0.7 || t.top < minTop { continue }
                            let p = Self.closest(c, t.a, t.b, t.c)
                            var dv = c - p
                            dv.z = 0
                            let d = simd_length(dv)
                            if d < r {
                                if d > 1e-4 { c += dv / d * (r - d) } else {
                                    var n = t.n; n.z = 0
                                    let nl = simd_length(n)
                                    if nl > 1e-4 { c += n / nl * r }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Jarak dinding/tanah pertama yang kena garis dari `o` ke arah `d` (panjang 1), nil kalau bebas.
    func rayHit(from o: SIMD3<Float>, dir d: SIMD3<Float>, max far: Float) -> Float? {
        guard far > 0.01 else { return nil }
        var best = far
        var hit = false
        var seenBucket = Set<Int64>()
        let step = CollisionCell.bucket * 0.45
        var t: Float = 0
        while true {
            let q = o + d * min(t, far)
            let k = CollisionCell.key(q.x, q.y)
            if seenBucket.insert(k).inserted {
                for cell in allCells {
                    guard let list = cell.buckets[k] else { continue }
                    for i in list {
                        let tri = cell.tris[Int(i)]
                        // Moller-Trumbore
                        let e1 = tri.b - tri.a, e2 = tri.c - tri.a
                        let h = simd_cross(d, e2)
                        let det = simd_dot(e1, h)
                        if abs(det) < 1e-7 { continue }
                        let inv = 1 / det
                        let s = o - tri.a
                        let u = simd_dot(s, h) * inv
                        if u < 0 || u > 1 { continue }
                        let qv = simd_cross(s, e1)
                        let v = simd_dot(d, qv) * inv
                        if v < 0 || u + v > 1 { continue }
                        let w = simd_dot(e2, qv) * inv
                        if w > 0.02 && w < best { best = w; hit = true }
                    }
                }
            }
            if t >= far || (hit && t > best + CollisionCell.bucket) { break }
            t += step
        }
        return hit ? best : nil
    }

    /// Titik terdekat pada segitiga (Ericson, Real-Time Collision Detection).
    static func closest(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> SIMD3<Float> {
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return a }
        let bp = p - b
        let d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return b }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { return a + ab * (d1 / (d1 - d3)) }
        let cp = p - c
        let d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return c }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { return a + ac * (d2 / (d2 - d6)) }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 { return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))) }
        let denom = 1 / (va + vb + vc)
        return a + ab * (vb * denom) + ac * (vc * denom)
    }
}
