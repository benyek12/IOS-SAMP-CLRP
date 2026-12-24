import AVFoundation
import Foundation
import QuartzCore
import simd

/// Kamera yang diatur server (SetPlayerCameraPos, InterpolateCamera, AttachCameraToObject), mode menonton,
/// dan pembekuan pemain. Ditulis sesi jaringan, dibaca tampilan 3D; semua di thread utama.
final class CameraLive {
    static let shared = CameraLive()

    struct Gerak { var dari: SIMD3<Float>; var ke: SIMD3<Float>; var mulai: CFTimeInterval; var lama: Double }

    private(set) var spawned = false
    private(set) var frozen = false
    private(set) var spectating = false
    /// Target yang ditonton: 0 tidak ada, 1 pemain, 2 kendaraan.
    private(set) var specType = 0
    private(set) var specId = -1
    private(set) var specPos: SIMD3<Float>?
    private(set) var specAngle: Float = 0
    /// SetPlayerPosFindZ: tinggi dicari dari tanah begitu data tabrakan siap.
    var findZ = false

    private var eye: SIMD3<Float>?
    private var look: SIMD3<Float>?
    private var eyeMove: Gerak?
    private var lookMove: Gerak?
    private var attach = -1

    /// Pemain boleh berjalan / menyetir sendiri.
    var canMove: Bool { spawned && !spectating && !frozen }
    /// Ada kamera dari server (sebelum spawn dunia 3D tetap perlu digambar).
    var serverCamera: Bool { eye != nil || attach >= 0 || spectating }

    func reset() {
        spawned = false; frozen = false; spectating = false
        specType = 0; specId = -1; specPos = nil; specAngle = 0; findZ = false
        clearFixed()
    }

    private func clearFixed() { eye = nil; look = nil; eyeMove = nil; lookMove = nil; attach = -1 }

    func handle(_ e: SampEventObj) {
        let p = SIMD3<Float>(e.x, e.y, e.z)
        switch e.kind {
        case .joined, .gameRestart:
            reset()
        case .spawn:
            // seperti client SA-MP: kamera kembali ke belakang pemain dan pemain bisa bergerak
            spawned = true; frozen = false
            spectating = false; specType = 0; specPos = nil
            clearFixed()
        case .controllable:
            frozen = e.a == 0
        case .spectate:
            spectating = e.a != 0
            specType = 0; specPos = nil
            if !spectating { clearFixed() }
        case .specSwitch:
            if specType != e.a || specId != e.eventId { specPos = nil }
            specType = e.a; specId = e.eventId
            clearFixed()
        case .specTarget:
            specPos = p
            if e.angle >= 0 { specAngle = e.angle }
        case .cameraPos:
            eye = p; eyeMove = nil; attach = -1
        case .cameraLookAt:
            look = p; lookMove = nil
        case .cameraInterp:
            let g = Gerak(dari: p, ke: SIMD3(e.tx, e.ty, e.tz), mulai: CACurrentMediaTime(), lama: Double(max(1, e.b)) / 1000)
            if e.a == 1 { eyeMove = g; eye = g.ke; attach = -1 } else { lookMove = g; look = g.ke }
        case .cameraBehind:
            if !(spectating && specType != 0) { clearFixed() }
        case .cameraAttachObject:
            clearFixed(); attach = e.a
        default: break
        }
    }

    private static func nilai(_ g: Gerak?, _ akhir: SIMD3<Float>, _ now: CFTimeInterval) -> SIMD3<Float> {
        guard let g else { return akhir }
        let t = Float(min(1, max(0, (now - g.mulai) / g.lama)))
        return g.dari + (g.ke - g.dari) * t
    }

    /// Kamera tetap sekarang (koordinat GTA), nil = kamera biasa di belakang pemain.
    func current(now: CFTimeInterval, me: SIMD3<Float>) -> (eye: SIMD3<Float>, look: SIMD3<Float>)? {
        if attach >= 0, let o = ObjectLive.shared.objects[attach] {
            let p = ObjectLive.shared.pose(o, now: now)
            return (p.pos, p.pos + p.rot.act(SIMD3(0, 1, 0)) * 10)
        }
        guard let eye else { return nil }
        let e = Self.nilai(eyeMove, eye, now)
        var l = look.map { Self.nilai(lookMove, $0, now) } ?? me
        if simd_distance(e, l) < 0.05 { l = e + SIMD3(0, 1, 0) }
        return (e, l)
    }
}

/// Menu server (CreateMenu / ShowMenuForPlayer).
struct ServerMenu: Equatable {
    var id: Int
    var judul: String
    var kolom: [String]
    var baris: [[String]]
    var aktif: [Bool]

    init(_ e: SampEventObj) {
        id = e.a
        judul = e.title
        let n = max(1, e.b)
        kolom = Array([e.button1, e.button2].prefix(n))
        baris = e.text.isEmpty ? [] : e.text.components(separatedBy: "\n").map { Array($0.components(separatedBy: "\t").prefix(n)) }
        let boleh = e.eventId != 0
        let izin = e.ints.map { $0.intValue != 0 }
        aktif = baris.indices.map { boleh && ($0 < izin.count ? izin[$0] : true) }
    }
}

/// Satu baris kabar "siapa menembak siapa".
struct KabarTewas: Identifiable, Equatable {
    let id: Int
    var pembunuh: String
    var korban: String
    var warnaPembunuh: UInt32
    var warnaKorban: UInt32
    var senjata: Int
    var sampai: Date
}

/// Radio / lagu dari server (PlayAudioStreamForPlayer).
@MainActor
final class AliranSuara {
    static let shared = AliranSuara()
    private var player: AVPlayer?
    private var titik: SIMD3<Float>?
    private var jarak: Float = 0
    private var nomor = 0

    func putar(_ alamat: String, titik p: SIMD3<Float>?, jarak j: Float) {
        berhenti()
        guard let u = URL(string: alamat.trimmingCharacters(in: .whitespacesAndNewlines)),
              let skema = u.scheme?.lowercased(), skema == "http" || skema == "https" else { return }
        titik = p; jarak = j
        nomor += 1
        let ini = nomor
        let ujung = u.pathExtension.lowercased()
        if ujung == "pls" || ujung == "m3u" {
            // daftar putar: ambil alamat pertama di dalamnya
            Task {
                guard let (d, _) = try? await URLSession.shared.data(from: u), d.count < 100_000 else { return }
                let isi = String(decoding: d, as: UTF8.self).components(separatedBy: .newlines)
                    .compactMap { baris -> URL? in
                        guard let r = baris.range(of: "http", options: .caseInsensitive) else { return nil }
                        return URL(string: String(baris[r.lowerBound...]).trimmingCharacters(in: .whitespaces))
                    }.first
                guard let isi, ini == self.nomor else { return }
                self.mulai(isi)
            }
        } else {
            mulai(u)
        }
    }

    private func mulai(_ u: URL) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let p = AVPlayer(url: u)
        p.volume = titik == nil ? 1 : 0
        p.play()
        player = p
    }

    func berhenti() {
        nomor += 1
        player?.pause()
        player = nil
        titik = nil
    }

    /// Suara yang punya tempat di dunia mengecil menurut jarak.
    func perbarui(_ me: SIMD3<Float>) {
        guard let player, let titik, jarak > 0 else { return }
        player.volume = max(0, min(1, 1 - simd_distance(me, titik) / jarak))
    }
}

/// Angka spidometer kendaraan yang sedang dinaiki.
final class SpidoLive: ObservableObject {
    static let shared = SpidoLive()
    @Published private(set) var laju = 0        // km/jam
    @Published private(set) var darah = 100     // persen
    @Published private(set) var model = 0

    func isi(laju l: Float, darah d: Float, model m: Int) {
        let a = Int(max(0, min(999, l)).rounded())
        // 250 ke bawah berarti mesin terbakar, jadi dihitung sebagai 0%
        let b = Int((max(0, min(1, (d - 250) / 750)) * 100).rounded())
        if a != laju { laju = a }
        if b != darah { darah = b }
        if m != model { model = m }
    }
}
