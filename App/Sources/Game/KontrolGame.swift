import SwiftUI
import simd

/// Joystick kiri: berjalan, atau mengendalikan pesawat dan helikopter.
struct JoystickView: View {
    var size: CGFloat = 130
    @GestureState private var geser: CGSize? = nil

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x0B1030, alpha: 0.5))
            Circle().stroke(Neon.cyan.opacity(0.85), lineWidth: 2.5)
            Circle().stroke(Komik.tinta, lineWidth: 2).padding(-2)
            Circle().fill(LinearGradient(colors: [Color(hex: 0x00C2F0), Color(hex: 0x0078E0)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.42, height: size * 0.42)
                .overlay(Circle().stroke(Komik.tinta, lineWidth: 2.5))
                .offset(geser ?? .zero)
        }
        .frame(width: size, height: size)
        .contentShape(Circle().inset(by: -size * 0.12))
        // GestureState kembali ke nol sendiri kalau sentuhan dibatalkan (telepon masuk, notifikasi)
        .gesture(DragGesture(minimumDistance: 0).updating($geser) { g, s, _ in
            let r = size / 2
            var dx = g.location.x - r, dy = g.location.y - r
            let d = sqrt(dx * dx + dy * dy)
            if d > r { dx *= r / d; dy *= r / d }
            s = CGSize(width: dx, height: dy)
        })
        .onChange(of: geser) { v in
            let r = size / 2
            PlayerInput.shared.stick = v.map { SIMD2(Float($0.width / r), Float(-$0.height / r)) } ?? .zero
        }
        .onDisappear { PlayerInput.shared.stick = .zero }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Joystick gerak")
    }
}

/// Sisi kiri: joystick saat berjalan dan terbang, panah setir saat menyetir di darat.
struct KontrolKiri: View {
    @ObservedObject private var v = VehicleLive.shared
    var skala: CGFloat

    var body: some View {
        if v.inside && !v.driving {
            EmptyView()
        } else if v.driving && !v.flying {
            HStack(spacing: 14) {
                TombolTahan(gambar: "hud_left", nama: "Belok kiri", ukuran: 72 * skala) { PlayerInput.shared.left = $0 }
                TombolTahan(gambar: "hud_right", nama: "Belok kanan", ukuran: 72 * skala) { PlayerInput.shared.right = $0 }
            }
        } else {
            JoystickView(size: 126 * skala)
        }
    }
}

/// Sisi kanan: tembak, lompat, lari, senjata, naik kendaraan; atau pedal dan klakson di kendaraan.
struct KontrolKanan: View {
    @ObservedObject private var v = VehicleLive.shared
    @ObservedObject private var w = WeaponLive.shared
    var skala: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 10 * skala) {
            if let n = v.notice {
                Text(n).font(BenyekFont.condensed(15)).foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Miring(k: 6).fill(Color(hex: 0x0B1030, alpha: 0.9)))
                    .overlay(Miring(k: 6).stroke(Komik.tinta, lineWidth: 2))
            }
            if v.inside { mobil } else { jalan }
        }
    }

    // MARK: jalan kaki

    private var jalan: some View {
        let info = WeaponInfo.get(w.current)
        return VStack(alignment: .trailing, spacing: 10 * skala) {
            if v.near != nil {
                HStack(spacing: 10 * skala) {
                    TombolBulat(gambar: "hud_passenger", nama: "Naik sebagai penumpang", ukuran: 50 * skala) { tekan { v.request = .enterPassenger } }
                    TombolBulat(gambar: "hud_car", nama: "Naik dan menyetir", ukuran: 56 * skala) { tekan { v.request = .enterDriver } }
                }
            }
            HStack(alignment: .bottom, spacing: 10 * skala) {
                VStack(spacing: 2) {
                    TombolBulat(gambar: "hud_swapgun", nama: "Ganti senjata, sekarang \(info.name)", ukuran: 50 * skala) { tekan { w.cycle() } }
                    Text(info.gun ? "\(info.name) · \(w.ammo)" : info.name)
                        .font(BenyekFont.condensed(12)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7).bayangTinta()
                        .frame(maxWidth: 96 * skala)
                }
                TombolTahan(gambar: info.gun ? "hud_shoot" : "hud_punch", nama: info.gun ? "Tembak" : "Pukul", ukuran: 74 * skala) { w.firing = $0 }
            }
            HStack(spacing: 10 * skala) {
                Button { PlayerInput.shared.jumpRequested = true } label: { LingkaranHud(ikon: "arrow.up.to.line", ukuran: 54 * skala) }
                    .buttonStyle(GayaTekan()).accessibilityLabel("Lompat")
                TombolTahan(gambar: "hud_sprint", nama: "Lari", ukuran: 62 * skala) { PlayerInput.shared.sprint = $0 }
            }
        }
    }

    // MARK: kendaraan

    private var mobil: some View {
        VStack(alignment: .trailing, spacing: 10 * skala) {
            HStack(spacing: 10 * skala) {
                if v.driving {
                    Button { tekan { v.myLights = !v.lightsOn; v.lightsOn.toggle() } } label: {
                        LingkaranHud(ikon: v.lightsOn ? "lightbulb.fill" : "lightbulb", ukuran: 48 * skala, nyala: v.lightsOn)
                    }
                    .buttonStyle(GayaTekan()).accessibilityLabel(v.lightsOn ? "Matikan lampu" : "Nyalakan lampu")
                    TombolTahan(gambar: "hud_horn", nama: "Klakson", ukuran: 48 * skala) { on in
                        guard PlayerInput.shared.horn != on else { return }
                        PlayerInput.shared.horn = on
                        if on { HornSound.shared.start() } else { HornSound.shared.stop() }
                    }
                }
                TombolBulat(gambar: "hud_exit", nama: "Turun dari kendaraan", ukuran: 52 * skala) { tekan { v.request = .exit } }
            }
            if v.driving {
                HStack(alignment: .bottom, spacing: 12 * skala) {
                    if v.flying {
                        tahan("arrow.down", "Turunkan ketinggian") { PlayerInput.shared.descend = $0 }
                        tahan("arrow.up", "Naikkan ketinggian") { PlayerInput.shared.ascend = $0 }
                    } else {
                        TombolTahan(gambar: "hud_handbrake", nama: "Rem tangan", ukuran: 54 * skala) { PlayerInput.shared.sprint = $0 }
                    }
                    TombolTahan(gambar: "hud_brake", nama: "Rem dan mundur", ukuran: 62 * skala) { PlayerInput.shared.brake = $0 }
                    TombolTahan(gambar: "hud_accelerate", nama: "Gas", ukuran: 74 * skala) { PlayerInput.shared.gas = $0 }
                }
            }
        }
    }

    private func tahan(_ ikon: String, _ nama: String, _ berubah: @escaping (Bool) -> Void) -> some View {
        TombolTahanIkon(ikon: ikon, nama: nama, ukuran: 54 * skala, berubah: berubah)
    }

    private func tekan(_ a: () -> Void) { Getar.ringan(); a() }
}

/// Lingkaran navy bergaris cyan, sama dengan gambar tombol HUD lain.
struct LingkaranHud: View {
    var ikon: String
    var ukuran: CGFloat
    var nyala = false
    var body: some View {
        Image(systemName: ikon).font(.system(size: ukuran * 0.36, weight: .bold)).foregroundColor(nyala ? Komik.emas : .white)
            .frame(width: ukuran, height: ukuran)
            .background(Circle().fill(Color(hex: 0x14284A)))
            .overlay(Circle().stroke(LinearGradient(colors: [Neon.cyan, Color(hex: 0x0093C4)], startPoint: .top, endPoint: .bottom), lineWidth: max(2, ukuran * 0.045))
                .padding(ukuran * 0.045))
            .overlay(Circle().stroke(Komik.tinta, lineWidth: max(1.5, ukuran * 0.04)))
            .contentShape(Circle())
    }
}

private struct TombolTahanIkon: View {
    var ikon: String
    var nama: String
    var ukuran: CGFloat
    var berubah: (Bool) -> Void
    @GestureState private var ditahan = false
    var body: some View {
        LingkaranHud(ikon: ikon, ukuran: ukuran, nyala: ditahan)
            .scaleEffect(ditahan ? 0.93 : 1)
            .gesture(DragGesture(minimumDistance: 0).updating($ditahan) { _, s, _ in s = true })
            .onChange(of: ditahan) { berubah($0) }
            .onDisappear { berubah(false) }
            .accessibilityElement()
            .accessibilityLabel(nama)
            .accessibilityAddTraits(.isButton)
    }
}
