import SwiftUI
import simd

/// Masukan dari tombol layar (joystick, lari, lompat). Ditulis SwiftUI, dibaca pengendali pemain.
final class PlayerInput {
    static let shared = PlayerInput()
    var stick = SIMD2<Float>(0, 0)   // x kanan, y maju; panjang 0...1
    var sprint = false
    var jumpRequested = false
    var ascend = false      // tombol NAIK saat terbang
    var descend = false     // tombol TURUN saat terbang
    var horn = false        // tombol klakson ditahan
}

/// Hasil gerak satu langkah untuk dikirim ke server.
struct FootMove {
    var pos: SIMD3<Float>
    var angle: Float          // derajat, cara GTA (0 = utara, berlawanan jarum jam)
    var velocity: SIMD3<Float> // satuan GTA per frame (meter / 50)
    var keys: Int
    var upDown: Int
    var leftRight: Int
}

/// Pemain jalan kaki: gravitasi, tanah, dinding, lompat. Posisi GTA = pusat badan (sekitar 1 m di atas kaki).
final class PlayerController {
    private(set) var pos = SIMD3<Float>(0, 0, 0)
    private(set) var angle: Float = 0
    private var vz: Float = 0
    private var grounded = false
    private var jumpKeyUntil: CFTimeInterval = 0
    private var valid = false

    /// Sedang di udara (lompat/jatuh) cukup lama untuk animasi jatuh.
    var airborne: Bool { valid && !grounded && vz < -4 }

    let hipHeight: Float = 1.0
    let radius: Float = 0.35

    /// Hadapkan pemain ke arah bidikan (derajat GTA).
    func face(_ a: Float) { angle = a }

    func teleport(_ p: SIMD3<Float>, angle a: Float) {
        pos = p
        angle = a
        vz = 0
        valid = true
    }

    /// Satu langkah. `yaw` = sudut kamera orbit (dari renderer). Kembalikan nil kalau belum bisa bergerak.
    func step(dt: Float, yaw: Float, collision: WorldCollision, inWater: Bool) -> FootMove? {
        guard valid, dt > 0 else { return nil }
        let input = PlayerInput.shared
        let old = pos
        let xy = SIMD2(pos.x, pos.y)
        // tunggu tabrakan sekitar selesai dimuat supaya tidak jatuh menembus tanah
        guard collision.ready(xy) else { input.jumpRequested = false; return nil }

        var stick = input.stick
        let m = min(1, simd_length(stick))
        if m < 0.12 { stick = .zero }
        // arah kamera -> arah maju di peta (kamera ada di belakang pemain)
        let fwd = SIMD2<Float>(-cos(yaw), -sin(yaw))
        let right = SIMD2<Float>(fwd.y, -fwd.x)
        var dir = fwd * stick.y + right * stick.x
        let moving = simd_length(dir) > 0.01
        var speed: Float = 0
        if moving {
            dir = simd_normalize(dir)
            speed = m < 0.55 ? 1.6 : (input.sprint ? 8.0 : 5.0)
            angle = atan2(-dir.x, dir.y) * 180 / .pi
            if angle < 0 { angle += 360 }
        }
        var feet = pos.z - hipHeight
        var next = SIMD3(pos.x + dir.x * speed * dt, pos.y + dir.y * speed * dt, pos.z)

        // dinding: dua bola (pinggang dan dada), anak tangga di bawah 0.55 m dilangkahi
        var body = SIMD3(next.x, next.y, feet + 0.95)
        collision.pushOut(&body, radius: radius, minTop: feet + 0.55)
        var chest = SIMD3(body.x, body.y, feet + 1.5)
        collision.pushOut(&chest, radius: radius, minTop: feet + 0.55)
        next.x = chest.x; next.y = chest.y

        // lompat & gravitasi
        let now = CACurrentMediaTime()
        if input.jumpRequested {
            input.jumpRequested = false
            if grounded { vz = 6.2; grounded = false; jumpKeyUntil = now + 0.35 }
        }
        vz -= 19.6 * dt
        vz = max(vz, -40)
        let newFeet = feet + vz * dt
        if let g = collision.ground(next.x, next.y, maxZ: max(feet, newFeet) + 0.6) {
            if newFeet <= g {
                feet = g
                vz = 0
                grounded = true
            } else {
                feet = newFeet
                grounded = feet - g < 0.15
            }
        } else if inWater || feet < 1 {
            // tidak ada tanah sama sekali (laut): mengapung di permukaan air
            feet = min(newFeet, max(feet, -0.6))
            if feet <= -0.6 { feet = -0.6; vz = 0; grounded = true }
        } else {
            // lubang di data tabrakan: jangan jatuh tanpa batas
            feet = newFeet
            if old.z - hipHeight - feet > 30 { feet = old.z - hipHeight; vz = 0; grounded = true }
        }
        next.z = feet + hipHeight
        pos = next

        let vel = (pos - old) / dt / 50
        var keys = 0
        if moving && input.sprint && m >= 0.55 { keys |= 8 }
        if now < jumpKeyUntil { keys |= 32 }
        let walkKey = moving && m < 0.55 ? 1024 : 0
        keys |= walkKey
        return FootMove(pos: pos, angle: angle, velocity: vel, keys: keys, upDown: moving ? -128 : 0, leftRight: 0)
    }
}

/// Joystick kiri ala GTA SA HP.
struct JoystickView: View {
    var size: CGFloat = 130
    @State private var knob = CGSize.zero

    var body: some View {
        ZStack {
            Circle().fill(Neon.glass).overlay(Circle().stroke(Neon.edge, lineWidth: 1.5))
            Circle().fill(Neon.buttonFill)
                .frame(width: size * 0.42, height: size * 0.42)
                .overlay(Circle().stroke(Neon.magenta, lineWidth: 1.2))
                .offset(knob)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .onDisappear { knob = .zero; PlayerInput.shared.stick = .zero }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let r = size / 2
                    var dx = g.location.x - r, dy = g.location.y - r
                    let d = sqrt(dx * dx + dy * dy)
                    if d > r { dx *= r / d; dy *= r / d }
                    knob = CGSize(width: dx, height: dy)
                    PlayerInput.shared.stick = SIMD2(Float(dx / r), Float(-dy / r))
                }
                .onEnded { _ in
                    knob = .zero
                    PlayerInput.shared.stick = .zero
                }
        )
    }
}

/// Tombol LARI (tahan) dan LOMPAT di kanan bawah.
struct MoveButtons: View {
    @State private var sprinting = false
    @ObservedObject private var vehicle = VehicleLive.shared

    var body: some View {
        HStack(spacing: 14) {
            Text(vehicle.inside ? "REM" : "LARI").font(BenyekFont.condensed(15)).foregroundColor(.white)
                .frame(width: 62, height: 62)
                .background(Circle().fill(Neon.glass).overlay(Circle().fill(Neon.buttonFill).opacity(sprinting ? 1 : 0)))
                .overlay(Circle().stroke(Neon.edge, lineWidth: 1.2))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !sprinting { sprinting = true; PlayerInput.shared.sprint = true } }
                    .onEnded { _ in sprinting = false; PlayerInput.shared.sprint = false })
            if !vehicle.inside {
            Button { PlayerInput.shared.jumpRequested = true } label: {
                Image(systemName: "arrow.up.to.line").font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                    .frame(width: 62, height: 62)
                    .background(Circle().fill(Neon.glass))
                    .overlay(Circle().stroke(Neon.edge, lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            }
        }
    }
}
