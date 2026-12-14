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
        if let me = live.me {
            if c.seq != live.teleportSeq || !c.placed {
                c.seq = live.teleportSeq
                c.placed = true
                c.controller.teleport(SIMD3(me.x, me.y, me.z), angle: me.angle)
            }
            c.renderer.setPlayer(x: me.x, y: me.y, z: me.z, angle: me.angle)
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
        let controller = PlayerController()
        private var link: CADisplayLink?
        private var lastStep: CFTimeInterval = 0
        private var timer: Timer?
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
            var speed: Float = 0
            if let m = controller.step(dt: dt, yaw: renderer.yaw, collision: renderer.collision, inWater: area == 0) {
                renderer.setPlayer(x: m.pos.x, y: m.pos.y, z: m.pos.z, angle: m.angle)
                onMove?(m)
                speed = simd_length(SIMD2(m.velocity.x, m.velocity.y)) * 50
            }
            renderer.animatePeds(dt: dt, speed: speed, airborne: controller.airborne)
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            if g.state == .began { startYaw = renderer.yaw; startPitch = renderer.pitch }
            let t = g.translation(in: g.view)
            renderer.yaw = startYaw - Float(t.x) * 0.008
            renderer.pitch = min(1.45, max(0.05, startPitch + Float(t.y) * 0.006))
            renderer.updateCamera()
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { startDist = renderer.distance }
            renderer.distance = min(220, max(4, startDist / Float(max(g.scale, 0.05))))
            renderer.updateCamera()
        }
    }
}
