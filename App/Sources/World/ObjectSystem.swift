import Foundation
import SceneKit
import UIKit
import simd

/// Objek dari server (CreateObject, MoveObject, SetObjectMaterial, RemoveBuildingForPlayer).
/// Ditulis sesi jaringan dan dibaca tampilan 3D, semua di main thread.
final class ObjectLive {
    static let shared = ObjectLive()

    struct Mat {
        let index: Int
        let txd: String
        let texture: String
        let color: UInt32   // ARGB, 0 = asli
        var text: TextMat? = nil
    }

    /// SetObjectMaterialText: tulisan digambar jadi tekstur.
    struct TextMat {
        let text: String
        let size: Int        // kode ukuran SA-MP (10 = 32x32 ... 140 = 512x512)
        let font: String
        let fontSize: Int
        let bold: Bool
        let fontColor: UInt32  // ARGB
        let backColor: UInt32  // ARGB
        let align: Int         // 0 kiri, 1 tengah, 2 kanan
    }

    struct Move {
        let from: SIMD3<Float>
        let to: SIMD3<Float>
        let rotFrom: simd_quatf
        let rotTo: simd_quatf?
        let start: CFTimeInterval
        let duration: Double
    }

    struct Obj {
        var model: Int
        var pos: SIMD3<Float>
        var rot: simd_quatf
        var mats: [Mat] = []
        var vehicle = -1                         // ditempel ke kendaraan (-1 tidak)
        var offset = SIMD3<Float>(0, 0, 0)
        var offsetRot = simd_quatf(angle: 0, axis: SIMD3(0, 0, 1))
        var move: Move?
        var seq = 0                              // naik tiap posisi akhir berubah (untuk collision)
        var matSeq = 0                           // naik tiap material berubah (node dibangun ulang)
    }

    private(set) var objects: [Int: Obj] = [:]
    private(set) var removals: [WorldRemoval] = []
    private(set) var version = 0                 // naik tiap ada objek dibuat/dihapus

    func reset() {
        objects = [:]
        removals = []
        version += 1
    }

    /// Rotasi SA-MP (derajat): sama dengan CMatrix::SetRotate GTA, urutan Z * X * Y.
    static func rotation(_ rx: Float, _ ry: Float, _ rz: Float) -> simd_quatf {
        let r = Float.pi / 180
        let qx = simd_quatf(angle: rx * r, axis: SIMD3(1, 0, 0))
        let qy = simd_quatf(angle: ry * r, axis: SIMD3(0, 1, 0))
        let qz = simd_quatf(angle: rz * r, axis: SIMD3(0, 0, 1))
        return qz * qx * qy
    }

    func handle(_ e: SampEventObj) {
        let now = CACurrentMediaTime()
        switch e.kind {
        case .objectCreate:
            var o = Obj(model: e.b, pos: SIMD3(e.x, e.y, e.z), rot: Self.rotation(e.rx, e.ry, e.rz))
            if e.eventId != 0xFFFF && e.eventId >= 0 {
                // ditempel ke kendaraan: target = offset, extra = rotasi tempel
                o.vehicle = e.eventId
                o.offset = SIMD3(e.tx, e.ty, e.tz)
                o.offsetRot = Self.rotation(e.ex, e.ey, e.ez)
            }
            o.mats = Self.mats(e.mats)
            if let old = objects[e.a] { o.seq = old.seq + 1; o.matSeq = old.matSeq + 1 }
            objects[e.a] = o
            version += 1
        case .objectDestroy:
            if objects.removeValue(forKey: e.a) != nil { version += 1 }
        case .objectPos:
            guard var o = objects[e.a] else { return }
            o.pos = SIMD3(e.x, e.y, e.z); o.move = nil; o.seq += 1
            objects[e.a] = o
        case .objectRot:
            guard var o = objects[e.a] else { return }
            o.rot = Self.rotation(e.rx, e.ry, e.rz); o.move = nil; o.seq += 1
            objects[e.a] = o
        case .objectMove:
            guard var o = objects[e.a] else { return }
            let cur = pose(o, now: now)
            let from = cur.pos
            let to = SIMD3(e.tx, e.ty, e.tz)
            let speed = max(0.001, e.value)
            let dist = simd_distance(from, to)
            let rotTo: simd_quatf? = e.rx <= -999 ? nil : Self.rotation(e.rx, e.ry, e.rz)
            // tanpa jarak tetapi dengan putaran: SA-MP tetap memakai laju sebagai waktu (pintu berputar di tempat)
            let duration = dist > 0.001 ? Double(dist / speed) : (rotTo != nil ? Double(1 / speed) : 0)
            if duration <= 0 {
                o.pos = to
                if let rotTo { o.rot = rotTo }
                o.move = nil
            } else {
                o.pos = from; o.rot = cur.rot
                o.move = Move(from: from, to: to, rotFrom: cur.rot, rotTo: rotTo, start: now, duration: duration)
            }
            o.seq += 1
            objects[e.a] = o
        case .objectStop:
            guard var o = objects[e.a], o.move != nil else { return }
            let cur = pose(o, now: now)
            o.pos = cur.pos; o.rot = cur.rot; o.move = nil; o.seq += 1
            objects[e.a] = o
        case .objectMaterial:
            guard var o = objects[e.a] else { return }
            for m in Self.mats(e.mats) {
                o.mats.removeAll { $0.index == m.index }
                o.mats.append(m)
            }
            o.matSeq += 1
            objects[e.a] = o
        case .removeBuilding:
            removals.append(WorldRemoval(model: Int32(e.a), pos: SIMD3(e.x, e.y, e.z), radius: max(0, e.value)))
        default:
            break
        }
    }

    private static func mats(_ list: [SampObjMaterial]) -> [Mat] {
        list.compactMap { m in
            if m.type == 2 {
                let t = TextMat(text: m.text, size: m.size, font: m.font, fontSize: m.fontSize, bold: m.bold != 0,
                                fontColor: m.fontColor, backColor: m.backColor, align: m.align)
                return Mat(index: m.index, txd: "", texture: "", color: 0, text: t)
            }
            guard m.type == 1, !m.texture.isEmpty, m.texture.lowercased() != "none" else { return nil }
            return Mat(index: m.index, txd: m.txd.lowercased(), texture: m.texture.lowercased(), color: m.color)
        }
    }

    /// Posisi saat ini (memperhitungkan MoveObject). `moving` = masih bergerak.
    func pose(_ o: Obj, now: CFTimeInterval) -> (pos: SIMD3<Float>, rot: simd_quatf, moving: Bool) {
        guard let m = o.move else { return (o.pos, o.rot, false) }
        let t = Float(min(1, max(0, (now - m.start) / m.duration)))
        let p = m.from + (m.to - m.from) * t
        let r = m.rotTo.map { simd_slerp(m.rotFrom, $0, t) } ?? m.rotFrom
        return (p, r, t < 1)
    }

    /// Gerakan yang sudah sampai dijadikan posisi tetap (dipanggil tiap frame).
    func settle(now: CFTimeInterval) {
        for (id, o) in objects {
            guard let m = o.move, now - m.start >= m.duration else { continue }
            var n = o
            n.pos = m.to
            if let r = m.rotTo { n.rot = r }
            n.move = nil
            n.seq += 1
            objects[id] = n
        }
    }
}

/// Menggambar objek server di dunia 3D dan memasang collision-nya.
final class ObjectSystem {
    private weak var renderer: WorldRenderer?
    private let parent: SCNNode

    private struct Shown {
        let node: SCNNode
        let model: Int
        let matSeq: Int
    }
    private var shown: [Int: Shown] = [:]
    private var building: [Int: Int] = [:]      // id -> matSeq yang sedang dibangun
    private var collided: [Int: Int] = [:]      // id -> seq collision terpasang
    private var removalCount = 0
    private var lastVersion = -1
    private var frame = 0

    let showRadius: Float = 320
    let collisionRadius: Float = 180

    init(renderer: WorldRenderer, parent: SCNNode) {
        self.renderer = renderer
        self.parent = parent
    }

    func update(dt: Float, center: SIMD3<Float>) {
        guard let renderer else { return }
        let live = ObjectLive.shared
        let now = CACurrentMediaTime()
        live.settle(now: now)
        if live.removals.count != removalCount {
            removalCount = live.removals.count
            renderer.setRemovals(live.removals)
        }
        if live.version != lastVersion {
            lastVersion = live.version
            for (id, s) in shown where live.objects[id] == nil {
                s.node.removeFromParentNode()
                shown[id] = nil
            }
            for id in collided.keys where live.objects[id] == nil {
                renderer.collision.removeObject(id)
                collided[id] = nil
            }
        }
        frame += 1
        let checkFar = frame % 15 == 0
        let c2 = SIMD2(center.x, center.y)
        for (id, o) in live.objects {
            var p = live.pose(o, now: now)
            if o.vehicle >= 0 {
                guard let car = renderer.vehicles.shown[o.vehicle] else {
                    shown[id]?.node.isHidden = true
                    continue
                }
                p = (car.shownPos + car.shownRot.act(o.offset), car.shownRot * o.offsetRot, true)
            }
            let s = shown[id]
            if s == nil || checkFar {
                let d = simd_distance(SIMD2(p.pos.x, p.pos.y), c2)
                if d > showRadius + 40 {
                    if let s { s.node.removeFromParentNode(); shown[id] = nil }
                    if collided[id] != nil { renderer.collision.removeObject(id); collided[id] = nil }
                    continue
                }
                if d > showRadius { continue }
            }
            if let s, s.matSeq == o.matSeq, s.model == o.model {
                if o.move != nil || o.vehicle >= 0 || s.node.isHidden {
                    s.node.simdPosition = p.pos
                    s.node.simdOrientation = p.rot
                    s.node.isHidden = false
                } else if s.node.simdPosition != p.pos || s.node.simdOrientation.vector != p.rot.vector {
                    s.node.simdPosition = p.pos
                    s.node.simdOrientation = p.rot
                }
            } else if building[id] != o.matSeq {
                build(id, o)
            }
            // collision: hanya objek diam di dekat pemain
            if o.vehicle < 0 {
                if p.moving {
                    if collided[id] != nil { renderer.collision.removeObject(id); collided[id] = nil }
                } else if collided[id] != o.seq, simd_distance(SIMD2(p.pos.x, p.pos.y), c2) < collisionRadius {
                    if o.model < 0 {
                        collided[id] = o.seq
                        let model = Int32(o.model)
                        renderer.collision.setObject(id, pos: p.pos, rot: p.rot, queue: renderer.buildQueue) { [weak renderer] in
                            renderer?.customCollision(model)
                        }
                    } else if let m = renderer.worldData.index.models[Int32(o.model)] {
                        collided[id] = o.seq
                        renderer.collision.setObject(id, model: m.name, pos: p.pos, rot: p.rot, queue: renderer.buildQueue)
                    }
                }
            }
        }
    }

    private func build(_ id: Int, _ o: ObjectLive.Obj) {
        guard let renderer else { return }
        building[id] = o.matSeq
        let model = o.model, mats = o.mats, matSeq = o.matSeq
        renderer.buildQueue.async { [weak self, weak renderer] in
            guard let renderer else { return }
            var node: SCNNode?
            if let tpl = renderer.modelTemplate(Int32(model)) {
                let n = tpl.clone()
                if !mats.isEmpty { Self.applyMaterials(n, mats, renderer) }
                node = n
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.building[id] == matSeq { self.building[id] = nil }
                guard let cur = ObjectLive.shared.objects[id], cur.matSeq == matSeq, cur.model == model else { return }
                self.shown[id]?.node.removeFromParentNode()
                // model tidak ada (misal model custom 0.3.DL yang belum didukung): tetap dicatat supaya tidak dibangun terus
                let n = node ?? SCNNode()
                let p = ObjectLive.shared.pose(cur, now: CACurrentMediaTime())
                n.simdPosition = p.pos
                n.simdOrientation = p.rot
                n.isHidden = cur.vehicle >= 0
                self.parent.addChildNode(n)
                self.shown[id] = Shown(node: n, model: model, matSeq: matSeq)
            }
        }
    }

    private static func color(_ argb: UInt32) -> UIColor {
        UIColor(red: CGFloat((argb >> 16) & 255) / 255, green: CGFloat((argb >> 8) & 255) / 255,
                blue: CGFloat(argb & 255) / 255, alpha: CGFloat((argb >> 24) & 255) / 255)
    }

    /// Ukuran tekstur dari kode SA-MP OBJECT_MATERIAL_SIZE_*.
    private static func textSize(_ code: Int) -> CGSize {
        let table: [Int: (Int, Int)] = [10: (32, 32), 20: (64, 32), 30: (64, 64), 40: (128, 32), 50: (128, 64), 60: (128, 128),
                                        70: (256, 32), 80: (256, 64), 90: (256, 128), 100: (256, 256), 110: (512, 64),
                                        120: (512, 128), 130: (512, 256), 140: (512, 512)]
        let s = table[code] ?? (256, 128)
        return CGSize(width: s.0, height: s.1)
    }

    /// Tulisan berwarna dengan kode {RRGGBB} seperti SA-MP.
    private static func attributed(_ t: ObjectLive.TextMat) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let size = CGFloat(max(8, t.fontSize))
        let font: UIFont = UIFont(name: t.font, size: size) ?? (t.bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
        let para = NSMutableParagraphStyle()
        para.alignment = t.align == 1 ? .center : (t.align == 2 ? .right : .left)
        var col = color(t.fontColor)
        let text = t.text.replacingOccurrences(of: "\\n", with: "\n")
        var i = text.startIndex
        var chunk = ""
        func flush() {
            guard !chunk.isEmpty else { return }
            out.append(NSAttributedString(string: chunk, attributes: [.font: font, .foregroundColor: col, .paragraphStyle: para]))
            chunk = ""
        }
        while i < text.endIndex {
            if text[i] == "{", let end = text.index(i, offsetBy: 7, limitedBy: text.endIndex), end < text.endIndex, text[end] == "}",
               let v = UInt32(text[text.index(after: i)..<end], radix: 16) {
                flush()
                col = color(0xFF00_0000 | v)
                i = text.index(after: end)
                continue
            }
            chunk.append(text[i])
            i = text.index(after: i)
        }
        flush()
        return out
    }

    /// SetObjectMaterialText: tulisan digambar ke gambar lalu dipakai sebagai tekstur.
    private static func textMaterial(_ t: ObjectLive.TextMat) -> SCNMaterial {
        let size = textSize(t.size)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            if t.backColor >> 24 != 0 {
                color(t.backColor).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            }
            let a = attributed(t)
            let box = a.boundingRect(with: CGSize(width: size.width, height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            let y = max(0, (size.height - box.height) / 2)
            a.draw(with: CGRect(x: 0, y: y, width: size.width, height: size.height - y),
                   options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.isDoubleSided = true
        mat.diffuse.contents = img
        mat.transparencyMode = .aOne
        mat.writesToDepthBuffer = true
        mat.blendMode = .alpha
        return mat
    }

    /// Ganti material ke-index (urut seperti di model) dengan tekstur dari txd lain.
    private static func applyMaterials(_ node: SCNNode, _ mats: [ObjectLive.Mat], _ renderer: WorldRenderer) {
        var geoNodes: [SCNNode] = []
        if node.geometry != nil { geoNodes.append(node) }
        node.enumerateChildNodes { n, _ in if n.geometry != nil { geoNodes.append(n) } }
        var base = 0
        for gn in geoNodes {
            guard let g = gn.geometry?.copy() as? SCNGeometry else { continue }
            var list = g.materials
            var changed = false
            for m in mats where m.index >= base && m.index < base + list.count {
                if let t = m.text {
                    list[m.index - base] = Self.textMaterial(t)
                    changed = true
                } else if let mat = renderer.replacementMaterial(texture: m.texture, txd: m.txd, tint: m.color) {
                    list[m.index - base] = mat
                    changed = true
                } else if m.color != 0, let old = list[m.index - base].copy() as? SCNMaterial {
                    old.multiply.contents = UIColor(red: CGFloat((m.color >> 16) & 255) / 255, green: CGFloat((m.color >> 8) & 255) / 255,
                                                    blue: CGFloat(m.color & 255) / 255, alpha: 1)
                    list[m.index - base] = old
                    changed = true
                }
            }
            base += list.count
            if changed {
                g.materials = list
                gn.geometry = g
            }
        }
    }
}
