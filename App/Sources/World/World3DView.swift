import SwiftUI
import SceneKit
import Metal

/// Latar 3D di layar game: kota di sekitar posisi pemain dari server. Geser untuk memutar kamera,
/// cubit untuk mendekat/menjauh.
struct World3DView: UIViewRepresentable {
    @ObservedObject var live: MapLive
    var hour: Int
    let world: WorldData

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
        if let me = live.me { c.renderer.setPlayer(x: me.x, y: me.y, z: me.z, angle: me.angle) }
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
        }

        func stop() { timer?.invalidate(); timer = nil }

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
