import AVFoundation
import Foundation
import SceneKit
import SwiftUI
import simd

/// Kendaraan dari server, ditulis sesi jaringan dan dibaca tampilan 3D (main thread).
final class VehicleLive: ObservableObject {
    static let shared = VehicleLive()

    struct Car {
        var model: Int
        var pos: SIMD3<Float>
        var rot: simd_quatf
        var c1: Int
        var c2: Int
        var interior: Int
        var health: Float
        var locked = false
        var engine = -1          // -1 belum diatur server, 0 mati, 1 hidup
        var driver = -1          // pemain lain yang menyetir (-1 tidak ada)
        var vel = SIMD3<Float>(0, 0, 0)
        var stamp: CFTimeInterval = 0
        var seq = 0              // naik tiap server memindah/memutar kendaraan
        var lights = -1          // -1 belum diatur server, 0 mati, 1 nyala
        var siren = false
        var lightDamage = 0      // bit lampu rusak dari server
        var burnStart: CFTimeInterval = 0
    }

    var cars: [Int: Car] = [:]
    var myId = -1
    /// jam di dunia game (dari SetPlayerTime / SetWorldTime) untuk lampu otomatis malam hari
    var hour = 12
    /// lampu kendaraan sendiri dinyalakan/dimatikan pemain lewat tombol (nil = ikut server/otomatis)
    var myLights: Bool?
    /// kendaraan sendiri meledak: dibaca sesi untuk melapor ke server
    var onExplode: ((Int, Bool) -> Void)?
    /// kendaraan yang baru meledak, untuk efek di dunia 3D
    var explosions: [Int] = []

    // perintah dari server untuk pemain sendiri (dibaca tampilan 3D)
    var putIn: (id: Int, seat: Int)?
    var removed = false

    // dari tombol layar
    enum Request { case enterDriver, enterPassenger, exit }
    var request: Request?

    // untuk tombol layar
    @Published var near: Int?
    @Published var inside = false
    @Published var notice: String?
    @Published var driving = false
    @Published var flying = false
    @Published var lightsOn = false

    func reset() {
        cars = [:]; putIn = nil; removed = false; request = nil; explosions = []
        near = nil; inside = false; notice = nil; driving = false; flying = false; myLights = nil; lightsOn = false
    }

    /// Lampu menyala? Server menang kalau sudah mengatur; kalau tidak, nyala malam hari saat mesin hidup.
    func lightsShown(_ id: Int, _ c: Car, mine: Bool) -> Bool {
        if mine, let m = myLights { return m }
        if c.lights >= 0 { return c.lights == 1 }
        let night = hour >= 20 || hour < 6
        return night && c.engine != 0 && (c.driver >= 0 || mine)
    }

    static func rotation(angle deg: Float) -> simd_quatf {
        simd_quatf(angle: deg * .pi / 180, axis: SIMD3(0, 0, 1))
    }

    func handle(_ e: SampEventObj) {
        let now = CACurrentMediaTime()
        switch e.kind {
        case .joined:
            myId = e.a
        case .vehicleIn:
            cars[e.a] = Car(model: e.b, pos: SIMD3(e.x, e.y, e.z), rot: Self.rotation(angle: e.angle),
                            c1: Int(e.color & 0xFF), c2: Int((e.color >> 8) & 0xFF), interior: e.eventId,
                            health: e.value > 0 ? e.value : 1000, stamp: now)
        case .vehicleOut:
            cars.removeValue(forKey: e.a)
        case .vehiclePos:
            cars[e.a]?.pos = SIMD3(e.x, e.y, e.z)
            cars[e.a]?.seq += 1
        case .vehicleAngle:
            cars[e.a]?.rot = Self.rotation(angle: e.angle)
            cars[e.a]?.seq += 1
        case .vehicleHealth:
            cars[e.a]?.health = e.value
            if e.value > 250 { cars[e.a]?.burnStart = 0 }
        case .vehicleLights:
            if e.b >= 0 { cars[e.a]?.lights = e.b }
            if e.eventId >= 0 { cars[e.a]?.siren = e.eventId == 1 }
        case .vehicleDamage:
            cars[e.a]?.lightDamage = e.b
        case .vehicleParams:
            if e.b >= 0 { cars[e.a]?.locked = e.b == 1 }
            if e.eventId >= 0 { cars[e.a]?.engine = e.eventId }
        case .putInVehicle:
            putIn = (e.a, e.b)
            removed = false
        case .removeFromVehicle:
            removed = true
            putIn = nil
        case .remoteSync:
            if e.b == 1 {
                let vid = e.eventId
                guard var c = cars[vid] else { break }
                if e.style == 0 {
                    c.pos = SIMD3(e.x, e.y, e.z)
                    if e.haveQuat {
                        // SA-MP mengirim konjugat rotasi
                        let q = simd_quatf(ix: -e.qx, iy: -e.qy, iz: -e.qz, r: e.qw)
                        if q.length > 0.5 { c.rot = q.normalized }
                    }
                    c.vel = SIMD3(e.vx, e.vy, e.vz) * 50
                    c.driver = e.a
                    c.stamp = now
                    if e.carHp >= 0 { c.health = e.carHp }
                    c.siren = e.special & 1 != 0
                } else if c.driver < 0 || now - c.stamp > 1.5 {
                    c.pos = SIMD3(e.x, e.y, e.z)
                    c.stamp = now
                }
                cars[vid] = c
            } else {
                for (id, c) in cars where c.driver == e.a { cars[id]?.driver = -1; cars[id]?.vel = .zero }
            }
        case .playerOut:
            for (id, c) in cars where c.driver == e.a { cars[id]?.driver = -1; cars[id]?.vel = .zero }
        default:
            break
        }
    }

    func showNotice(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.notice == text { self?.notice = nil }
        }
    }
}

/// Satu kendaraan yang tampil.
final class VehicleInstance {
    let node: SCNNode
    let template: VehicleTemplate
    var model: Int
    var colors: (Int, Int)
    var shownPos: SIMD3<Float>
    var shownRot: simd_quatf
    var lastPos: SIMD3<Float>
    var spin: Float = 0
    var steer: Float = 0
    private var wheels: [(holder: SCNNode, spin: SCNNode, front: Bool, left: Bool)] = []
    private var ownGeo = Set<String>()
    private var lightState: (on: Bool, damage: Int)?
    private var beam: SCNNode?
    private var smoke: SCNNode?
    private var fire: SCNNode?
    private var rotorNodes: [(node: SCNNode, axis: SIMD3<Float>)] = []
    private var rotorAngle: Float = 0
    private var rotorSpeed: Float = 0

    init(template: VehicleTemplate, model: Int, colors: (Int, Int), palette: CarPalette, pos: SIMD3<Float>, rot: simd_quatf) {
        self.template = template
        self.model = model
        self.colors = colors
        node = template.node.clone()
        shownPos = pos
        shownRot = rot
        lastPos = pos
        for name in ["wheel_lf_dummy", "wheel_rf_dummy", "wheel_lb_dummy", "wheel_rb_dummy", "wheel_lm_dummy", "wheel_rm_dummy"] {
            if let h = node.childNode(withName: name, recursively: false), let s = h.childNode(withName: "spin", recursively: false) {
                wheels.append((h, s, name.contains("f_"), name.hasPrefix("wheel_l")))
            }
        }
        for r in template.rotors {
            if let n = node.childNode(withName: r.node, recursively: false) { rotorNodes.append((n, r.axis)) }
        }
        paint(palette)
    }

    /// Geometri milik kendaraan ini saja (disalin sekali) supaya perubahan materi tidak menular.
    private func ownGeometry(_ name: String) -> SCNGeometry? {
        var target = node.childNode(withName: name, recursively: false)
        if name.hasPrefix("wheel_") { target = target?.childNode(withName: "spin", recursively: false) }
        guard let n = target, let g = n.geometry else { return nil }
        if ownGeo.contains(name) { return g }
        guard let c = g.copy() as? SCNGeometry else { return g }
        c.materials = g.materials.map { ($0.copy() as? SCNMaterial) ?? $0 }
        n.geometry = c
        ownGeo.insert(name)
        return c
    }

    /// Ganti materi cat dengan warna kendaraan ini (geometri disalin supaya tidak mengubah kendaraan lain).
    func paint(_ palette: CarPalette) {
        for p in template.paint {
            guard let geo = ownGeometry(p.node), p.material < geo.materials.count else { continue }
            let color = palette.color(p.slot == 1 ? colors.0 : colors.1)
            let m = geo.materials[p.material]
            if m.diffuse.contents is UIColor { m.diffuse.contents = color } else { m.multiply.contents = color }
        }
    }

    /// Lampu depan putih dan belakang merah menyala; sorot cahaya di jalan depan kendaraan.
    func setLights(_ on: Bool, damage: Int) {
        if lightState?.on == on && lightState?.damage == damage { return }
        lightState = (on, damage)
        // bit kerusakan lampu SA-MP: 1 depan kiri, 4 depan kanan, 64 belakang
        let frontBroken = damage & 5 == 5
        let rearBroken = damage & 64 != 0
        for l in template.lights {
            guard let g = ownGeometry(l.node), l.material < g.materials.count else { continue }
            let lit = on && !(l.front ? frontBroken : rearBroken)
            g.materials[l.material].emission.contents = lit
                ? (l.front ? UIColor(white: 1, alpha: 1) : UIColor(red: 1, green: 0.08, blue: 0.05, alpha: 1))
                : UIColor.black
        }
        let wantBeam = on && !frontBroken && !template.isBoat
        if wantBeam && beam == nil {
            let plane = SCNPlane(width: 5, height: 11)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = VehicleInstance.glow
            m.blendMode = .add
            m.writesToDepthBuffer = false
            m.isDoubleSided = true
            m.transparency = 0.55
            plane.materials = [m]
            let b = SCNNode(geometry: plane)
            // bidang datar di tanah depan kendaraan (model: +Y maju, +Z atas)
            b.simdPosition = SIMD3(0, template.headlight.y + 5.2, -template.groundOffset + 0.08)
            b.renderingOrder = 5
            node.addChildNode(b)
            beam = b
        }
        beam?.isHidden = !wantBeam
    }

    /// Asap saat rusak, api saat hampir meledak.
    func setDamage(health: Float) {
        let wantSmoke = health < 450 && health > 0
        let wantFire = health < 250 && health > 0
        if wantSmoke && smoke == nil {
            smoke = emitter(VehicleInstance.particles(fire: false))
        }
        smoke?.isHidden = !wantSmoke
        if wantFire && fire == nil {
            fire = emitter(VehicleInstance.particles(fire: true))
        }
        fire?.isHidden = !wantFire
    }

    private func emitter(_ p: SCNParticleSystem) -> SCNNode {
        let n = SCNNode()
        n.simdPosition = SIMD3(0, max(0.5, template.headlight.y - 0.9), template.headlight.z + 0.35)
        n.addParticleSystem(p)
        node.addChildNode(n)
        return n
    }

    /// Ledakan sekali saja di posisi kendaraan.
    func explode() {
        let n = SCNNode()
        n.simdPosition = SIMD3(0, 0, 0.6)
        let p = VehicleInstance.particles(fire: true)
        p.birthRate = 900
        p.emissionDuration = 0.25
        p.loops = false
        p.particleLifeSpan = 1.1
        p.particleVelocity = 7
        p.particleVelocityVariation = 4
        p.spreadingAngle = 180
        p.particleSize = 0.9
        n.addParticleSystem(p)
        node.addChildNode(n)
        n.runAction(.sequence([.wait(duration: 2.5), .removeFromParentNode()]))
    }

    /// Putar baling-baling helikopter/pesawat.
    func spinRotors(dt: Float, running: Bool) {
        guard !rotorNodes.isEmpty else { return }
        rotorSpeed += ((running ? 28 : 0) - rotorSpeed) * min(1, dt * 0.8)
        rotorAngle = (rotorAngle + rotorSpeed * dt).truncatingRemainder(dividingBy: .pi * 2)
        for r in rotorNodes { r.node.simdOrientation = simd_quatf(angle: rotorAngle, axis: r.axis) }
    }

    static let glow: UIImage = radial(size: 64, inner: UIColor(red: 1, green: 0.95, blue: 0.8, alpha: 1))
    static let puff: UIImage = radial(size: 32, inner: .white)

    private static func radial(size: CGFloat, inner: UIColor) -> UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return r.image { ctx in
            let colors = [inner.cgColor, inner.withAlphaComponent(0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
            let c = CGPoint(x: size / 2, y: size / 2)
            ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: size / 2, options: [])
        }
    }

    static func particles(fire: Bool) -> SCNParticleSystem {
        let p = SCNParticleSystem()
        p.particleImage = puff
        p.birthRate = fire ? 45 : 16
        p.particleLifeSpan = fire ? 0.55 : 1.8
        p.particleLifeSpanVariation = 0.3
        p.particleVelocity = fire ? 1.6 : 1.3
        p.particleVelocityVariation = 0.6
        p.emittingDirection = SCNVector3(0, 0, 1)
        p.spreadingAngle = fire ? 25 : 18
        p.particleSize = fire ? 0.45 : 0.6
        p.particleSizeVariation = 0.25
        p.particleColor = fire ? UIColor(red: 1, green: 0.45, blue: 0.1, alpha: 0.9) : UIColor(white: 0.25, alpha: 0.55)
        p.particleColorVariation = SCNVector4(0.05, 0.1, 0.1, 0.1)
        p.blendMode = fire ? .additive : .alpha
        p.isLightingEnabled = false
        p.isAffectedByGravity = false
        p.emitterShape = SCNSphere(radius: 0.25)
        let grow = CAKeyframeAnimation()
        grow.values = [0.6, 1.0, fire ? 0.2 : 2.6]
        grow.keyTimes = [0, 0.3, 1]
        p.propertyControllers = [.size: SCNParticlePropertyController(animation: grow)]
        return p
    }

    /// Putar roda menurut jarak tempuh, roda depan ikut belok.
    func roll(distance: Float, steer s: Float) {
        guard !wheels.isEmpty, template.wheelRadius > 0.05 else { return }
        spin = (spin + distance / template.wheelRadius).truncatingRemainder(dividingBy: .pi * 2)
        steer += (s - steer) * 0.3
        for w in wheels {
            // roda kiri diputar 180° di sumbu Z, jadi arah putarnya terbalik
            w.spin.simdOrientation = simd_quatf(angle: w.left ? spin : -spin, axis: SIMD3(1, 0, 0))
            let base: Float = w.left ? .pi : 0
            w.holder.simdOrientation = simd_quatf(angle: base + (w.front ? steer : 0), axis: SIMD3(0, 0, 1))
        }
    }

    /// Posisi & arah kursi di dunia.
    func seat(_ i: Int) -> (pos: SIMD3<Float>, rot: simd_quatf) {
        let s = template.seats[max(0, min(template.seats.count - 1, i))]
        return (shownPos + shownRot.act(s), shownRot)
    }
}

/// Menggambar semua kendaraan di sekitar pemain.
final class VehicleSystem {
    private weak var renderer: WorldRenderer?
    private let parent: SCNNode
    private(set) var res: VehicleResources?
    private var templates: [Int: VehicleTemplate?] = [:]
    private var building = Set<Int>()
    private(set) var shown: [Int: VehicleInstance] = [:]

    /// Kendaraan yang sedang disetir sendiri: posisi persisnya dari pengendali, bukan dari server.
    var mine: (id: Int, pos: SIMD3<Float>, rot: simd_quatf, steer: Float)?

    init(renderer: WorldRenderer, parent: SCNNode) {
        self.renderer = renderer
        self.parent = parent
        Task { @MainActor in
            VehicleResources.get { [weak self] r in self?.res = r }
        }
    }

    func template(model: Int) -> VehicleTemplate? {
        guard let res, let renderer else { return nil }
        if let t = templates[model] { return t }
        guard !building.contains(model), let entry = res.catalog.cars[model] else { return nil }
        building.insert(model)
        renderer.buildQueue.async { [weak self, weak renderer] in
            let t = renderer?.vehicleTemplate(entry)
            DispatchQueue.main.async {
                guard let self else { return }
                self.building.remove(model)
                self.templates[model] = t
            }
        }
        return nil
    }

    func update(dt: Float, center: SIMD3<Float>, area: Int32) {
        guard let res else { return }
        for id in VehicleLive.shared.explosions { explode(id) }
        VehicleLive.shared.explosions.removeAll()
        let live = VehicleLive.shared.cars
        let now = CACurrentMediaTime()
        for (id, inst) in shown {
            guard let c = live[id] else { inst.node.removeFromParentNode(); shown[id] = nil; continue }
            let far = simd_distance(SIMD2(c.pos.x, c.pos.y), SIMD2(center.x, center.y)) > 260
            if far || Int32(c.interior) != area || c.model != inst.model {
                inst.node.removeFromParentNode(); shown[id] = nil
            }
        }
        for (id, c) in live {
            guard Int32(c.interior) == area,
                  simd_distance(SIMD2(c.pos.x, c.pos.y), SIMD2(center.x, center.y)) < 240 else { continue }
            var inst = shown[id]
            if inst == nil {
                guard let t = template(model: c.model) else { continue }
                let i = VehicleInstance(template: t, model: c.model, colors: (c.c1, c.c2), palette: res.palette, pos: c.pos, rot: c.rot)
                parent.addChildNode(i.node)
                shown[id] = i
                inst = i
            }
            guard let inst else { continue }
            if inst.colors != (c.c1, c.c2) {
                inst.colors = (c.c1, c.c2)
                inst.paint(res.palette)
            }
            var steer: Float = 0
            if let m = mine, m.id == id {
                inst.shownPos = m.pos
                inst.shownRot = m.rot
                steer = m.steer
            } else {
                // tebak maju sedikit dengan kecepatan terakhir, lalu haluskan
                let age = Float(min(0.4, max(0, now - c.stamp)))
                let target = c.driver >= 0 ? c.pos + c.vel * age : c.pos
                let d = target - inst.shownPos
                if simd_length(d) > 20 { inst.shownPos = target } else { inst.shownPos += d * min(1, dt * 10) }
                inst.shownRot = simd_slerp(inst.shownRot, c.rot, min(1, dt * 10))
            }
            let moved = inst.shownPos - inst.lastPos
            let fwd = inst.shownRot.act(SIMD3(0, 1, 0))
            inst.roll(distance: simd_dot(moved, fwd), steer: steer)
            inst.lastPos = inst.shownPos
            inst.node.simdPosition = inst.shownPos
            inst.node.simdOrientation = inst.shownRot
            let isMine = mine?.id == id
            let lit = VehicleLive.shared.lightsShown(id, c, mine: isMine)
            inst.setLights(lit, damage: c.lightDamage)
            inst.setDamage(health: c.health)
            inst.spinRotors(dt: dt, running: c.engine != 0 && c.health > 250 && (c.driver >= 0 || isMine))
            if isMine, VehicleLive.shared.lightsOn != lit { VehicleLive.shared.lightsOn = lit }
        }
    }

    /// Efek ledakan untuk kendaraan yang sedang tampil.
    func explode(_ id: Int) { shown[id]?.explode() }

    func seat(vehicle id: Int, seat: Int) -> (pos: SIMD3<Float>, rot: simd_quatf)? {
        shown[id]?.seat(seat)
    }

    /// Kendaraan terdekat yang bisa dinaiki dari posisi pemain.
    func nearest(to p: SIMD3<Float>, area: Int32) -> Int? {
        var best: (Int, Float)?
        for (id, c) in VehicleLive.shared.cars where Int32(c.interior) == area {
            let reach = max(3.2, (templates[c.model]??.length ?? 4.5) / 2 + 1.6)
            let d = simd_distance(c.pos, p)
            if d < reach, abs(c.pos.z - p.z) < 3, d < (best?.1 ?? .greatestFiniteMagnitude) { best = (id, d) }
        }
        return best?.0
    }
}

/// Hasil satu langkah menyetir untuk dikirim ke server.
struct CarMove {
    var vehicleId: Int
    var seat: Int
    var pos: SIMD3<Float>
    var rot: simd_quatf
    var velocity: SIMD3<Float>   // satuan GTA per frame
    var carHealth: Float
    var keys: Int
    var upDown: Int
    var leftRight: Int
    var speed: Float              // m/s
    var steer: Float              // radian roda depan
}

/// Pengendali kendaraan sederhana ala arcade: gas/rem dari joystick, belok, mengikuti tanah dari data tabrakan.
final class CarController {
    private(set) var vehicleId = -1
    private(set) var seat = 0
    private(set) var pos = SIMD3<Float>(0, 0, 0)
    private(set) var heading: Float = 0      // radian, cara GTA (0 = utara, berlawanan jarum jam)
    private(set) var speed: Float = 0        // m/s, maju positif
    private(set) var steer: Float = 0
    private var pitch: Float = 0
    private var vz: Float = 0
    private var groundOffset: Float = 0.7
    private var halfLength: Float = 2.2
    private var maxForward: Float = 46
    private var accel: Float = 9
    private var boat = false
    private var heli = false
    private var plane = false
    private var health: Float = 1000
    private var seq = 0
    private var roll: Float = 0
    private var exploded = false
    private var burnSince: CFTimeInterval = 0

    var flies: Bool { heli || plane }

    var active: Bool { vehicleId >= 0 }
    var driving: Bool { active && seat == 0 }
    var rot: simd_quatf {
        simd_quatf(angle: heading, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: roll, axis: SIMD3(0, 1, 0))
    }

    func start(id: Int, seat s: Int, car: VehicleLive.Car, template: VehicleTemplate?) {
        vehicleId = id
        seat = s
        pos = car.pos
        let f = car.rot.act(SIMD3(0, 1, 0))
        heading = atan2(-f.x, f.y)
        pitch = 0
        speed = 0
        vz = 0
        steer = 0
        seq = car.seq
        health = car.health
        roll = 0
        exploded = false
        burnSince = 0
        heli = false; plane = false
        if let t = template {
            groundOffset = t.groundOffset
            halfLength = max(1, t.length / 2 - 0.4)
            boat = t.isBoat
            heli = t.isHeli
            plane = t.isPlane
            switch t.type {
            case "bike": maxForward = 48; accel = 10
            case "bmx": maxForward = 14; accel = 5
            case "mtruck", "quad": maxForward = 30; accel = 7
            case "boat": maxForward = 34; accel = 7
            case "plane": maxForward = 75; accel = 10
            case "heli": maxForward = 38; accel = 8
            default: maxForward = 46; accel = 9
            }
        }
    }

    /// Kurangi darah kendaraan sendiri (tabrakan/jatuh) dan simpan supaya ikut terkirim ke server.
    private func damage(_ amount: Float) {
        guard amount > 0, !exploded else { return }
        health = max(0, health - amount)
        VehicleLive.shared.cars[vehicleId]?.health = health
    }

    /// Terbakar lebih dari 5 detik: meledak. Pemain di dalam ikut mati.
    private func checkBurn() {
        guard !exploded else { return }
        if health >= 250 { burnSince = 0; return }
        let now = CACurrentMediaTime()
        if burnSince == 0 { burnSince = now }
        if now - burnSince > 5 || health <= 0 {
            exploded = true
            health = 0
            let live = VehicleLive.shared
            live.cars[vehicleId]?.health = 0
            live.explosions.append(vehicleId)
            live.removed = true
            live.onExplode?(vehicleId, true)
        }
    }

    func stop() { vehicleId = -1; seat = 0; speed = 0 }

    /// Satu langkah. Penumpang ikut posisi kendaraan dari server.
    func step(dt: Float, collision: WorldCollision, area: Int32) -> CarMove? {
        guard active, dt > 0 else { return nil }
        let live = VehicleLive.shared
        guard let car = live.cars[vehicleId] else { return nil }
        health = car.health
        let old = pos
        if seat != 0 {
            pos = car.pos
            let f = car.rot.act(SIMD3(0, 1, 0))
            heading = atan2(-f.x, f.y)
            let vel = (pos - old) / dt / 50
            return CarMove(vehicleId: vehicleId, seat: seat, pos: pos, rot: car.rot, velocity: simd_length(vel) < 10 ? vel : .zero,
                           carHealth: health, keys: 0, upDown: 0, leftRight: 0, speed: simd_length(vel) * 50, steer: 0)
        }
        // server memindah kendaraan (SetVehiclePos / SetVehicleZAngle)
        if car.seq != seq {
            seq = car.seq
            pos = car.pos
            let f = car.rot.act(SIMD3(0, 1, 0))
            heading = atan2(-f.x, f.y)
            speed = 0; vz = 0
        }
        let xy = SIMD2(pos.x, pos.y)
        guard collision.ready(xy) else { return nil }
        checkBurn()
        if exploded { return nil }
        if heli { return flyHeli(dt: dt, collision: collision, area: area, car: car, old: old) }

        let input = PlayerInput.shared
        var stick = input.stick
        if simd_length(stick) < 0.15 { stick = .zero }
        let engineOn = car.engine != 0 && health > 250
        let throttle = engineOn ? stick.y : 0
        let brakeOnly = !engineOn && stick.y < -0.2

        // gas, rem, mundur
        if throttle > 0.05 {
            if speed < -0.5 { speed += 18 * throttle * dt }
            else { speed += accel * throttle * max(0.08, 1 - speed / maxForward) * dt }
        } else if throttle < -0.05 || brakeOnly {
            let t = brakeOnly ? 1 : -throttle
            if speed > 0.5 { speed -= 16 * t * dt }
            else if engineOn { speed -= 5 * t * max(0, 1 + speed / 12) * dt }
            else { speed = 0 }
        } else {
            let drag = (1.5 + 0.015 * speed * speed) * dt
            speed = abs(speed) <= drag ? 0 : speed - drag * (speed > 0 ? 1 : -1)
        }
        if input.sprint { // tombol rem tangan
            let b = 22 * dt
            speed = abs(speed) <= b ? 0 : speed - b * (speed > 0 ? 1 : -1)
        }
        speed = max(-14, min(maxForward, speed))

        // belok: joystick kanan = searah jarum jam (sudut GTA berkurang)
        let maxSteer: Float = 0.6
        steer += (-stick.x * maxSteer - steer) * min(1, dt * 7)
        let grip = min(1, abs(speed) / 4) * (1 - 0.5 * min(1, abs(speed) / 45))
        heading += steer * 2.4 * grip * (speed >= 0 ? 1 : -1) * dt
        let fwd = SIMD2<Float>(-sin(heading), cos(heading))

        // pesawat: di udara naik/turun mengikuti hidung pesawat
        var airborne = false
        if plane {
            let lift: Float = 22
            if speed > lift {
                let want: Float = input.ascend ? 0.32 : (input.descend ? -0.32 : 0)
                pitch += (want - pitch) * min(1, dt * 1.5)
            }
            roll += ((-stick.x * 0.5) * (speed > lift ? 1 : 0) - roll) * min(1, dt * 3)
            if speed > lift && (pitch > 0.05 || pos.z - groundOffset > (collision.ground(pos.x, pos.y, maxZ: pos.z) ?? -50) + 1.5) {
                airborne = true
                vz = speed * sin(pitch) - max(0, (lift + 6 - speed)) * 0.8
            }
        }

        var next = SIMD3(pos.x + fwd.x * speed * dt, pos.y + fwd.y * speed * dt, pos.z)
        let base = pos.z - groundOffset

        // tabrakan dinding: bola di depan, tengah, dan belakang badan kendaraan
        var hit: Float = 0
        for off in [halfLength, 0, -halfLength] {
            var c = SIMD3(next.x + fwd.x * off, next.y + fwd.y * off, base + 0.9)
            let before = c
            collision.pushOut(&c, radius: 0.9, minTop: base + 0.7)
            let push = SIMD2(c.x - before.x, c.y - before.y)
            if simd_length(push) > 0.001 {
                next.x += push.x; next.y += push.y
                hit = max(hit, simd_length(push))
            }
        }
        if hit > 0.02 {
            let impact = abs(speed)
            speed *= max(0.2, 1 - hit * 3)
            if impact > 7 { damage((impact - 7) * (plane ? 25 : 12)) }
        }

        // tanah di tengah, depan, belakang
        let top = base + 1.6
        let gC = collision.ground(next.x, next.y, maxZ: top)
        let gF = collision.ground(next.x + fwd.x * halfLength, next.y + fwd.y * halfLength, maxZ: top)
        let gB = collision.ground(next.x - fwd.x * halfLength, next.y - fwd.y * halfLength, maxZ: top)
        var feet = base
        if !airborne { vz -= 19.6 * dt }
        vz = max(vz, -40)
        let fall = feet + vz * dt
        var ground = [gC, gF, gB].compactMap { $0 }.max()
        if boat || ground == nil, area == 0 { ground = max(ground ?? -0.3, -0.3) }
        if let g = ground {
            if fall <= g {
                if vz < -13 { damage((-vz - 13) * 30) }
                if airborne && pitch < -0.15 { damage(400) }   // menukik ke tanah
                feet = g; vz = 0
            } else { feet = fall }
        } else {
            feet = fall
            if old.z - groundOffset - feet > 30 { feet = old.z - groundOffset; vz = 0 }
        }
        next.z = feet + groundOffset
        if airborne && feet > (ground ?? -50) + 0.5 {
            // di udara: hidung tetap seperti yang diatur pilot
        } else if let f = gF, let b = gB {
            let target = atan2(f - b, halfLength * 2)
            pitch += (max(-0.6, min(0.6, target)) - pitch) * min(1, dt * 8)
        } else {
            pitch += (0 - pitch) * min(1, dt * 4)
        }
        pos = next

        let vel = (pos - old) / dt / 50
        var keys = 0
        if throttle > 0.05 { keys |= 8 }        // gas
        if throttle < -0.05 { keys |= 32 }      // rem / mundur
        if input.sprint { keys |= 128 }         // rem tangan
        if input.horn { keys |= 2 }             // klakson
        let ud = input.ascend ? -128 : (input.descend ? 128 : 0)
        return CarMove(vehicleId: vehicleId, seat: 0, pos: pos, rot: rot, velocity: vel, carHealth: health, keys: keys,
                       upDown: plane ? ud : 0, leftRight: Int(max(-128, min(128, stick.x * 128))), speed: abs(speed), steer: steer)
    }

    /// Helikopter: joystick maju/mundur dan belok, tombol NAIK/TURUN untuk ketinggian.
    private func flyHeli(dt: Float, collision: WorldCollision, area: Int32, car: VehicleLive.Car, old: SIMD3<Float>) -> CarMove {
        let input = PlayerInput.shared
        var stick = input.stick
        if simd_length(stick) < 0.15 { stick = .zero }
        let engineOn = car.engine != 0 && health > 250
        let base = pos.z - groundOffset
        let ground = collision.ground(pos.x, pos.y, maxZ: base + 1.5) ?? (area == 0 ? -0.3 : base - 50)
        let onGround = base <= ground + 0.15

        // naik/turun
        var wantVz: Float = 0
        if engineOn {
            if input.ascend { wantVz = 9 } else if input.descend { wantVz = -7 }
        } else {
            wantVz = -14
        }
        vz += (wantVz - vz) * min(1, dt * (engineOn ? 2.2 : 0.8))

        // maju/mundur dan belok hanya saat terangkat
        let air = !onGround || vz > 0.5
        let wantSpeed = air && engineOn ? stick.y * maxForward : 0
        speed += (wantSpeed - speed) * min(1, dt * 0.9)
        heading += -stick.x * 1.5 * dt * (air ? 1 : 0)
        pitch += ((air ? -stick.y * 0.22 : 0) - pitch) * min(1, dt * 3)
        roll += ((air ? stick.x * 0.25 : 0) - roll) * min(1, dt * 3)
        steer = 0

        let fwd = SIMD2<Float>(-sin(heading), cos(heading))
        var next = SIMD3(pos.x + fwd.x * speed * dt, pos.y + fwd.y * speed * dt, pos.z + vz * dt)
        var c = SIMD3(next.x, next.y, next.z - groundOffset + 1)
        let before = c
        collision.pushOut(&c, radius: 1.6, minTop: next.z - groundOffset + 0.6)
        let push = SIMD2(c.x - before.x, c.y - before.y)
        if simd_length(push) > 0.001 {
            next.x += push.x; next.y += push.y
            if abs(speed) > 7 { damage((abs(speed) - 7) * 20) }
            speed *= 0.3
        }
        let g = collision.ground(next.x, next.y, maxZ: next.z - groundOffset + 1.5) ?? (area == 0 ? -0.3 : -50)
        if next.z - groundOffset <= g {
            if vz < -10 { damage((-vz - 10) * 40) }
            next.z = g + groundOffset
            vz = max(0, vz)
            speed *= 0.9
        }
        next.z = min(next.z, 900)
        pos = next

        let vel = (pos - old) / dt / 50
        var keys = 0
        if stick.y > 0.05 { keys |= 8 }
        if stick.y < -0.05 { keys |= 32 }
        if input.horn { keys |= 2 }
        let ud = input.ascend ? -128 : (input.descend ? 128 : 0)
        return CarMove(vehicleId: vehicleId, seat: 0, pos: pos, rot: rot, velocity: vel, carHealth: health, keys: keys,
                       upDown: ud, leftRight: Int(max(-128, min(128, stick.x * 128))), speed: abs(speed), steer: 0)
    }
}

/// Tombol naik/turun kendaraan di layar game.
struct VehicleButtons: View {
    @ObservedObject var live = VehicleLive.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if let n = live.notice {
                Text(n).font(BenyekFont.condensed(13)).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Neon.glass))
            }
            if live.inside {
                if live.flying {
                    HStack(spacing: 10) {
                        HoldButton(title: "TURUN", icon: "arrow.down") { PlayerInput.shared.descend = $0 }
                        HoldButton(title: "NAIK", icon: "arrow.up") { PlayerInput.shared.ascend = $0 }
                    }
                }
                if live.driving {
                    HStack(spacing: 10) {
                        HoldButton(title: "KLAKSON", icon: "speaker.wave.2.fill") { on in
                            PlayerInput.shared.horn = on
                            if on { HornSound.shared.start() } else { HornSound.shared.stop() }
                        }
                        button(live.lightsOn ? "LAMPU ON" : "LAMPU", live.lightsOn ? "lightbulb.fill" : "lightbulb") {
                            live.myLights = !live.lightsOn
                            live.lightsOn.toggle()
                        }
                    }
                }
                button("TURUN", "figure.walk") { live.request = .exit }
            } else if live.near != nil {
                HStack(spacing: 10) {
                    button("PENUMPANG", "person.2.fill") { live.request = .enterPassenger }
                    button("NAIK", "car.fill") { live.request = .enterDriver }
                }
            }
        }
    }

    private func button(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 17, weight: .bold))
                Text(title).font(BenyekFont.condensed(11))
            }
            .foregroundColor(.white)
            .frame(width: 70, height: 58)
            .background(RoundedRectangle(cornerRadius: 14).fill(Neon.glass))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edge, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }
}

/// Tombol yang aktif selama ditahan (klakson, naik, turun).
struct HoldButton: View {
    let title: String
    let icon: String
    let changed: (Bool) -> Void
    @State private var down = false

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 17, weight: .bold))
            Text(title).font(BenyekFont.condensed(11))
        }
        .foregroundColor(.white)
        .frame(width: 70, height: 58)
        .background(RoundedRectangle(cornerRadius: 14).fill(down ? Neon.purple.opacity(0.55) : Neon.glass))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edge, lineWidth: 1.2))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; changed(true) } }
                .onEnded { _ in down = false; changed(false) }
        )
        .onDisappear { if down { down = false; changed(false) } }
    }
}

/// Bunyi klakson buatan sendiri (dua nada), diputar berulang selama tombol ditahan.
final class HornSound {
    static let shared = HornSound()
    private var player: AVAudioPlayer?

    private init() {}

    func start() {
        if player == nil {
            player = try? AVAudioPlayer(data: HornSound.wav())
            player?.numberOfLoops = -1
            player?.volume = 0.7
        }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        player?.currentTime = 0
        player?.play()
    }

    func stop() { player?.stop() }

    private static func wav() -> Data {
        let rate = 22050
        let count = rate / 2
        var samples = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / Double(rate)
            var v = sin(2 * .pi * 392 * t) + 0.8 * sin(2 * .pi * 494 * t)
            v += 0.25 * sin(2 * .pi * 784 * t)
            v = max(-1, min(1, v * 0.45))
            samples[i] = Int16(v * 26000)
        }
        var d = Data()
        func u32(_ x: UInt32) { var v = x.littleEndian; withUnsafeBytes(of: &v) { d.append(contentsOf: $0) } }
        func u16(_ x: UInt16) { var v = x.littleEndian; withUnsafeBytes(of: &v) { d.append(contentsOf: $0) } }
        let bytes = UInt32(count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        samples.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
