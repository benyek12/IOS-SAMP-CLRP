import SwiftUI
import SceneKit
import Metal
import simd

/// Latar 3D di layar game: kota di sekitar posisi pemain dari server. Geser untuk memutar kamera,
/// cubit untuk mendekat/menjauh.
struct World3DView: UIViewRepresentable {
    @ObservedObject var live: MapLive
    var hour: Int
    let world: WorldData
    var onMove: (FootMove) -> Void
    var onCar: (CarMove) -> Void = { _ in }
    var onVehicle: (VehicleAction) -> Void = { _ in }
    var onShot: (ShotInfo) -> Void = { _ in }
    var onAim: (SIMD3<Float>, SIMD3<Float>) -> Void = { _, _ in }
    var onSpectatorCamera: (SIMD3<Float>) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(world: world) }

    func makeUIView(context: Context) -> SCNView {
        let c = context.coordinator
        let v = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        v.scene = c.renderer.scene
        v.pointOfView = c.renderer.cameraNode
        v.backgroundColor = .black
        v.antialiasingMode = .none
        v.preferredFramesPerSecond = 30
        v.isPlaying = true
        v.rendersContinuously = true
        v.addGestureRecognizer(UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:))))
        v.addGestureRecognizer(UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:))))
        c.start()
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        let c = context.coordinator
        c.onMove = onMove
        c.onCar = onCar
        c.onVehicle = onVehicle
        c.onShot = onShot
        c.onAim = onAim
        c.onSpectatorCamera = onSpectatorCamera
        if let me = live.me {
            if c.seq != live.teleportSeq || !c.placed {
                c.seq = live.teleportSeq
                c.placed = true
                c.controller.teleport(SIMD3(me.x, me.y, me.z), angle: me.angle)
                // SetPlayerPos saat di kendaraan = dikeluarkan dari kendaraan oleh server (seperti GTA)
                if c.car.active && c.placedOnce && simd_distance(SIMD3(me.x, me.y, me.z), c.car.pos) > 3 {
                    // sesudah pembaruan tampilan ini selesai: turun dari kendaraan mengubah data yang sedang dibaca SwiftUI
                    DispatchQueue.main.async { [weak c] in c?.leaveCar(sendRpc: false, keepPos: true) }
                }
                c.placedOnce = true
            }
            if !c.car.active && !CameraLive.shared.spectating { c.renderer.setPlayer(x: me.x, y: me.y, z: me.z, angle: me.angle) }
        }
        c.area = Int32(live.interior)
        if c.hour != hour { c.hour = hour; c.renderer.setHour(hour) }
        var list: [Int: (x: Float, y: Float, color: UInt32)] = [:]
        for (id, p) in live.players { list[id] = (p.x, p.y, p.color) }
        c.renderer.setOthers(list)
    }

    static func dismantleUIView(_ v: SCNView, coordinator: Coordinator) {
        coordinator.stop()
        v.isPlaying = false
        v.scene = nil
    }

    final class Coordinator: NSObject {
        let renderer: WorldRenderer
        var area: Int32 = 0
        var hour = -1
        var seq = -1
        var placed = false
        var onMove: ((FootMove) -> Void)?
        var onCar: ((CarMove) -> Void)?
        var onVehicle: ((VehicleAction) -> Void)?
        var onShot: ((ShotInfo) -> Void)?
        var onAim: ((SIMD3<Float>, SIMD3<Float>) -> Void)?
        var onSpectatorCamera: ((SIMD3<Float>) -> Void)?
        private var frameCount = 0
        let shooter = WeaponShooter()
        private var aimFrames = 0
        let controller = PlayerController()
        let car = CarController()
        var placedOnce = false
        private var nearCheck = 0
        private var link: CADisplayLink?
        private var lastStep: CFTimeInterval = 0
        private var timer: Timer?
        private var watched: SIMD3<Float>?
        private var startYaw: Float = 0, startPitch: Float = 0, startDist: Float = 14

        init(world: WorldData) {
            renderer = WorldRenderer(world: world, device: MTLCreateSystemDefaultDevice())
        }

        func start() {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.renderer.tick(area: self.area)
            }
            link?.invalidate()
            let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
            l.preferredFramesPerSecond = 30
            l.add(to: .main, forMode: .common)
            link = l
        }

        func stop() {
            timer?.invalidate(); timer = nil
            link?.invalidate(); link = nil
        }

        @objc func frame(_ l: CADisplayLink) {
            let now = l.timestamp
            defer { lastStep = now }
            guard lastStep > 0 else { return }
            let dt = Float(min(0.1, now - lastStep))
            let vl = VehicleLive.shared
            let cam = CameraLive.shared
            frameCount += 1
            renderer.hideMe = cam.spectating || !placed
            renderer.fixedCamera = cam.current(now: now, me: car.active ? car.pos : controller.pos)
            renderer.extraDistance = car.active ? 3.5 : 0
            if cam.spectating {
                watch(cam, dt: dt)
                return
            }
            handleVehicleRequests()
            var speed: Float = 0
            var seated: (pos: SIMD3<Float>, rot: simd_quatf, anim: String)?
            PlayerInput.shared.frozen = !cam.canMove
            if !cam.canMove {
                // dibekukan server atau sedang memilih karakter: tombol tidak berlaku
                PlayerInput.shared.jumpRequested = false
                WeaponLive.shared.firing = false
            }
            if cam.findZ, !car.active, renderer.collision.ready(SIMD2(controller.pos.x, controller.pos.y)) {
                cam.findZ = false
                let p = controller.pos
                if let g = renderer.collision.ground(p.x, p.y, maxZ: 1500) {
                    controller.teleport(SIMD3(p.x, p.y, g + controller.hipHeight), angle: controller.angle)
                }
            }
            if !cam.canMove && !car.active {
                renderer.updateCamera()
            } else if car.active {
                if let m = car.step(dt: dt, collision: renderer.collision, area: area) {
                    let angle = car.heading * 180 / .pi
                    renderer.setPlayer(x: m.pos.x, y: m.pos.y, z: m.pos.z, angle: angle < 0 ? angle + 360 : angle)
                    renderer.vehicles.mine = car.driving ? (car.vehicleId, m.pos, m.rot, m.steer) : nil
                    renderer.followHeading(car.heading, speed: m.speed, dt: dt)
                    onCar?(m)
                    if frameCount % 3 == 0 { SpidoLive.shared.isi(laju: m.speed * 3.6, darah: m.carHealth, model: vl.cars[m.vehicleId]?.model ?? 0) }
                }
            } else if var m = controller.step(dt: dt, yaw: renderer.yaw, collision: renderer.collision, inWater: area == 0) {
                let ray = renderer.aimRay()
                let r = shooter.step(dt: dt, me: m.pos, eye: ray.eye, dir: ray.dir, renderer: renderer)
                if let f = r.face {
                    controller.face(f)
                    m.angle = f
                    m.keys |= 4 | 128   // tombol tembak + bidik untuk server
                    aimFrames += 1
                    if aimFrames % 6 == 1 { onAim?(ray.eye, ray.dir) }
                } else {
                    aimFrames = 0
                }
                if let s = r.shot { onShot?(s) }
                renderer.setPlayer(x: m.pos.x, y: m.pos.y, z: m.pos.z, angle: m.angle)
                onMove?(m)
                speed = simd_length(SIMD2(m.velocity.x, m.velocity.y)) * 50
            }
            if renderer.fixedCamera != nil { renderer.updateCamera() }
            renderer.animateVehicles(dt: dt)
            if car.active, let st = renderer.vehicles.seat(vehicle: car.vehicleId, seat: car.seat) {
                seated = (st.pos, st.rot, car.seat == 0 ? "car_sit" : "car_sitp")
            }
            renderer.animatePeds(dt: dt, speed: speed, airborne: car.active ? false : controller.airborne, seated: seated)

            // tombol naik: kendaraan terdekat
            nearCheck += 1
            if nearCheck % 6 == 0 {
                let near = car.active ? nil : renderer.vehicles.nearest(to: controller.pos, area: area)
                if vl.near != near { vl.near = near }
                if vl.inside != car.active { vl.inside = car.active }
            }
        }

        /// Menonton pemain/kendaraan lain: kamera mengikuti target, tubuh sendiri tidak ada di dunia.
        private func watch(_ cam: CameraLive, dt: Float) {
            let vl = VehicleLive.shared
            if car.active { leaveCar(sendRpc: false, keepPos: true) }
            vl.request = nil
            if vl.near != nil { vl.near = nil }
            WeaponLive.shared.firing = false
            if let p = cam.specPos {
                watched = watched.map { simd_distance($0, p) > 30 ? p : $0 + (p - $0) * min(1, dt * 10) } ?? p
                let q = watched ?? p
                renderer.setPlayer(x: q.x, y: q.y, z: q.z, angle: cam.specAngle)
                if cam.specType == 2 { renderer.followHeading(cam.specAngle * .pi / 180, speed: 10, dt: dt) }
            } else {
                watched = nil
                renderer.updateCamera()
            }
            renderer.animateVehicles(dt: dt)
            renderer.animatePeds(dt: dt, speed: 0, airborne: false)
            if frameCount % 12 == 0, cam.specPos != nil || renderer.fixedCamera != nil { onSpectatorCamera?(renderer.eyePos) }
        }

        /// Tombol layar dan perintah server untuk naik/turun kendaraan.
        private func handleVehicleRequests() {
            let vl = VehicleLive.shared
            if car.active {
                if vl.removed { vl.removed = false; leaveCar(sendRpc: false, keepPos: false); return }
                if vl.cars[car.vehicleId] == nil { leaveCar(sendRpc: false, keepPos: false); return }
                if vl.request == .exit { vl.request = nil; leaveCar(sendRpc: true, keepPos: false) }
                if let p = vl.putIn, p.id != car.vehicleId || p.seat != car.seat {
                    vl.putIn = nil
                    enterCar(p.id, seat: p.seat, rpc: false)
                } else { vl.putIn = nil }
                vl.request = nil
                return
            }
            vl.removed = false
            if let p = vl.putIn, vl.cars[p.id] != nil {
                vl.putIn = nil
                enterCar(p.id, seat: p.seat, rpc: false)
                return
            }
            guard let r = vl.request else { return }
            vl.request = nil
            guard r != .exit, let id = renderer.vehicles.nearest(to: controller.pos, area: area), let c = vl.cars[id] else { return }
            if c.locked { vl.showNotice("Kendaraan dikunci"); return }
            if r == .enterDriver {
                enterCar(id, seat: 0, rpc: true)
            } else {
                guard let t = renderer.vehicles.template(model: c.model) else { return }
                // kursi penumpang kosong pertama
                let taken = Set(PedLive.shared.remotes.values.filter { $0.inVehicle && $0.vehicle == id }.map { $0.seat })
                let maxSeat = t.isBike ? 1 : 3
                guard let s = (1...maxSeat).first(where: { !taken.contains($0) }) else { vl.showNotice("Kursi penuh"); return }
                enterCar(id, seat: s, rpc: true)
            }
        }

        func enterCar(_ id: Int, seat: Int, rpc: Bool) {
            guard let c = VehicleLive.shared.cars[id] else { return }
            car.start(id: id, seat: seat, car: c, template: renderer.vehicles.template(model: c.model))
            VehicleLive.shared.inside = true
            VehicleLive.shared.near = nil
            VehicleLive.shared.driving = seat == 0
            VehicleLive.shared.flying = seat == 0 && car.flies
            VehicleLive.shared.myLights = nil
            onVehicle?(rpc ? .enter(id: id, passenger: seat != 0) : .seated(id: id, seat: seat))
        }

        func leaveCar(sendRpc: Bool, keepPos: Bool) {
            guard car.active else { return }
            let id = car.vehicleId
            if !keepPos {
                // turun di sisi kiri kendaraan
                let side: Float = car.seat == 1 || car.seat == 3 ? 1 : -1
                let h = car.heading
                let right = SIMD2<Float>(cos(h), sin(h))
                let p = car.pos + SIMD3(right.x * side * 1.8, right.y * side * 1.8, 0.4)
                var a = h * 180 / .pi
                if a < 0 { a += 360 }
                controller.teleport(p, angle: a)
            }
            car.stop()
            renderer.vehicles.mine = nil
            VehicleLive.shared.inside = false
            VehicleLive.shared.driving = false
            VehicleLive.shared.flying = false
            PlayerInput.shared.reset()
            HornSound.shared.stop()
            onVehicle?(sendRpc ? .exit(id: id) : .left)
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            if g.state == .began { startYaw = renderer.yaw; startPitch = renderer.pitch }
            renderer.lastManualCamera = CACurrentMediaTime()
            let t = g.translation(in: g.view)
            renderer.yaw = startYaw - Float(t.x) * 0.008
            renderer.pitch = min(1.45, max(-0.5, startPitch + Float(t.y) * 0.006))
            renderer.updateCamera()
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { startDist = renderer.distance }
            renderer.distance = min(60, max(3, startDist / Float(max(g.scale, 0.05))))
            renderer.updateCamera()
        }
    }
}

/// Naik/turun kendaraan, untuk dikirim ke server.
enum VehicleAction {
    case enter(id: Int, passenger: Bool)   // pemain menekan NAIK / PENUMPANG
    case exit(id: Int)                     // pemain menekan TURUN
    case seated(id: Int, seat: Int)        // dimasukkan server (PutPlayerInVehicle)
    case left                              // dikeluarkan server
}
