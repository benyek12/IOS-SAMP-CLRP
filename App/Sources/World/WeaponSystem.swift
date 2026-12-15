import SwiftUI
import simd

/// Data senjata GTA SA: slot, model di tangan, nama, kerusakan per tembakan, jarak, jeda tembak, animasi.
struct WeaponInfo {
    let slot: Int
    let model: Int
    let name: String
    let damage: Float
    let range: Float
    let interval: Float
    let animLib: String
    let animName: String
    var melee: Bool { slot <= 1 || slot == 10 }
    var gun: Bool { (2...7).contains(slot) }

    static func get(_ id: Int) -> WeaponInfo { table[id] ?? table[0]! }

    static let table: [Int: WeaponInfo] = {
        func m(_ s: Int, _ mo: Int, _ n: String, _ d: Float, _ r: Float = 1.6, _ i: Float = 0.45) -> WeaponInfo {
            WeaponInfo(slot: s, model: mo, name: n, damage: d, range: r, interval: i, animLib: "ped", animName: "fightA_1")
        }
        func g(_ s: Int, _ mo: Int, _ n: String, _ d: Float, _ r: Float, _ i: Float, _ lib: String) -> WeaponInfo {
            WeaponInfo(slot: s, model: mo, name: n, damage: d, range: r, interval: i, animLib: lib, animName: lib + "_fire")
        }
        return [
            0: m(0, 0, "Tangan Kosong", 1.32),
            1: m(0, 331, "Brass Knuckles", 1.32),
            2: m(1, 333, "Golf Club", 1.32),
            3: m(1, 334, "Nightstick", 1.32),
            4: m(1, 335, "Pisau", 1.32),
            5: m(1, 336, "Bat Baseball", 1.32),
            6: m(1, 337, "Sekop", 1.32),
            7: m(1, 338, "Stik Biliar", 1.32),
            8: m(1, 339, "Katana", 1.32),
            9: m(1, 341, "Gergaji Mesin", 27.06, 1.8, 0.2),
            10: m(10, 321, "Dildo", 1.32), 11: m(10, 322, "Dildo", 1.32), 12: m(10, 323, "Vibrator", 1.32),
            13: m(10, 324, "Vibrator", 1.32), 14: m(10, 325, "Bunga", 1.32), 15: m(10, 326, "Tongkat", 1.32),
            16: g(8, 342, "Granat", 82.5, 0, 1, "grenade"),
            17: g(8, 343, "Gas Air Mata", 0, 0, 1, "grenade"),
            18: g(8, 344, "Molotov", 0, 0, 1, "grenade"),
            22: g(2, 346, "Colt 45", 8.25, 35, 0.3, "colt45"),
            23: WeaponInfo(slot: 2, model: 347, name: "Silenced 9mm", damage: 13.2, range: 35, interval: 0.35, animLib: "silenced", animName: "silence_fire"),
            24: g(2, 348, "Desert Eagle", 46.2, 35, 0.8, "python"),
            25: g(3, 349, "Shotgun", 49.5, 40, 1.0, "shotgun"),
            26: g(3, 350, "Sawnoff", 49.5, 35, 0.3, "colt45"),
            27: g(3, 351, "Combat Shotgun", 39.6, 40, 0.4, "buddy"),
            28: g(4, 352, "Uzi", 6.6, 35, 0.1, "uzi"),
            29: g(4, 353, "MP5", 8.25, 45, 0.1, "uzi"),
            32: g(4, 372, "Tec-9", 6.6, 35, 0.1, "uzi"),
            30: g(5, 355, "AK-47", 9.9, 70, 0.12, "rifle"),
            31: g(5, 356, "M4", 9.9, 90, 0.12, "rifle"),
            33: g(6, 357, "Country Rifle", 24.75, 100, 1.0, "rifle"),
            34: g(6, 358, "Sniper", 41.25, 300, 1.5, "rifle"),
            35: g(7, 359, "RPG", 0, 0, 1.5, "rocket"),
            36: g(7, 360, "Roket Pencari", 0, 0, 1.5, "rocket"),
            37: g(7, 361, "Penyembur Api", 0, 0, 0.1, "flame"),
            38: g(7, 362, "Minigun", 46.2, 75, 0.05, "minigun"),
            39: g(8, 363, "Bom C4", 0, 0, 1, "grenade"),
            40: g(12, 364, "Detonator", 0, 0, 1, "grenade"),
            41: g(9, 365, "Pilox", 0.33, 6, 0.1, "spraycan"),
            42: g(9, 366, "Pemadam Api", 0, 6, 0.1, "flame"),
            43: g(9, 367, "Kamera", 0, 0, 1, "camera"),
            44: m(11, 368, "Kacamata Malam", 0),
            45: m(11, 369, "Kacamata Panas", 0),
            46: m(11, 371, "Parasut", 0),
        ]
    }()
}

/// Senjata pemain sendiri, dari server (GivePlayerWeapon dll).
final class WeaponLive: ObservableObject {
    static let shared = WeaponLive()

    /// slot -> (senjata, peluru)
    private(set) var slots: [Int: (weapon: Int, ammo: Int)] = [:]
    @Published private(set) var current = 0
    @Published private(set) var ammo = 0
    /// Tombol TEMBAK sedang ditahan.
    var firing = false

    func reset() {
        slots = [:]
        setCurrent(0)
    }

    func handle(_ e: SampEventObj) {
        switch e.kind {
        case .weapon:
            switch e.style {
            case 1:   // beri
                let info = WeaponInfo.get(e.a)
                let old = slots[info.slot]
                let add = old?.weapon == e.a ? (old?.ammo ?? 0) : 0
                slots[info.slot] = (e.a, min(add + e.b, 99999))
                setCurrent(e.a)
            case 2:   // hapus semua
                slots = [:]
                setCurrent(0)
            case 3:   // pegang
                if e.a == 0 || slots.values.contains(where: { $0.weapon == e.a }) { setCurrent(e.a) }
            default: break
            }
        case .ammo:
            let info = WeaponInfo.get(e.a)
            if slots[info.slot]?.weapon == e.a {
                slots[info.slot]?.ammo = e.b
                if e.b <= 0 && info.gun { slots[info.slot] = nil; if current == e.a { setCurrent(0) } }
            }
            if current == e.a { ammo = e.b }
        default: break
        }
    }

    /// Ganti ke senjata berikutnya yang dimiliki (lalu kembali ke tangan kosong).
    func cycle() {
        let owned = slots.values.map { $0.weapon }.filter { $0 != 0 }.sorted { WeaponInfo.get($0).slot < WeaponInfo.get($1).slot }
        guard !owned.isEmpty else { setCurrent(0); return }
        if let i = owned.firstIndex(of: current) {
            setCurrent(i + 1 < owned.count ? owned[i + 1] : 0)
        } else {
            setCurrent(owned[0])
        }
    }

    /// Satu tembakan: kurangi peluru. false kalau peluru habis.
    func consume() -> Bool {
        let info = WeaponInfo.get(current)
        guard info.gun else { return true }
        guard var s = slots[info.slot], s.weapon == current, s.ammo > 0 else { return false }
        s.ammo -= 1
        slots[info.slot] = s
        ammo = s.ammo
        if s.ammo <= 0 { slots[info.slot] = nil; setCurrent(0) }
        return true
    }

    private func setCurrent(_ w: Int) {
        current = w
        let info = WeaponInfo.get(w)
        ammo = slots[info.slot]?.weapon == w ? slots[info.slot]!.ammo : 0
    }
}

/// Satu tembakan pemain sendiri, untuk dikirim ke server.
struct ShotInfo {
    var weapon: Int
    var origin: SIMD3<Float>
    var hit: SIMD3<Float>
    var target: Int          // -1 tidak kena pemain
    var offset: SIMD3<Float>
    var damage: Float
    var melee: Bool
}

/// Logika menembak: dipanggil tiap frame dari tampilan 3D saat jalan kaki.
final class WeaponShooter {
    private var cooldown: Float = 0
    private var aimSend: Float = 0

    /// Hasil: tembakan (kalau ada) dan arah hadap pemain (derajat GTA) selama membidik.
    func step(dt: Float, me: SIMD3<Float>, eye: SIMD3<Float>, dir: SIMD3<Float>, renderer: WorldRenderer) -> (shot: ShotInfo?, face: Float?) {
        let w = WeaponLive.shared
        cooldown = max(0, cooldown - dt)
        guard w.firing else { return (nil, nil) }
        var f = SIMD2(dir.x, dir.y)
        if simd_length(f) < 0.01 { f = SIMD2(0, 1) }
        f = simd_normalize(f)
        var face = atan2(-f.x, f.y) * 180 / .pi
        if face < 0 { face += 360 }
        guard cooldown <= 0 else { return (nil, face) }
        let info = WeaponInfo.get(w.current)
        guard info.melee || info.gun else { return (nil, face) }
        cooldown = info.interval
        guard w.consume() else { return (nil, face) }

        // animasi tembak/pukul pemain sendiri
        PedLive.shared.startShot(-1, weapon: w.current)

        let origin = me + SIMD3(0, 0, 0.5)
        if info.melee {
            // pukul: pemain lain paling dekat di depan
            var best: (id: Int, d: Float)?
            for (id, _) in PedLive.shared.remotes where id < PedLive.actorBase {
                guard let p = renderer.peds.shownPos(id) else { continue }
                let v = p - me
                let d = simd_length(v)
                guard d < info.range, d > 0.01 else { continue }
                let front = simd_dot(SIMD2(v.x, v.y) / max(0.01, simd_length(SIMD2(v.x, v.y))), f)
                guard front > 0.5, abs(v.z) < 1.5 else { continue }
                if best == nil || d < best!.d { best = (id, d) }
            }
            guard let b = best else { return (nil, face) }
            return (ShotInfo(weapon: w.current, origin: origin, hit: origin, target: b.id, offset: .zero, damage: info.damage, melee: true), face)
        }

        // peluru: dari kamera lurus ke tengah layar, cari pemain yang paling dekat dengan garis itu
        let d = simd_normalize(dir)
        var best: (id: Int, t: Float, p: SIMD3<Float>)?
        for (id, _) in PedLive.shared.remotes where id < PedLive.actorBase {
            guard let p = renderer.peds.shownPos(id) else { continue }
            guard simd_distance(p, me) <= info.range else { continue }
            let v = p - eye
            let t = simd_dot(v, d)
            guard t > 0 else { continue }
            let closest = eye + d * t
            let off = p - closest
            // badan kira-kira tabung: 0,45 m ke samping, 1 m ke atas/bawah
            guard simd_length(SIMD2(off.x, off.y)) < 0.45, abs(off.z) < 1.0 else { continue }
            if best == nil || t < best!.t { best = (id, t, closest) }
        }
        if let b = best, let p = renderer.peds.shownPos(b.id) {
            return (ShotInfo(weapon: w.current, origin: origin, hit: b.p, target: b.id, offset: b.p - p, damage: info.damage, melee: false), face)
        }
        let far = eye + d * info.range
        return (ShotInfo(weapon: w.current, origin: origin, hit: far, target: -1, offset: .zero, damage: 0, melee: false), face)
    }
}

/// Tombol senjata (ganti senjata, peluru) dan TEMBAK di kanan layar.
struct WeaponButtons: View {
    @ObservedObject private var w = WeaponLive.shared
    @ObservedObject private var vehicle = VehicleLive.shared
    @State private var holding = false

    var body: some View {
        if !vehicle.inside {
            HStack(spacing: 12) {
                Button { w.cycle() } label: {
                    VStack(spacing: 2) {
                        Image(systemName: w.current == 0 ? "hand.raised.fill" : "scope").font(.system(size: 17, weight: .bold))
                        Text(WeaponInfo.get(w.current).name).font(BenyekFont.condensed(10)).lineLimit(1).minimumScaleFactor(0.6)
                        if WeaponInfo.get(w.current).gun { Text("\(w.ammo)").font(BenyekFont.condensed(11)) }
                    }
                    .foregroundColor(.white)
                    .frame(width: 70, height: 62)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Neon.glass))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edge, lineWidth: 1.2))
                }
                .buttonStyle(.plain)
                Text(WeaponInfo.get(w.current).gun ? "TEMBAK" : "PUKUL").font(BenyekFont.condensed(13)).foregroundColor(.white)
                    .frame(width: 66, height: 66)
                    .background(Circle().fill(Neon.glass).overlay(Circle().fill(Neon.buttonFill).opacity(holding ? 1 : 0)))
                    .overlay(Circle().stroke(Neon.magenta, lineWidth: 1.4))
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !holding { holding = true; w.firing = true } }
                        .onEnded { _ in holding = false; w.firing = false })
            }
            .onDisappear { w.firing = false }
        }
    }
}
