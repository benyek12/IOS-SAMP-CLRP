import SwiftUI

/// Isi peta dari server: posisi pemain sendiri, pemain lain di sekitar, checkpoint, ikon peta
/// (SetPlayerMapIcon), dan gang zone. Dipisah dari SampSession supaya chat tidak ikut digambar ulang.
@MainActor
final class MapLive: ObservableObject {
    struct Point: Equatable { var x: Float; var y: Float }
    struct Me: Equatable { var x: Float; var y: Float; var z: Float; var angle: Float }
    struct Blip: Equatable { var x: Float; var y: Float; var color: UInt32; var name: String }
    struct Icon: Equatable { var x: Float; var y: Float; var type: Int; var color: UInt32 }
    struct Zone: Equatable { var x0: Float; var y0: Float; var x1: Float; var y1: Float; var color: UInt32; var flash: UInt32? }
    struct Race: Equatable { var at: Point; var next: Point?; var finish: Bool }

    @Published var me: Me?
    @Published var interior = 0
    @Published var checkpoint: Point?
    @Published var race: Race?
    @Published var icons: [Int: Icon] = [:]
    @Published var zones: [Int: Zone] = [:]
    @Published var players: [Int: Blip] = [:]
    @Published var markersMode = 1
    @Published var waypoint: Point?
    /// Naik setiap kali server memindahkan pemain (spawn, SetPlayerPos, arah hadap).
    @Published var teleportSeq = 0

    private var pending: [Int: Blip] = [:]
    private var dirty = false
    private var names: [Int: (String, UInt32)] = [:]

    func reset() {
        me = nil; interior = 0; checkpoint = nil; race = nil
        icons = [:]; zones = [:]; players = [:]; pending = [:]; names = [:]; markersMode = 1; waypoint = nil
    }

    func setMe(x: Float, y: Float, z: Float, angle: Float) {
        me = Me(x: x, y: y, z: z, angle: angle)
        teleportSeq += 1
    }

    /// Posisi dari gerakan pemain sendiri di dunia 3D (bukan perintah server).
    func setMeLocal(x: Float, y: Float, z: Float, angle: Float) {
        me = Me(x: x, y: y, z: z, angle: angle)
    }

    func flushPlayers() {
        guard dirty else { return }
        dirty = false
        players = pending
    }

    func handle(_ e: SampEventObj) {
        switch e.kind {
        case .setInterior:
            interior = e.a
        case .checkpoint:
            checkpoint = e.a != 0 ? Point(x: e.x, y: e.y) : nil
        case .raceCheckpoint:
            if e.a != 0 {
                let hasNext = !(e.tx == 0 && e.ty == 0)
                race = Race(at: Point(x: e.x, y: e.y), next: hasNext ? Point(x: e.tx, y: e.ty) : nil, finish: e.style == 1 || e.style == 4)
            } else {
                race = nil
            }
        case .mapIcon:
            icons[e.a] = Icon(x: e.x, y: e.y, type: e.b, color: e.color)
        case .mapIconRemove:
            icons.removeValue(forKey: e.a)
        case .gangZone:
            switch e.b {
            case 0: zones[e.a] = Zone(x0: min(e.x, e.tx), y0: min(e.y, e.ty), x1: max(e.x, e.tx), y1: max(e.y, e.ty), color: e.color, flash: nil)
            case 1: zones.removeValue(forKey: e.a)
            case 2: zones[e.a]?.flash = e.color
            case 3: zones[e.a]?.flash = nil
            default: break
            }
        case .markers:
            markersMode = e.a
        case .playerInfo:
            names[e.a] = (e.text, e.color)
            if var p = pending[e.a] { p.name = e.text; p.color = e.color; pending[e.a] = p; dirty = true }
        case .playerIn:
            if !e.text.isEmpty { names[e.a] = (e.text, e.color) }
            let n = names[e.a]
            pending[e.a] = Blip(x: e.x, y: e.y, color: e.color != 0 ? e.color : (n?.1 ?? 0xFFFFFFFF), name: e.text.isEmpty ? (n?.0 ?? "") : e.text)
            dirty = true
        case .playerOut:
            pending.removeValue(forKey: e.a); dirty = true
        case .remoteSync:
            if var p = pending[e.a] {
                p.x = e.x; p.y = e.y
                pending[e.a] = p
            } else {
                let n = names[e.a]
                pending[e.a] = Blip(x: e.x, y: e.y, color: n?.1 ?? 0xFFFFFFFF, name: n?.0 ?? "")
            }
            dirty = true
        default:
            break
        }
    }

    /// Tujuan yang dipandu: checkpoint balapan, checkpoint biasa, lalu tanda peta sendiri.
    var target: Point? { race?.at ?? checkpoint ?? waypoint }
}

/// Ikon radar GTA SA (tipe SetPlayerMapIcon) -> simbol & nama.
enum RadarIcon {
    static func info(_ t: Int) -> (symbol: String, name: String, color: Color) {
        switch t {
        case 5: return ("airplane", "Bandara", Neon.cyan)
        case 6: return ("scope", "Ammu-Nation", Neon.red)
        case 7: return ("scissors", "Barber", Neon.magenta)
        case 9: return ("ferry.fill", "Pelabuhan", Neon.cyan)
        case 10, 14, 17, 29, 50: return ("fork.knife", "Makanan", Color(hex: 0xFFB020))
        case 20: return ("flame.fill", "Pemadam", Neon.red)
        case 22: return ("cross.case.fill", "Rumah sakit", Neon.red)
        case 25, 44: return ("suit.club.fill", "Kasino", Neon.magenta)
        case 27, 63: return ("wrench.and.screwdriver.fill", "Bengkel", Neon.cyan)
        case 30: return ("shield.lefthalf.filled", "Polisi", Neon.blue)
        case 31: return ("house.fill", "Rumah dijual", Neon.green)
        case 32: return ("house.fill", "Rumah", Neon.red)
        case 33, 53: return ("flag.checkered", "Balapan", Neon.text)
        case 35: return ("bed.double.fill", "Rumah aman", Neon.green)
        case 36: return ("graduationcap.fill", "Sekolah", Neon.cyan)
        case 39: return ("paintbrush.pointed.fill", "Tato", Neon.magenta)
        case 41: return ("mappin", "Tanda", Neon.magenta)
        case 45: return ("tshirt.fill", "Pakaian", Neon.magenta)
        case 48: return ("music.note", "Klub", Neon.magenta)
        case 49: return ("wineglass.fill", "Bar", Color(hex: 0xFFB020))
        case 51: return ("truck.box.fill", "Truk", Neon.cyan)
        case 52: return ("dollarsign.circle.fill", "Bank", Neon.green)
        case 54: return ("dumbbell.fill", "Gym", Neon.cyan)
        case 55: return ("car.fill", "Kendaraan", Neon.cyan)
        case 56: return ("lightbulb.fill", "Titik", Neon.text)
        case 58, 59, 60, 61, 62: return ("person.3.fill", "Geng", Neon.magenta)
        default: return ("mappin.circle.fill", "Lokasi", Neon.magenta)
        }
    }
}
