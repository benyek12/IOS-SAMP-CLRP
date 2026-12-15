import Foundation
import SceneKit
import simd

/// Daftar kendaraan dari data/vehicles.ide (bagian "cars").
struct VehicleCatalog {
    struct Entry {
        let model: String
        let txd: String
        let type: String
        let wheelFront: Float
        let wheelRear: Float
    }
    var cars: [Int: Entry] = [:]

    mutating func add(_ text: String) {
        var inCars = false
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if let h = line.firstIndex(of: "#") { line = String(line[..<h]).trimmingCharacters(in: .whitespaces) }
            if line.isEmpty { continue }
            let low = line.lowercased()
            if low == "cars" { inCars = true; continue }
            if low == "end" { inCars = false; continue }
            guard inCars else { continue }
            let f = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard f.count >= 4, let id = Int(f[0]) else { continue }
            let wf = f.count > 12 ? (Float(f[12]) ?? 0.7) : 0.7
            let wr = f.count > 13 ? (Float(f[13]) ?? wf) : wf
            cars[id] = Entry(model: f[1].lowercased(), txd: f[2].lowercased(), type: f[3].lowercased(),
                             wheelFront: wf, wheelRear: wr)
        }
    }
}

/// Tabel warna kendaraan dari data/carcols.dat (bagian "col"). SA-MP memakai indeks 0...255;
/// indeks di atas tabel GTA dipetakan ulang ke tabel yang ada.
struct CarPalette {
    var colors: [SIMD3<UInt8>] = []

    mutating func add(_ text: String) {
        var inCol = false
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if let h = line.firstIndex(of: "#") { line = String(line[..<h]).trimmingCharacters(in: .whitespaces) }
            if line.isEmpty { continue }
            let low = line.lowercased()
            if low == "col" { inCol = true; continue }
            if low == "end" || low == "car" || low == "car4" { inCol = false; continue }
            guard inCol else { continue }
            let n = line.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\t" }).compactMap { Int($0) }
            guard n.count >= 3 else { continue }
            colors.append(SIMD3(UInt8(clamping: n[0]), UInt8(clamping: n[1]), UInt8(clamping: n[2])))
        }
    }

    func color(_ i: Int) -> UIColor {
        guard !colors.isEmpty else { return .white }
        let c = colors[(max(0, i)) % colors.count]
        return UIColor(red: CGFloat(c.x) / 255, green: CGFloat(c.y) / 255, blue: CGFloat(c.z) / 255, alpha: 1)
    }
}

/// File kendaraan dari paket game (daftar + warna), dimuat sekali.
final class VehicleResources {
    static let paths = ["data/vehicles.ide", "data/carcols.dat"]
    let catalog: VehicleCatalog
    let palette: CarPalette
    init(catalog: VehicleCatalog, palette: CarPalette) { self.catalog = catalog; self.palette = palette }

    private static var shared: VehicleResources?
    private static var loading = false
    private static var waiters: [(VehicleResources?) -> Void] = []

    @MainActor
    static func get(_ done: @escaping (VehicleResources?) -> Void) {
        if let s = shared { done(s); return }
        waiters.append(done)
        guard !loading else { return }
        loading = true
        Task {
            var cat = VehicleCatalog()
            var pal = CarPalette()
            if let d = try? await GameFiles.shared.data(paths[0]) { cat.add(String(decoding: d, as: UTF8.self)) }
            if let d = try? await GameFiles.shared.data(paths[1]) { pal.add(String(decoding: d, as: UTF8.self)) }
            let res: VehicleResources? = cat.cars.isEmpty ? nil : VehicleResources(catalog: cat, palette: pal)
            shared = res
            loading = false
            let w = waiters
            waiters = []
            for f in w { f(res) }
        }
    }
}

/// Satu model kendaraan yang sudah jadi node SceneKit (dibagi semua kendaraan dengan model sama).
final class VehicleTemplate {
    struct Paint { let node: String; let material: Int; let slot: Int }
    struct Light { let node: String; let material: Int; let front: Bool }
    let node: SCNNode
    let paint: [Paint]
    var lights: [Light] = []
    /// posisi lampu depan (koordinat model) untuk sorot lampu kendaraan sendiri
    var headlight = SIMD3<Float>(0, 2, 0.3)
    /// baling-baling: nama node dan sumbu putarnya
    var rotors: [(node: String, axis: SIMD3<Float>)] = []
    /// Jarak dari titik pusat kendaraan ke bawah roda.
    let groundOffset: Float
    /// Kursi: 0 sopir, 1 penumpang depan, 2 belakang kiri, 3 belakang kanan (koordinat model).
    let seats: [SIMD3<Float>]
    let wheelRadius: Float
    let type: String
    let length: Float
    init(node: SCNNode, paint: [Paint], groundOffset: Float, seats: [SIMD3<Float>], wheelRadius: Float, type: String, length: Float) {
        self.node = node; self.paint = paint; self.groundOffset = groundOffset; self.seats = seats
        self.wheelRadius = wheelRadius; self.type = type; self.length = length
    }

    var isBike: Bool { type == "bike" || type == "bmx" }
    var isBoat: Bool { type == "boat" }
    var isHeli: Bool { type == "heli" }
    var isPlane: Bool { type == "plane" }
    var flies: Bool { isHeli || isPlane }
}

extension WorldRenderer {
    /// Dipanggil di antrean build: model kendaraan, roda disalin ke tiap dummy roda.
    func vehicleTemplate(_ e: VehicleCatalog.Entry) -> VehicleTemplate? {
        guard let dff = worldData.img.read(e.model + ".dff") else { return nil }
        let (meshes, frames) = DFFReader.readNamed(dff)
        guard !meshes.isEmpty else { return nil }
        let root = SCNNode()
        var paint: [VehicleTemplate.Paint] = []
        var minZ = Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
        let wheelDummies = ["wheel_lf_dummy", "wheel_rf_dummy", "wheel_lb_dummy", "wheel_rb_dummy", "wheel_lm_dummy", "wheel_rm_dummy"]
        let hasDummies = wheelDummies.contains { frames[$0] != nil }
        var wheel: (mesh: ModelMesh, at: SIMD3<Float>)?

        var lightMats: [VehicleTemplate.Light] = []
        var rotors: [(node: String, axis: SIMD3<Float>)] = []
        for (i, item) in meshes.enumerated() {
            let low = item.name.lowercased()
            if item.name == "wheel", hasDummies {
                if wheel == nil { wheel = (item.mesh, frames["wheel"] ?? frames["wheel_rf_dummy"] ?? .zero) }
                continue
            }
            // baling-baling: yang "moving" hanya dipakai GTA saat cepat; cukup putar yang "static"
            if low.hasPrefix("moving_rotor") || low.hasPrefix("moving_prop") { continue }
            var mesh = item.mesh
            var pivot: SIMD3<Float>?
            var axis = SIMD3<Float>(0, 0, 1)
            if low.hasPrefix("static_rotor") || low.hasPrefix("static_prop") {
                let at = frames[item.name] ?? .zero
                pivot = at
                mesh.positions = mesh.positions.map { $0 - at }
                if low == "static_rotor2" { axis = SIMD3(1, 0, 0) }
                else if low.hasPrefix("static_prop") { axis = SIMD3(0, 1, 0) }
            }
            guard let built = vehicleGeometry(mesh, txd: e.txd) else { continue }
            let slots = built.1
            let n = SCNNode(geometry: built.0)
            n.name = "p\(i)"
            if let pivot {
                n.simdPosition = pivot
                rotors.append((n.name!, axis))
            }
            for s in slots { paint.append(.init(node: n.name!, material: s.material, slot: s.slot)) }
            for l in built.2 { lightMats.append(.init(node: n.name!, material: l.material, front: l.front)) }
            for p in item.mesh.positions {
                minZ = min(minZ, p.z); minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            root.addChildNode(n)
        }

        var radius: Float = e.wheelFront / 2
        if let wheel {
            var local = wheel.mesh
            local.positions = local.positions.map { $0 - wheel.at }
            var r: Float = 0
            for p in local.positions { r = max(r, abs(p.z), abs(p.y)) }
            if r > 0.05 { radius = r }
            if let built = vehicleGeometry(local, txd: e.txd) {
                let g = built.0, slots = built.1
                for (k, d) in wheelDummies.enumerated() {
                    guard let at = frames[d] else { continue }
                    let left = k % 2 == 0
                    let front = k < 2
                    let holder = SCNNode()
                    holder.name = d
                    holder.simdPosition = at
                    if left { holder.simdOrientation = simd_quatf(angle: .pi, axis: SIMD3(0, 0, 1)) }
                    let spin = SCNNode(geometry: g)
                    spin.name = "spin"
                    let scale: Float = front || e.wheelFront <= 0 ? 1 : max(0.5, min(2, e.wheelRear / e.wheelFront))
                    spin.simdScale = SIMD3(repeating: scale)
                    holder.addChildNode(spin)
                    root.addChildNode(holder)
                    minZ = min(minZ, at.z - radius * scale)
                    for s in slots { paint.append(.init(node: d, material: s.material, slot: s.slot)) }
                }
            }
        }
        if minZ == .greatestFiniteMagnitude { minZ = -0.6 }

        // kursi
        let front = frames["ped_frontseat"] ?? SIMD3(0.45, 0.1, 0.1)
        let back = frames["ped_backseat"]
        var seats: [SIMD3<Float>]
        if e.type == "bike" || e.type == "bmx" || e.type == "quad" {
            let b = back ?? front + SIMD3(0, -0.5, 0.05)
            seats = [front, b, b, b]
        } else {
            let fx = abs(front.x)
            let b = back ?? SIMD3(fx, front.y - 1.0, front.z)
            seats = [SIMD3(-fx, front.y, front.z), SIMD3(fx, front.y, front.z),
                     SIMD3(-abs(b.x), b.y, b.z), SIMD3(abs(b.x), b.y, b.z)]
        }
        let length = maxY > minY ? maxY - minY : 4.5
        let t = VehicleTemplate(node: root, paint: paint, groundOffset: -minZ, seats: seats, wheelRadius: radius,
                                type: e.type, length: length)
        t.lights = lightMats
        t.rotors = rotors
        if let h = frames["headlights"] { t.headlight = SIMD3(0, h.y, h.z) }
        else if maxY > minY { t.headlight = SIMD3(0, maxY - 0.3, 0.2) }
        return t
    }

    /// Geometri kendaraan (diterangi lampu, bukan warna titik) + daftar materi yang memakai warna cat.
    private func vehicleGeometry(_ m: ModelMesh, txd: String) -> (SCNGeometry, [(material: Int, slot: Int)], [(material: Int, front: Bool)])? {
        guard !m.positions.isEmpty, !m.parts.isEmpty else { return nil }
        var sources: [SCNGeometrySource] = [SCNGeometrySource(vertices: m.positions.map { SCNVector3($0.x, $0.y, $0.z) })]
        if let n = m.normals, n.count == m.positions.count {
            sources.append(SCNGeometrySource(normals: n.map { SCNVector3($0.x, $0.y, $0.z) }))
        }
        if let uv = m.uvs, uv.count == m.positions.count {
            sources.append(SCNGeometrySource(textureCoordinates: uv.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }))
        }
        var elements: [SCNGeometryElement] = []
        var mats: [SCNMaterial] = []
        var slots: [(material: Int, slot: Int)] = []
        var lightSlots: [(material: Int, front: Bool)] = []
        for part in m.parts {
            elements.append(SCNGeometryElement(indices: part.indices, primitiveType: .triangles))
            var mat = part.material < m.materials.count ? m.materials[part.material] : ModelMesh.Material(texture: nil, color: SIMD4(255, 255, 255, 255))
            let c = mat.color
            var slot = 0
            // warna pengganti GTA: hijau = cat utama, magenta = cat kedua, cyan/ungu = cat ketiga/keempat
            if c.x == 60 && c.y == 255 && c.z == 0 { slot = 1 }
            else if c.x == 255 && c.y == 0 && c.z == 175 { slot = 2 }
            else if c.x == 0 && c.y == 255 && c.z == 255 { slot = 1 }
            else if c.x == 255 && c.y == 0 && c.z == 255 { slot = 2 }
            // warna pengganti lampu (depan/belakang) -> putih
            let lights: [SIMD3<UInt8>] = [SIMD3(255, 175, 0), SIMD3(0, 255, 200), SIMD3(185, 255, 0), SIMD3(255, 60, 0)]
            if lights.contains(SIMD3(c.x, c.y, c.z)) {
                mat.color = SIMD4(255, 255, 255, c.w)
                let front = (c.x == 255 && c.y == 175) || (c.x == 0 && c.y == 255)
                lightSlots.append((mats.count, front))
            }
            if slot != 0 { mat.color = SIMD4(255, 255, 255, c.w); slots.append((mats.count, slot)) }
            let sm = material(mat, txd: txd, prelit: false)
            sm.lightingModel = .blinn
            sm.specular.contents = UIColor(white: slot != 0 ? 0.45 : 0.15, alpha: 1)
            sm.shininess = 0.4
            if c.w < 250 {
                sm.transparency = CGFloat(c.w) / 255
                sm.blendMode = .alpha
                sm.writesToDepthBuffer = false
            }
            mats.append(sm)
        }
        let g = SCNGeometry(sources: sources, elements: elements)
        g.materials = mats
        return (g, slots, lightSlots)
    }
}
