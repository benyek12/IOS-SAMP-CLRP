import Foundation
import SceneKit
import simd

/// Pemain lain dan skin dari server, ditulis oleh sesi jaringan dan dibaca tampilan 3D (main thread).
final class PedLive {
    static let shared = PedLive()
    struct Remote {
        var pos: SIMD3<Float>
        var angle: Float
        var skin: Int
        var inVehicle: Bool
        var stamp: CFTimeInterval
        var vehicle = -1
        var seat = 0
        var weapon = 0
    }
    /// Sama dengan kActorBase di klien C++: id aktor sudah ditambah angka ini.
    static let actorBase = 30000
    var myId = -1
    var mySkin = 0
    var remotes: [Int: Remote] = [:]

    /// Animasi dari server (ApplyAnimation). Kunci -1 = pemain sendiri.
    struct Play { var lib: String; var name: String; var loop: Bool; var freeze: Bool; var seq: Int }
    var plays: [Int: Play] = [:]
    /// Objek yang ditempel di badan (SetPlayerAttachedObject): pemain -> slot -> objek. Kunci -1 = pemain sendiri.
    struct Attach { var model: Int; var bone: Int; var off: SIMD3<Float>; var rot: SIMD3<Float>; var scale: SIMD3<Float>; var seq: Int }
    var attached: [Int: [Int: Attach]] = [:]
    private var seq = 0

    func reset() { myId = -1; mySkin = 0; remotes = [:]; plays = [:]; attached = [:] }

    /// Animasi tembak/pukul sekali jalan (pemain sendiri = -1).
    func startShot(_ id: Int, weapon: Int) {
        let info = WeaponInfo.get(weapon)
        seq += 1
        plays[id] = Play(lib: info.animLib, name: info.animName, loop: false, freeze: false, seq: seq)
    }

    func handle(_ e: SampEventObj) {
        let now = CACurrentMediaTime()
        switch e.kind {
        case .joined:
            myId = e.a
        case .spawnInfo:
            mySkin = e.a
        case .setSkin:
            if e.a == myId { mySkin = e.b } else { remotes[e.a]?.skin = e.b }
        case .playerIn:
            remotes[e.a] = Remote(pos: SIMD3(e.x, e.y, e.z), angle: e.angle, skin: e.b, inVehicle: false, stamp: now)
        case .playerOut:
            remotes.removeValue(forKey: e.a)
            plays.removeValue(forKey: e.a)
            attached.removeValue(forKey: e.a)
        case .animation:
            seq += 1
            plays[e.a] = Play(lib: e.title, name: e.text, loop: e.b & 1 != 0, freeze: e.b & 8 != 0, seq: seq)
        case .animationClear:
            plays.removeValue(forKey: e.a)
        case .attachedObject:
            let key = e.a == myId ? -1 : e.a
            if e.eventId != 0 {
                seq += 1
                let sc = SIMD3<Float>(e.tx, e.ty, e.tz)
                attached[key, default: [:]][e.b] = Attach(model: e.style, bone: Int(e.value), off: SIMD3(e.x, e.y, e.z),
                                                          rot: SIMD3(e.rx, e.ry, e.rz),
                                                          scale: (sc.x == 0 && sc.y == 0 && sc.z == 0) ? SIMD3(1, 1, 1) : sc, seq: seq)
            } else {
                attached[key]?.removeValue(forKey: e.b)
            }
        // aktor (CreateActor): karakter diam dari server, disimpan di samping pemain dengan id terpisah
        case .actorShow:
            remotes[e.a] = Remote(pos: SIMD3(e.x, e.y, e.z), angle: e.angle, skin: e.b, inVehicle: false, stamp: now)
        case .actorHide:
            remotes.removeValue(forKey: e.a)
        case .actorPos:
            remotes[e.a]?.pos = SIMD3(e.x, e.y, e.z)
        case .actorAngle:
            remotes[e.a]?.angle = e.angle
        case .remoteSync:
            var r = remotes[e.a] ?? Remote(pos: SIMD3(e.x, e.y, e.z), angle: 0, skin: 0, inVehicle: false, stamp: now)
            r.pos = SIMD3(e.x, e.y, e.z)
            if e.angle >= 0 { r.angle = e.angle }
            r.inVehicle = e.b == 1
            r.vehicle = e.b == 1 ? e.eventId : -1
            r.seat = e.style
            r.stamp = now
            if e.weapon >= 0 { r.weapon = e.weapon }
            remotes[e.a] = r
        case .remoteShot:
            startShot(e.a, weapon: e.b)
        default:
            break
        }
    }
}

/// File karakter dari paket game: daftar skin dan animasi. Dimuat sekali, dipakai semua tampilan 3D.
final class PedResources {
    static let paths = ["data/peds.ide", "SAMP/peds.ide", "anim/ped.ifp"]
    let catalog: PedCatalog
    let anims: AnimLibrary
    init(catalog: PedCatalog, anims: AnimLibrary) { self.catalog = catalog; self.anims = anims }

    private static var shared: PedResources?
    private static var loading = false
    private static var waiters: [(PedResources?) -> Void] = []

    /// Ambil file (unduh kecil kalau belum ada, sekitar 1,5 MB), panggil `done` di main thread.
    @MainActor
    static func get(_ done: @escaping (PedResources?) -> Void) {
        if let s = shared { done(s); return }
        waiters.append(done)
        guard !loading else { return }
        loading = true
        Task {
            var cat = PedCatalog()
            var lib: AnimLibrary?
            do {
                for p in paths.prefix(2) {
                    if let d = try? await GameFiles.shared.data(p) { cat.add(String(decoding: d, as: UTF8.self)) }
                }
                lib = AnimLibrary(try await GameFiles.shared.data(paths[2]))
            } catch {
                lib = nil
            }
            let res: PedResources? = (lib != nil && !cat.skins.isEmpty) ? PedResources(catalog: cat, anims: lib!) : nil
            shared = res
            loading = false
            let w = waiters
            waiters = []
            for f in w { f(res) }
        }
    }
}

/// Satu skin yang sudah jadi geometri SceneKit (dibagi oleh semua pemain dengan skin yang sama).
final class PedTemplate {
    let model: PedModel
    let geometry: SCNGeometry
    let weights: SCNGeometrySource
    let indices: SCNGeometrySource
    let moves: PedMoveSet
    init(model: PedModel, geometry: SCNGeometry, weights: SCNGeometrySource, indices: SCNGeometrySource, moves: PedMoveSet) {
        self.model = model; self.geometry = geometry; self.weights = weights; self.indices = indices; self.moves = moves
    }
}

/// Satu karakter di dunia: kerangka tulang SceneKit + skinner, diputar animasinya tiap frame.
final class PedInstance {
    let node = SCNNode()
    let template: PedTemplate
    private var frameNodes: [SCNNode] = []
    private var anim: PedAnim?
    private var animName = ""
    private var time: Float = 0
    private var prev: PedAnim?
    private var prevTime: Float = 0
    private var blend: Float = 1
    private var customDone = false
    /// Objek tempel yang sedang tampil: slot -> (seq, node).
    var attached: [Int: (seq: Int, node: SCNNode)] = [:]

    /// Node tulang GTA (id HAnim), untuk objek tempel.
    func bone(_ id: Int32) -> SCNNode? {
        for (i, f) in template.model.frames.enumerated() where f.boneId == id { return frameNodes[i] }
        return nil
    }

    /// Animasi dari server. Hasilnya false kalau animasi sekali-jalan sudah selesai.
    func playCustom(_ a: PedAnim, key: String, loop: Bool, freeze: Bool, dt: Float) -> Bool {
        if key != animName {
            prev = anim; prevTime = time
            anim = a; animName = key; time = 0
            blend = prev == nil ? 1 : 0
            customDone = false
        }
        let dur = max(a.duration, 0.01)
        if loop {
            time = (time + dt).truncatingRemainder(dividingBy: dur)
        } else {
            time = min(time + dt, dur - 0.001)
            if time >= dur - 0.002 && !freeze { customDone = true }
        }
        if let p = prev {
            prevTime = (prevTime + dt).truncatingRemainder(dividingBy: max(p.duration, 0.01))
            blend = min(1, blend + dt / 0.18)
            if blend >= 1 { prev = nil }
        }
        apply(a)
        return !customDone
    }

    init(_ t: PedTemplate) {
        template = t
        let m = t.model
        for f in m.frames {
            let n = SCNNode()
            n.simdOrientation = f.rot
            n.simdPosition = f.pos
            frameNodes.append(n)
        }
        for (i, f) in m.frames.enumerated() {
            if f.parent >= 0 && f.parent < frameNodes.count && f.parent != i { frameNodes[f.parent].addChildNode(frameNodes[i]) }
            else { node.addChildNode(frameNodes[i]) }
        }
        let geo = (t.geometry.copy() as? SCNGeometry) ?? t.geometry
        let n = min(m.nodeFrames.count, m.inverseBind.count)
        let bones = (0..<n).map { frameNodes[m.nodeFrames[$0]] }
        let inv = (0..<n).map { NSValue(scnMatrix4: SCNMatrix4(m.inverseBind[$0])) }
        let skinner = SCNSkinner(baseGeometry: geo, bones: bones, boneInverseBindTransforms: inv,
                                 boneWeights: t.weights, boneIndices: t.indices)
        skinner.skeleton = frameNodes[0]
        skinner.baseGeometryBindTransform = SCNMatrix4Identity
        let gn = SCNNode(geometry: geo)
        gn.skinner = skinner
        node.addChildNode(gn)
    }

    /// Pilih animasi dari kecepatan (m/s) lalu majukan waktunya.
    func animate(speed: Float, airborne: Bool, dt: Float, lib: AnimLibrary, fixed: String? = nil) {
        let mv = template.moves
        var name: String
        if let fixed, lib.has(fixed) { name = fixed }
        else if speed < 0.3 { name = mv.idle }
        else if speed < 3.0 { name = mv.walk }
        else if speed < 6.5 { name = mv.run }
        else { name = mv.sprint }
        if airborne && fixed == nil { name = "fall_fall" }
        if !lib.has(name) {
            let base = PedMoveSet.forGroup("man")
            name = speed < 0.3 ? base.idle : speed < 3 ? base.walk : speed < 6.5 ? base.run : base.sprint
        }
        if name != animName, let a = lib.anim(name) {
            prev = anim; prevTime = time
            anim = a; animName = name; time = 0
            blend = prev == nil ? 1 : 0
        }
        guard let a = anim else { return }
        var rate: Float = 1
        if fixed == nil, a.speed > 0.2, speed > 0.2 { rate = min(1.7, max(0.6, speed / a.speed)) }
        time = (time + dt * rate).truncatingRemainder(dividingBy: a.duration)
        if let p = prev {
            prevTime = (prevTime + dt).truncatingRemainder(dividingBy: p.duration)
            blend = min(1, blend + dt / 0.18)
            if blend >= 1 { prev = nil }
        }
        apply(a)
    }

    private func apply(_ a: PedAnim) {
        let m = template.model
        for (i, f) in m.frames.enumerated() where f.boneId >= 0 {
            guard let tr = a.tracks[f.boneId] else { continue }
            var (q, t) = a.sample(tr, time)
            if let p = prev, blend < 1, let ptr = p.tracks[f.boneId] {
                let (pq, pt) = p.sample(ptr, prevTime)
                var qq = q
                if simd_dot(pq.vector, qq.vector) < 0 { qq = simd_quatf(vector: -qq.vector) }
                q = simd_slerp(pq, qq, blend)
                if let pt, let tt = t { t = pt + (tt - pt) * blend }
            }
            let n = frameNodes[i]
            n.simdOrientation = q
            if f.boneId == 0, let t { n.simdPosition = SIMD3(f.pos.x, f.pos.y, t.z) }
        }
    }
}

/// Mengelola semua karakter yang tampil: pemain sendiri dan pemain lain di sekitar.
final class PedSystem {
    private weak var renderer: WorldRenderer?
    private let parent: SCNNode
    private var res: PedResources?
    private var templates: [Int: PedTemplate?] = [:]
    private var building = Set<Int>()

    private struct Slot {
        var inst: PedInstance?
        var skin: Int
        var shown = SIMD3<Float>(0, 0, 0)
        var angle: Float = 0
        var last = SIMD3<Float>(0, 0, 0)
        var speed: Float = 0
        var placed = false
    }
    private var me = Slot(inst: nil, skin: -1)
    private var others: [Int: Slot] = [:]
    private var frameCount = 0

    init(renderer: WorldRenderer, parent: SCNNode) {
        self.renderer = renderer
        self.parent = parent
        Task { @MainActor in
            PedResources.get { [weak self] r in self?.res = r }
        }
    }

    var ready: Bool { res != nil }

    /// Posisi pemain lain seperti yang sedang digambar (untuk nama dan label di atas kepala).
    func shownPos(_ id: Int) -> SIMD3<Float>? {
        guard let s = others[id], s.placed, let inst = s.inst, !inst.node.isHidden else { return nil }
        return s.shown
    }

    /// Pemain sendiri. `speed` dalam m/s.
    func updateMe(pos: SIMD3<Float>, angle: Float, speed: Float, airborne: Bool, dt: Float,
                  seated: (pos: SIMD3<Float>, rot: simd_quatf, anim: String)? = nil) -> Bool {
        let skin = PedLive.shared.mySkin
        if me.skin != skin || me.inst == nil {
            if let t = template(skin) {
                me.inst?.node.removeFromParentNode()
                me.inst = PedInstance(t)
                parent.addChildNode(me.inst!.node)
                me.skin = skin
            } else if me.skin != skin {
                me.inst?.node.removeFromParentNode(); me.inst = nil
            }
        }
        guard let inst = me.inst, let res else { return false }
        if let seated {
            syncAttach(inst, key: -1)
            inst.node.simdPosition = seated.pos
            inst.node.simdOrientation = seated.rot
            inst.animate(speed: 0, airborne: false, dt: dt, lib: res.anims, fixed: seated.anim)
            return true
        }
        inst.node.simdPosition = pos
        inst.node.simdOrientation = simd_quatf(angle: angle * .pi / 180, axis: SIMD3(0, 0, 1))
        syncAttach(inst, key: -1)
        // animasi dari server berhenti kalau pemain bergerak sendiri
        if PedLive.shared.plays[-1] != nil, speed > 0.6 || airborne { PedLive.shared.plays[-1] = nil }
        if !playServer(inst, key: -1, dt: dt, res: res) {
            inst.animate(speed: speed, airborne: airborne, dt: dt, lib: res.anims)
        }
        return true
    }

    func setMeHidden(_ h: Bool) {
        if let n = me.inst?.node, n.isHidden != h { n.isHidden = h }
    }

    /// Pemain lain dari server, dihaluskan di antara paket posisi.
    func updateOthers(dt: Float, center: SIMD3<Float>) -> Set<Int> {
        frameCount += 1
        var drawn = Set<Int>()
        guard let res else { return drawn }
        let live = PedLive.shared.remotes
        for (id, s) in others where live[id] == nil {
            s.inst?.node.removeFromParentNode(); others[id] = nil
        }
        for (id, r) in live {
            var seated: (pos: SIMD3<Float>, rot: simd_quatf)?
            if r.inVehicle {
                guard let st = renderer?.vehicles.seat(vehicle: r.vehicle, seat: r.seat) else {
                    others[id]?.inst?.node.isHidden = true
                    continue
                }
                seated = st
            }
            var s = others[id] ?? Slot(inst: nil, skin: -1)
            if s.skin != r.skin || s.inst == nil {
                if let t = template(r.skin) {
                    s.inst?.node.removeFromParentNode()
                    s.inst = PedInstance(t)
                    parent.addChildNode(s.inst!.node)
                    s.skin = r.skin
                } else {
                    others[id] = s
                    continue
                }
            }
            if let seated, let inst = s.inst {
                syncAttach(inst, key: id)
                s.shown = seated.pos; s.last = seated.pos; s.placed = true
                inst.node.isHidden = false
                inst.node.simdPosition = seated.pos
                inst.node.simdOrientation = seated.rot
                inst.animate(speed: 0, airborne: false, dt: dt, lib: res.anims, fixed: r.seat == 0 ? "car_sit" : "car_sitp")
                drawn.insert(id)
                others[id] = s
                continue
            }
            if !s.placed { s.shown = r.pos; s.last = r.pos; s.angle = r.angle; s.placed = true }
            let d = r.pos - s.shown
            if simd_length(d) > 25 { s.shown = r.pos } else { s.shown += d * min(1, dt * 9) }
            var da = (r.angle - s.angle).truncatingRemainder(dividingBy: 360)
            if da > 180 { da -= 360 }; if da < -180 { da += 360 }
            s.angle += da * min(1, dt * 10)
            let moved = SIMD2(s.shown.x - s.last.x, s.shown.y - s.last.y)
            let v = dt > 0 ? simd_length(moved) / dt : 0
            s.speed += (min(v, 12) - s.speed) * min(1, dt * 6)
            s.last = s.shown
            let dist = simd_distance(SIMD2(s.shown.x, s.shown.y), SIMD2(center.x, center.y))
            if let inst = s.inst {
                inst.node.isHidden = dist > 160
                inst.node.simdPosition = s.shown
                inst.node.simdOrientation = simd_quatf(angle: s.angle * .pi / 180, axis: SIMD3(0, 0, 1))
                if dist < 70 { syncAttach(inst, key: id) }
                // yang jauh cukup dianimasikan sesekali
                if dist < 70 || (frameCount + id) % 4 == 0 {
                    let step = dist < 70 ? dt : dt * 4
                    if !playServer(inst, key: id, dt: step, res: res) {
                        inst.animate(speed: s.speed, airborne: false, dt: step, lib: res.anims)
                    }
                }
                drawn.insert(id)
            }
            others[id] = s
        }
        return drawn
    }

    /// Putar animasi dari server kalau ada. false = pakai animasi gerak biasa.
    private func playServer(_ inst: PedInstance, key: Int, dt: Float, res: PedResources) -> Bool {
        guard let p = PedLive.shared.plays[key] else { return false }
        let lib: AnimLibrary?
        if p.lib.lowercased() == "ped" { lib = res.anims } else { lib = AnimStore.shared.library(p.lib) }
        guard let lib else { return false }   // pustaka belum terunduh
        guard let name = lib.find(p.name), let a = lib.anim(name) else {
            PedLive.shared.plays[key] = nil
            return false
        }
        if inst.playCustom(a, key: "\(p.seq)|\(name)", loop: p.loop, freeze: p.freeze, dt: dt) { return true }
        if PedLive.shared.plays[key]?.seq == p.seq { PedLive.shared.plays[key] = nil }
        return false
    }

    /// Tulang SA-MP (1-18) ke id tulang GTA.
    private static let sampBones: [Int: Int32] = [
        1: 3, 2: 5, 3: 32, 4: 22, 5: 34, 6: 24, 7: 41, 8: 51, 9: 43, 10: 53,
        11: 52, 12: 42, 13: 33, 14: 23, 15: 31, 16: 21, 17: 4, 18: 8,
    ]
    private var attachModels: [Int: SCNNode?] = [:]
    private var attachBuilding = Set<Int>()

    /// Samakan objek tempel karakter dengan data server.
    private func syncAttach(_ inst: PedInstance, key: Int) {
        var want = PedLive.shared.attached[key] ?? [:]
        // senjata di tangan kanan, sebagai slot tempel khusus
        let weapon = key == -1 ? WeaponLive.shared.current : (PedLive.shared.remotes[key]?.weapon ?? 0)
        let wm = WeaponInfo.get(weapon).model
        if wm > 0 {
            want[100] = PedLive.Attach(model: wm, bone: 6, off: .zero, rot: .zero, scale: SIMD3(1, 1, 1), seq: -1000 - wm)
        }
        for (slot, a) in inst.attached where want[slot]?.seq != a.seq {
            a.node.removeFromParentNode()
            inst.attached[slot] = nil
        }
        for (slot, a) in want where inst.attached[slot] == nil {
            guard let tpl = attachModel(a.model) else { continue }
            let gta = Self.sampBones[a.bone] ?? 3
            guard let bone = inst.bone(gta) ?? inst.bone(3) else { continue }
            let n = tpl.clone()
            n.simdPosition = a.off
            n.simdOrientation = ObjectLive.rotation(a.rot.x, a.rot.y, a.rot.z)
            n.simdScale = a.scale
            bone.addChildNode(n)
            inst.attached[slot] = (a.seq, n)
        }
    }

    private func attachModel(_ model: Int) -> SCNNode? {
        if let t = attachModels[model] { return t }
        guard let renderer, !attachBuilding.contains(model) else { return nil }
        attachBuilding.insert(model)
        renderer.buildQueue.async { [weak self, weak renderer] in
            let tpl = renderer?.modelTemplate(Int32(model))
            DispatchQueue.main.async {
                self?.attachBuilding.remove(model)
                self?.attachModels[model] = tpl
            }
        }
        return nil
    }

    /// Template skin; kalau belum ada, dibangun di antrean latar dan nil dulu.
    private func template(_ skin: Int) -> PedTemplate? {
        guard let res, let renderer else { return nil }
        if let t = templates[skin] { return t }
        guard !building.contains(skin) else { return nil }
        building.insert(skin)
        // skin custom 0.3.DL: berkas PC yang diunduh dari server; kalau gagal dibaca, skin dasarnya
        var dlDff: UInt32 = 0, dlTxd: UInt32 = 0, dlBase = 0
        let isCustom = skin > 20000 && SampBridge.dlFiles(forModel: skin, dff: &dlDff, txd: &dlTxd, base: &dlBase)
        let entry = res.catalog.entry(isCustom ? dlBase : skin)
        renderer.buildQueue.async { [weak self, weak renderer] in
            var t: PedTemplate?
            if isCustom, let renderer, let dff = DLStore.shared.data(dlDff, kind: 1), let m = PedReader.read(dff) {
                t = renderer.pedTemplate(m, txd: renderer.customTxd(dlTxd), moves: PedMoveSet.forGroup(entry?.animGroup ?? ""))
            }
            if t == nil, let entry, let renderer, let dff = renderer.worldData.img.read(entry.model + ".dff"), let m = PedReader.read(dff) {
                t = renderer.pedTemplate(m, txd: entry.txd, moves: PedMoveSet.forGroup(entry.animGroup))
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.building.remove(skin)
                self.templates[skin] = t
            }
        }
        return nil
    }
}

extension WorldRenderer {
    /// Dipanggil di antrean build: geometri + materi skin.
    func pedTemplate(_ m: PedModel, txd: String, moves: PedMoveSet) -> PedTemplate? {
        let mesh = m.mesh
        guard !mesh.positions.isEmpty else { return nil }
        var sources: [SCNGeometrySource] = [SCNGeometrySource(vertices: mesh.positions.map { SCNVector3($0.x, $0.y, $0.z) })]
        if let n = mesh.normals, n.count == mesh.positions.count {
            sources.append(SCNGeometrySource(normals: n.map { SCNVector3($0.x, $0.y, $0.z) }))
        }
        if let uv = mesh.uvs, uv.count == mesh.positions.count {
            sources.append(SCNGeometrySource(textureCoordinates: uv.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }))
        }
        var elements: [SCNGeometryElement] = []
        var mats: [SCNMaterial] = []
        for part in mesh.parts {
            elements.append(SCNGeometryElement(indices: part.indices, primitiveType: .triangles))
            let mat = part.material < mesh.materials.count ? mesh.materials[part.material] : ModelMesh.Material(texture: nil, color: SIMD4(255, 255, 255, 255))
            let sm = material(mat, txd: txd, prelit: false)
            sm.lightingModel = .lambert
            mats.append(sm)
        }
        let g = SCNGeometry(sources: sources, elements: elements)
        g.materials = mats
        let wData = m.weights.withUnsafeBufferPointer { Data(buffer: $0) }
        let w = SCNGeometrySource(data: wData, semantic: .boneWeights, vectorCount: m.weights.count, usesFloatComponents: true,
                                  componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let iData = m.bones.withUnsafeBufferPointer { Data(buffer: $0) }
        let i = SCNGeometrySource(data: iData, semantic: .boneIndices, vectorCount: m.bones.count, usesFloatComponents: false,
                                  componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8)
        return PedTemplate(model: m, geometry: g, weights: w, indices: i, moves: moves)
    }
}
