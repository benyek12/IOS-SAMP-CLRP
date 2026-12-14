import Foundation
import SceneKit
import UIKit
import simd

/// Label 3D, pickup, nama pemain, dan balon chat dari server. Ditulis sesi jaringan, dibaca tampilan 3D (main thread).
final class LabelLive {
    static let shared = LabelLive()

    struct Label {
        var text: String
        var color: UInt32      // RGBA
        var pos: SIMD3<Float>  // posisi, atau offset kalau ditempel
        var dist: Float
        var los: Bool
        var player: Int        // -1 tidak ditempel
        var vehicle: Int
        var seq: Int
    }
    struct Pickup { var model: Int; var type: Int; var pos: SIMD3<Float> }
    struct Bubble { var text: String; var color: UInt32; var dist: Float; var until: CFTimeInterval; var seq: Int }

    var labels: [Int: Label] = [:]
    var pickups: [Int: Pickup] = [:]
    var bubbles: [Int: Bubble] = [:]
    var tagsOn = true
    var tagsLos = true
    var tagDist: Float = 70
    var tagHidden: Set<Int> = []
    /// Nama dan warna pemain (PlayerInfo / PlayerIn).
    var names: [Int: (String, UInt32)] = [:]
    var version = 0
    private var seq = 0
    /// Dipanggil saat pemain menyentuh pickup (OnPlayerPickUpPickup).
    var onPickup: ((Int) -> Void)?

    func reset() {
        labels = [:]; pickups = [:]; bubbles = [:]; tagHidden = []; names = [:]
        tagsOn = true; tagsLos = true; tagDist = 70
        version += 1
    }

    func handle(_ e: SampEventObj) {
        seq += 1
        switch e.kind {
        case .labelShow:
            labels[e.a] = Label(text: e.text, color: e.color, pos: SIMD3(e.x, e.y, e.z), dist: e.value > 0 ? e.value : 30,
                                los: e.b != 0, player: e.eventId == 65535 ? -1 : e.eventId,
                                vehicle: e.style == 65535 ? -1 : e.style, seq: seq)
        case .labelHide:
            labels.removeValue(forKey: e.a)
        case .pickupCreate:
            pickups[e.a] = Pickup(model: e.b, type: e.style, pos: SIMD3(e.x, e.y, e.z))
        case .pickupDestroy:
            pickups.removeValue(forKey: e.a)
        case .chatBubble:
            if e.text.isEmpty || e.style <= 0 { bubbles.removeValue(forKey: e.a) }
            else {
                bubbles[e.a] = Bubble(text: e.text, color: e.color, dist: e.value > 0 ? e.value : 30,
                                      until: CACurrentMediaTime() + Double(e.style) / 1000, seq: seq)
            }
        case .nameTags:
            tagsOn = e.a != 0
            tagsLos = e.b == 0
            tagDist = e.value > 0 ? e.value : 70
        case .nameTagShow:
            if e.b != 0 { tagHidden.remove(e.a) } else { tagHidden.insert(e.a) }
        case .playerInfo:
            names[e.a] = (e.text, e.color)
        case .playerIn:
            if !e.text.isEmpty { names[e.a] = (e.text, e.color) }
        case .playerOut:
            bubbles.removeValue(forKey: e.a)
            tagHidden.remove(e.a)
        default:
            return
        }
        version += 1
    }
}

/// Gambar label dan pickup di dunia 3D.
final class LabelSystem {
    private weak var renderer: WorldRenderer?
    private let parent: SCNNode

    private final class Shown {
        let node: SCNNode
        let seq: Int
        init(node: SCNNode, seq: Int) { self.node = node; self.seq = seq }
    }
    private var labels: [Int: Shown] = [:]
    private var tags: [Int: Shown] = [:]        // id pemain -> nama
    private var tagKeys: [Int: String] = [:]
    private var bubbles: [Int: Shown] = [:]
    private var pickups: [Int: SCNNode] = [:]
    private var pickupBuilding: Set<Int> = []
    private var touched: Set<Int> = []
    private var spin: Float = 0

    init(renderer: WorldRenderer, parent: SCNNode) {
        self.renderer = renderer
        self.parent = parent
    }

    func update(dt: Float, me: SIMD3<Float>, camera: SIMD3<Float>) {
        guard let renderer else { return }
        let live = LabelLive.shared
        let now = CACurrentMediaTime()
        spin += dt * 2

        // --- label 3D
        for (id, s) in labels where live.labels[id] == nil || live.labels[id]!.seq != s.seq {
            s.node.removeFromParentNode(); labels[id] = nil
        }
        for (id, l) in live.labels {
            var pos = l.pos
            if l.player >= 0 {
                if l.player == PedLive.shared.myId { pos = me + l.pos }
                else if let p = renderer.peds.shownPos(l.player) { pos = p + l.pos }
                else { labels[id]?.node.isHidden = true; continue }
            } else if l.vehicle >= 0 {
                guard let car = renderer.vehicles.shown[l.vehicle] else { labels[id]?.node.isHidden = true; continue }
                pos = car.shownPos + car.shownRot.act(l.pos)
            }
            let d = simd_distance(pos, me)
            if d > l.dist {
                labels[id]?.node.isHidden = true
                continue
            }
            let s = labels[id] ?? {
                let n = Self.textNode(l.text, color: Self.rgba(l.color), size: 22, los: l.los)
                parent.addChildNode(n)
                let sh = Shown(node: n, seq: l.seq)
                labels[id] = sh
                return sh
            }()
            place(s.node, at: pos, camera: camera)
        }

        // --- nama pemain dan balon chat
        var seen = Set<Int>()
        for (id, r) in PedLive.shared.remotes where id < PedLive.actorBase {
            _ = r
            guard let p = renderer.peds.shownPos(id) else { continue }
            let d = simd_distance(p, me)
            let head = p + SIMD3(0, 0, 1.15)
            if live.tagsOn, !live.tagHidden.contains(id), d < live.tagDist {
                seen.insert(id)
                let info = live.names[id]
                let name = info?.0 ?? "Pemain"
                let color = info.map { Self.rgba($0.1 == 0 ? 0xFFFFFFFF : $0.1) } ?? .white
                let key = "\(name)|\(info?.1 ?? 0)"
                if tagKeys[id] != key {
                    tags[id]?.node.removeFromParentNode()
                    let n = Self.textNode("\(name) (\(id))", color: color, size: 20, los: live.tagsLos)
                    parent.addChildNode(n)
                    tags[id] = Shown(node: n, seq: 0)
                    tagKeys[id] = key
                }
                place(tags[id]!.node, at: head, camera: camera)
            }
            if let b = live.bubbles[id], b.until > now, d < b.dist {
                if bubbles[id]?.seq != b.seq {
                    bubbles[id]?.node.removeFromParentNode()
                    let n = Self.textNode(b.text, color: Self.rgba(b.color), size: 20, los: true)
                    parent.addChildNode(n)
                    bubbles[id] = Shown(node: n, seq: b.seq)
                }
                place(bubbles[id]!.node, at: head + SIMD3(0, 0, 0.35), camera: camera)
            } else if let s = bubbles[id] {
                s.node.removeFromParentNode(); bubbles[id] = nil
            }
        }
        for (id, s) in tags where !seen.contains(id) {
            s.node.removeFromParentNode(); tags[id] = nil; tagKeys[id] = nil
        }
        for (id, s) in bubbles where PedLive.shared.remotes[id] == nil {
            s.node.removeFromParentNode(); bubbles[id] = nil
        }

        // --- pickup
        for (id, n) in pickups where live.pickups[id] == nil {
            n.removeFromParentNode(); pickups[id] = nil; touched.remove(id)
        }
        for (id, pk) in live.pickups {
            let d = simd_distance(pk.pos, me)
            if d > 150 {
                if let n = pickups[id] { n.removeFromParentNode(); pickups[id] = nil }
                continue
            }
            if let n = pickups[id] {
                n.simdOrientation = simd_quatf(angle: spin, axis: SIMD3(0, 0, 1))
            } else if !pickupBuilding.contains(id) {
                pickupBuilding.insert(id)
                let model = pk.model, pos = pk.pos
                renderer.buildQueue.async { [weak self, weak renderer] in
                    let tpl = renderer?.modelTemplate(Int32(model))
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.pickupBuilding.remove(id)
                        guard let cur = LabelLive.shared.pickups[id], cur.model == model else { return }
                        let n = tpl?.clone() ?? Self.fallbackPickup()
                        n.simdPosition = pos
                        self.parent.addChildNode(n)
                        self.pickups[id] = n
                    }
                }
            }
            // sentuh: sekali, lalu harus menjauh dulu sebelum bisa disentuh lagi
            let flat = simd_distance(SIMD2(pk.pos.x, pk.pos.y), SIMD2(me.x, me.y))
            if flat < 1.5 && abs(pk.pos.z - me.z) < 2 {
                if !touched.contains(id) {
                    touched.insert(id)
                    live.onPickup?(id)
                }
            } else if flat > 3 || abs(pk.pos.z - me.z) > 3 {
                touched.remove(id)
            }
        }
    }

    func reset() {
        for (_, s) in labels { s.node.removeFromParentNode() }
        for (_, s) in tags { s.node.removeFromParentNode() }
        for (_, s) in bubbles { s.node.removeFromParentNode() }
        for (_, n) in pickups { n.removeFromParentNode() }
        labels = [:]; tags = [:]; tagKeys = [:]; bubbles = [:]; pickups = [:]; touched = []
    }

    /// Ukuran tetap di layar: makin jauh, makin besar di dunia.
    private func place(_ n: SCNNode, at pos: SIMD3<Float>, camera: SIMD3<Float>) {
        n.isHidden = false
        n.simdPosition = pos
        let d = simd_distance(pos, camera)
        n.simdScale = SIMD3(repeating: max(1, d / 12))
    }

    private static func fallbackPickup() -> SCNNode {
        let g = SCNBox(width: 0.5, height: 0.5, length: 0.5, chamferRadius: 0.08)
        let m = SCNMaterial(); m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0, green: 0.9, blue: 1, alpha: 0.85)
        g.firstMaterial = m
        return SCNNode(geometry: g)
    }

    static func rgba(_ c: UInt32) -> UIColor {
        let a = CGFloat(c & 255) / 255
        return UIColor(red: CGFloat((c >> 24) & 255) / 255, green: CGFloat((c >> 16) & 255) / 255,
                       blue: CGFloat((c >> 8) & 255) / 255, alpha: a < 0.05 ? 1 : a)
    }

    /// Tulisan SA-MP ({RRGGBB}, \n) jadi papan yang selalu menghadap kamera.
    static func textNode(_ raw: String, color: UIColor, size: CGFloat, los: Bool) -> SCNNode {
        let text = raw.replacingOccurrences(of: "\\n", with: "\n")
        let font = UIFont.boldSystemFont(ofSize: size)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let out = NSMutableAttributedString()
        var col = color
        var chunk = ""
        func attrs(_ c: UIColor) -> [NSAttributedString.Key: Any] {
            [.font: font, .foregroundColor: c, .paragraphStyle: para, .strokeColor: UIColor.black, .strokeWidth: -3.0]
        }
        func flush() {
            guard !chunk.isEmpty else { return }
            out.append(NSAttributedString(string: chunk, attributes: attrs(col)))
            chunk = ""
        }
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "{", let end = text.index(i, offsetBy: 7, limitedBy: text.endIndex), end < text.endIndex, text[end] == "}",
               let v = UInt32(text[text.index(after: i)..<end], radix: 16) {
                flush()
                col = UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
                i = text.index(after: end)
                continue
            }
            chunk.append(text[i])
            i = text.index(after: i)
        }
        flush()
        let box = out.boundingRect(with: CGSize(width: 900, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let w = max(8, ceil(box.width) + 8), h = max(8, ceil(box.height) + 6)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { _ in
            out.draw(with: CGRect(x: 4, y: 3, width: w - 8, height: h - 6), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        // 22 pt kira-kira 0.25 m pada jarak 12 m
        let k: CGFloat = 0.25 / 22
        let plane = SCNPlane(width: w * k, height: h * k)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = img
        m.isDoubleSided = true
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = los
        plane.firstMaterial = m
        let inner = SCNNode(geometry: plane)
        inner.renderingOrder = 50
        let n = SCNNode()
        n.addChildNode(inner)
        let b = SCNBillboardConstraint()
        b.freeAxes = .all
        inner.constraints = [b]
        return n
    }
}
