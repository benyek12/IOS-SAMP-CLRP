import Foundation
import UIKit
import SceneKit
import Metal
import simd

/// Menggambar kota GTA SA di sekitar pemain dengan SceneKit.
/// Semua node kota ada di bawah `root` yang memakai koordinat GTA (Z ke atas); root diputar -90° di sumbu X
/// supaya cocok dengan SceneKit (Y ke atas).
/// - Gedung detail (HD): dikelompokkan per sel 100 m, digabung (flatten) supaya draw call sedikit.
/// - LOD (gedung jauh versi kasar): satu node per gedung, tampil kalau sel anak-anaknya belum dimuat.
final class WorldRenderer {
    let scene = SCNScene()
    let root = SCNNode()
    let cameraNode = SCNNode()
    let device: MTLDevice?
    private let queue = DispatchQueue(label: "world.build", qos: .userInitiated)
    private let colQueue = DispatchQueue(label: "world.collision", qos: .userInitiated)
    let collision: WorldCollision
    private(set) var area: Int32 = 0
    private let world: WorldData
    private let commandQueue: MTLCommandQueue?

    // dipakai di main thread
    private var loadedCells: [Int64: SCNNode] = [:]
    private var buildingCells = Set<Int64>()
    private var lodNodes: [Int32: SCNNode] = [:]
    private var buildingLods = Set<Int32>()
    private var lodChildCells: [Int32: [Int64]] = [:]
    /// Pusat saat daftar sel terakhir dihitung; 1e9 = hitung ulang di tick berikutnya.
    private var lastCenter = SIMD2<Float>(1e9, 1e9)
    /// Pusat kota yang sedang dimuat.
    private var pusat = SIMD2<Float>(1480, -1720)
    private var lastArea: Int32 = -1
    private var player = SCNNode()
    private var others: [Int: SCNNode] = [:]
    /// Karakter ber-skin (pemain sendiri dan pemain lain).
    private(set) lazy var peds = PedSystem(renderer: self, parent: root)
    /// Kendaraan dari server (dan yang sedang disetir sendiri).
    private(set) lazy var vehicles = VehicleSystem(renderer: self, parent: root)
    /// Objek dari server (CreateObject / MoveObject).
    private(set) lazy var objects = ObjectSystem(renderer: self, parent: root)
    /// Label 3D, pickup, nama pemain, balon chat.
    private(set) lazy var labels = LabelSystem(renderer: self, parent: root)
    /// Gedung bawaan yang dihapus server.
    private var removals: [WorldRemoval] = []
    /// Kamera ikut di belakang kendaraan kalau tidak digeser pemain beberapa saat.
    var lastManualCamera: CFTimeInterval = 0
    private var pedOthers = Set<Int>()
    private var playerSpeed: Float = 0
    private var playerAir = false
    var buildQueue: DispatchQueue { queue }
    var worldData: WorldData { world }
    private let water = SCNNode()

    // kamera orbit
    var yaw: Float = 0
    var pitch: Float = 0.26
    var distance: Float = 7.5
    /// Tambahan jarak saat di kendaraan.
    var extraDistance: Float = 0
    /// Kamera dari server (login, pilih karakter, adegan). nil = kamera orbit di belakang pemain.
    var fixedCamera: (eye: SIMD3<Float>, look: SIMD3<Float>)?
    /// Tubuh sendiri tidak digambar (sedang menonton, atau belum punya posisi).
    var hideMe = false
    private(set) var eyePos = SIMD3<Float>(1480, -1720, 20)
    private var target = SIMD3<Float>(1480, -1720, 14)
    private var playerAngle: Float = 0

    // dipakai di antrean build
    private var modelCache: [Int32: SCNNode?] = [:]
    private var texCache: [String: Any] = [:]
    private let useBC: Bool

    private var hdRadius: Float = 260
    private var lodRadius: Float = 1500
    private var pengamatMemori: NSObjectProtocol?

    init(world: WorldData, device: MTLDevice?) {
        self.world = world
        self.device = device
        self.commandQueue = device?.makeCommandQueue()
        self.collision = WorldCollision(world: world, cols: world.cols)
        #if targetEnvironment(simulator)
        useBC = false   // GPU Mac bisa membaca BC, GPU iPhone tidak: simulator dibuat memakai jalur yang sama dengan iPhone
        #else
        if #available(iOS 16.4, *), let device { useBC = device.supportsBCTextureCompression } else { useBC = false }
        #endif

        root.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(root)

        let cam = SCNCamera()
        cam.zNear = 0.3
        cam.zFar = 2200
        cam.fieldOfView = 62
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)

        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient; amb.light?.intensity = 650
        scene.rootNode.addChildNode(amb)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light?.type = .directional; sun.light?.intensity = 700
        sun.eulerAngles = SCNVector3(-0.9, 0.6, 0)
        scene.rootNode.addChildNode(sun)

        let plane = SCNPlane(width: 8000, height: 8000)
        let wm = SCNMaterial()
        wm.lightingModel = .constant
        wm.diffuse.contents = UIColor(red: 0.16, green: 0.33, blue: 0.42, alpha: 0.92)
        wm.isDoubleSided = true
        plane.firstMaterial = wm
        water.geometry = plane
        water.position = SCNVector3(0, 0, -0.2)
        root.addChildNode(water)

        let cap = SCNCapsule(capRadius: 0.35, height: 1.8)
        let pm = SCNMaterial(); pm.lightingModel = .constant
        pm.diffuse.contents = UIColor(red: 1, green: 0.18, blue: 0.75, alpha: 1)
        cap.firstMaterial = pm
        player.geometry = cap
        player.eulerAngles.x = .pi / 2
        root.addChildNode(player)

        for i in world.index.instances.indices {
            let inst = world.index.instances[i]
            guard inst.lod >= 0 else { continue }
            let key = WorldIndex.cellKey(Int32((inst.pos.x / world.index.cellSize).rounded(.down)),
                                         Int32((inst.pos.y / world.index.cellSize).rounded(.down)))
            if lodChildCells[inst.lod]?.contains(key) != true { lodChildCells[inst.lod, default: []].append(key) }
        }
        setHour(12)
        pengamatMemori = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                                                queue: .main) { [weak self] _ in self?.hematMemori() }
    }

    deinit { if let o = pengamatMemori { NotificationCenter.default.removeObserver(o) } }

    /// Memori HP hampir habis: lepas model dan tekstur yang tidak tampil lalu pendekkan jarak pandang,
    /// supaya aplikasi tidak ditutup iOS.
    private func hematMemori() {
        hdRadius = max(160, hdRadius - 50)
        lodRadius = max(700, lodRadius - 400)
        lastCenter = SIMD2(1e9, 1e9)
        queue.async { [weak self] in
            self?.modelCache.removeAll()
            self?.texCache.removeAll()
        }
    }

    // MARK: input dari game

    func setPlayer(x: Float, y: Float, z: Float, angle: Float) {
        target = SIMD3(x, y, z)
        playerAngle = angle
        player.position = SCNVector3(x, y, z)
        updateCamera()
    }

    /// Dipanggil tiap frame tampilan: gerak tubuh pemain sendiri dan pemain lain.
    func animatePeds(dt: Float, speed: Float, airborne: Bool, seated: (pos: SIMD3<Float>, rot: simd_quatf, anim: String)? = nil) {
        playerSpeed = speed
        playerAir = airborne
        let shown = peds.updateMe(pos: target, angle: playerAngle, speed: speed, airborne: airborne, dt: dt, seated: seated)
        peds.setMeHidden(hideMe)
        player.isHidden = shown || hideMe
        pedOthers = peds.updateOthers(dt: dt, center: target)
        for id in pedOthers { if let n = others[id] { n.removeFromParentNode(); others[id] = nil } }
        let c = cameraNode.simdPosition
        labels.update(dt: dt, me: target, camera: SIMD3(c.x, -c.z, c.y))
    }

    /// Gerak semua kendaraan, dipanggil tiap frame sebelum karakter.
    func animateVehicles(dt: Float) {
        vehicles.update(dt: dt, center: target, area: area)
        objects.update(dt: dt, center: target)
    }

    /// RemoveBuildingForPlayer: gedung yang cocok tidak digambar dan tidak bertabrakan lagi.
    func setRemovals(_ list: [WorldRemoval]) {
        guard list.count != removals.count else { return }
        removals = list
        for (_, n) in loadedCells { n.removeFromParentNode() }
        for (_, n) in lodNodes { n.removeFromParentNode() }
        loadedCells.removeAll(); lodNodes.removeAll()
        lastCenter = SIMD2(1e9, 1e9)
        collision.setRemovals(list)
    }

    /// Kamera pelan-pelan pindah ke belakang kendaraan saat melaju.
    func followHeading(_ heading: Float, speed: Float, dt: Float) {
        guard speed > 2, CACurrentMediaTime() - lastManualCamera > 1.5 else { return }
        let want = heading - .pi / 2   // kamera di belakang: arah (cos yaw, sin yaw) = -maju
        var d = (want - yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        yaw += d * min(1, dt * 2.2)
        updateCamera()
    }

    func setOthers(_ list: [Int: (x: Float, y: Float, color: UInt32)]) {
        for (id, n) in others where list[id] == nil || pedOthers.contains(id) { n.removeFromParentNode(); others[id] = nil }
        for (id, p) in list where !pedOthers.contains(id) {
            let n: SCNNode
            if let e = others[id] { n = e } else {
                n = SCNNode(geometry: SCNCapsule(capRadius: 0.35, height: 1.8))
                let m = SCNMaterial(); m.lightingModel = .constant
                n.geometry?.firstMaterial = m
                n.eulerAngles.x = .pi / 2
                root.addChildNode(n)
                others[id] = n
            }
            let c = p.color
            n.geometry?.firstMaterial?.diffuse.contents = UIColor(red: CGFloat((c >> 24) & 255) / 255, green: CGFloat((c >> 16) & 255) / 255,
                                                                  blue: CGFloat((c >> 8) & 255) / 255, alpha: 1)
            n.position = SCNVector3(p.x, p.y, PedLive.shared.remotes[id]?.pos.z ?? target.z)
        }
    }

    func setHour(_ h: Int) {
        let day: (CGFloat, CGFloat, CGFloat)
        switch h {
        case 6..<8: day = (0.95, 0.66, 0.45)
        case 8..<18: day = (0.55, 0.74, 0.92)
        case 18..<20: day = (0.92, 0.52, 0.38)
        case 20..<22, 5..<6: day = (0.22, 0.2, 0.38)
        default: day = (0.05, 0.06, 0.14)
        }
        let c = UIColor(red: day.0, green: day.1, blue: day.2, alpha: 1)
        scene.background.contents = c
        scene.fogColor = c
        scene.fogStartDistance = 380
        scene.fogEndDistance = 1500
    }

    func updateCamera() {
        let focus: SIMD3<Float>
        if let f = fixedCamera {
            eyePos = f.eye
            focus = f.look
        } else {
            let cp = cos(pitch), sp = sin(pitch)
            let dir = SIMD3<Float>(cos(yaw) * cp, sin(yaw) * cp, sp)  // GTA: dari target ke kamera
            focus = target + SIMD3(0, 0, 0.8)
            // di dalam ruangan kamera lebih dekat; di mana pun kamera berhenti di depan dinding
            var d = (area == 0 ? distance : min(distance, 5)) + extraDistance
            if let wall = collision.rayHit(from: focus, dir: dir, max: d + 0.3) { d = max(0.7, min(d, wall - 0.3)) }
            eyePos = focus + dir * d
        }
        cameraNode.position = Self.toScene(eyePos)
        cameraNode.look(at: Self.toScene(focus), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    }

    /// Garis bidik: dari kamera lurus ke tengah layar (koordinat GTA).
    func aimRay() -> (eye: SIMD3<Float>, dir: SIMD3<Float>) {
        let cp = cos(pitch), sp = sin(pitch)
        return (eyePos, -SIMD3<Float>(cos(yaw) * cp, sin(yaw) * cp, sp))
    }

    static func toScene(_ g: SIMD3<Float>) -> SCNVector3 { SCNVector3(g.x, g.z, -g.y) }

    // MARK: streaming

    /// Dipanggil berkala dari main thread.
    func tick(area: Int32) {
        self.area = area
        collision.update(center: SIMD2(target.x, target.y), area: area, queue: colQueue)
        // kota dimuat di sekitar kamera: saat login / menonton kamera bisa jauh dari pemain
        let v = fixedCamera?.eye ?? target
        let c = SIMD2(v.x, v.y)
        guard simd_distance(c, lastCenter) > 15 || area != lastArea else { return }
        lastCenter = c
        pusat = c
        if area != lastArea {
            for (_, n) in loadedCells { n.removeFromParentNode() }
            for (_, n) in lodNodes { n.removeFromParentNode() }
            loadedCells.removeAll(); lodNodes.removeAll()
            lastArea = area
            water.isHidden = area != 0
        }
        let idx = world.index
        let cs = idx.cellSize

        // sel HD yang perlu ada
        var want = Set<Int64>()
        let r = Int32((hdRadius / cs).rounded(.up))
        let cx = Int32((c.x / cs).rounded(.down)), cy = Int32((c.y / cs).rounded(.down))
        for x in (cx - r)...(cx + r) {
            for y in (cy - r)...(cy + r) {
                let center = SIMD2((Float(x) + 0.5) * cs, (Float(y) + 0.5) * cs)
                if simd_distance(center, c) < hdRadius + cs * 0.7 { want.insert(WorldIndex.cellKey(x, y)) }
            }
        }
        for (k, n) in loadedCells where !want.contains(k) {
            // lepas sel yang sudah jauh (dengan sedikit jeda supaya tidak bolak-balik)
            let x = Int32(truncatingIfNeeded: k >> 32), y = Int32(truncatingIfNeeded: k)
            let center = SIMD2((Float(x) + 0.5) * cs, (Float(y) + 0.5) * cs)
            if simd_distance(center, c) > hdRadius + cs * 1.6 { n.removeFromParentNode(); loadedCells[k] = nil }
        }
        let order = want.filter { loadedCells[$0] == nil && !buildingCells.contains($0) }.sorted { a, b in
            dist(a, c) < dist(b, c)
        }
        for k in order { buildCell(k, area: area) }

        // LOD
        var wantLod = Set<Int32>()
        for i in idx.around(c.x, c.y, radius: lodRadius) {
            let inst = idx.instances[Int(i)]
            guard visibleArea(inst.area, area), let m = idx.models[inst.model], m.isLOD else { continue }
            let d = simd_distance(SIMD2(inst.pos.x, inst.pos.y), c)
            guard d < min(max(m.drawDist, 300), lodRadius) else { continue }
            if let kids = lodChildCells[i], kids.contains(where: { loadedCells[$0] != nil }) { continue }
            wantLod.insert(i)
        }
        for (i, n) in lodNodes where !wantLod.contains(i) { n.removeFromParentNode(); lodNodes[i] = nil }
        for i in wantLod where lodNodes[i] == nil && !buildingLods.contains(i) { buildLod(i) }
    }

    private func dist(_ k: Int64, _ c: SIMD2<Float>) -> Float {
        let cs = world.index.cellSize
        let x = Int32(truncatingIfNeeded: k >> 32), y = Int32(truncatingIfNeeded: k)
        return simd_distance(SIMD2((Float(x) + 0.5) * cs, (Float(y) + 0.5) * cs), c)
    }

    private func visibleArea(_ a: Int32, _ current: Int32) -> Bool {
        current == 0 ? (a == 0 || a == 13) : a == current
    }

    private func buildCell(_ key: Int64, area: Int32) {
        buildingCells.insert(key)
        let rem = removals
        queue.async { [weak self] in
            guard let self else { return }
            let idx = self.world.index
            let group = SCNNode()
            for i in idx.cells[key] ?? [] {
                let inst = idx.instances[Int(i)]
                guard self.visibleArea(inst.area, area), let m = idx.models[inst.model], !m.isLOD,
                      !WorldRemoval.hides(rem, inst), let tpl = self.template(inst.model) else { continue }
                let n = tpl.clone()
                n.simdPosition = inst.pos
                n.simdOrientation = inst.rot
                group.addChildNode(n)
            }
            let flat = group.childNodes.isEmpty ? group : group.flattenedClone()
            DispatchQueue.main.async {
                self.buildingCells.remove(key)
                guard area == self.lastArea, self.loadedCells[key] == nil, rem.count == self.removals.count else { return }
                if self.dist(key, self.pusat) > self.hdRadius + self.world.index.cellSize * 1.6 { return }
                self.root.addChildNode(flat)
                self.loadedCells[key] = flat
                // LOD yang anak-anaknya sudah tampil disembunyikan
                self.lastCenter = SIMD2(1e9, 1e9)
            }
            self.trimCaches()
        }
    }

    private func buildLod(_ i: Int32) {
        buildingLods.insert(i)
        let area = lastArea
        let rem = removals
        queue.async { [weak self] in
            guard let self else { return }
            let inst = self.world.index.instances[Int(i)]
            var node: SCNNode?
            if !WorldRemoval.hides(rem, inst), let tpl = self.template(inst.model) {
                let n = tpl.clone()
                n.simdPosition = inst.pos
                n.simdOrientation = inst.rot
                node = n
            }
            DispatchQueue.main.async {
                self.buildingLods.remove(i)
                guard let node, area == self.lastArea, self.lodNodes[i] == nil else { return }
                self.root.addChildNode(node)
                self.lodNodes[i] = node
            }
        }
    }

    private func trimCaches() {
        if modelCache.count > 2500 || texCache.count > 3000 {
            modelCache.removeAll()
            texCache.removeAll()
        }
    }

    // MARK: model & tekstur (antrean build)

    /// Model dari daftar IDE (dipanggil di antrean build).
    func modelTemplate(_ id: Int32) -> SCNNode? { template(id) }

    /// Material dengan tekstur pengganti (SetObjectMaterial). Dipanggil di antrean build.
    func replacementMaterial(texture name: String, txd: String, tint: UInt32) -> SCNMaterial? {
        guard self.texture(name, txd: txd) != nil else { return nil }
        let mat = material(ModelMesh.Material(texture: name, color: SIMD4(255, 255, 255, 255)), txd: txd, prelit: false)
        if tint != 0 {
            let a = CGFloat((tint >> 24) & 255) / 255
            mat.multiply.contents = UIColor(red: CGFloat((tint >> 16) & 255) / 255, green: CGFloat((tint >> 8) & 255) / 255,
                                            blue: CGFloat(tint & 255) / 255, alpha: 1)
            if a < 0.99 && a > 0 { mat.transparency = a }
        }
        return mat
    }

    private func template(_ id: Int32) -> SCNNode? {
        if let c = modelCache[id] { return c }
        var result: SCNNode?
        if id < 0 {
            // model custom 0.3.DL: berkas PC yang diunduh dari server, kalau gagal dibaca pakai model dasarnya
            result = customTemplate(id)
            if result == nil {
                var base = 0
                if SampBridge.dlFiles(forModel: Int(id), dff: nil, txd: nil, base: &base), base >= 0 {
                    result = template(Int32(base))
                }
            }
            modelCache[id] = result
            return result
        }
        if let m = world.index.models[id], let dff = world.img.read(m.name + ".dff") {
            let meshes = DFFReader.read(dff)
            if !meshes.isEmpty {
                let n = SCNNode()
                for mesh in meshes {
                    if let g = geometry(mesh, txd: m.txd) { n.addChildNode(SCNNode(geometry: g)) }
                }
                result = n.childNodes.isEmpty ? nil : (n.childNodes.count == 1 ? n.childNodes[0] : n)
            }
        }
        modelCache[id] = result
        return result
    }

    private var customCols: [Int32: ColModel?] = [:]
    private let customColLock = NSLock()

    /// Collision model custom 0.3.DL (tertanam di dff-nya; kalau tidak ada, collision model dasar).
    func customCollision(_ id: Int32) -> ColModel? {
        customColLock.lock()
        if let c = customCols[id] { customColLock.unlock(); return c }
        customColLock.unlock()
        var dffCrc: UInt32 = 0, txdCrc: UInt32 = 0
        var base = 0
        var col: ColModel?
        if SampBridge.dlFiles(forModel: Int(id), dff: &dffCrc, txd: &txdCrc, base: &base) {
            if let dff = DLStore.shared.data(dffCrc, kind: 1) { col = DFFReader.embeddedCol(dff) }
            if col == nil, base >= 0, let m = world.index.models[Int32(base)] { col = collision.baseCol(m.name) }
        }
        customColLock.lock(); customCols[id] = col; customColLock.unlock()
        return col
    }

    /// Muat TXD PC model custom (sekali) dan kembalikan nama kamusnya untuk material.
    func customTxd(_ crc: UInt32) -> String {
        let key = String(format: "dl_%08X", crc)
        if crc != 0, !world.tex.hasCustom(key), let txd = DLStore.shared.data(crc, kind: 2) {
            world.tex.addCustom(key, PCTxd.read(txd))
        }
        return key
    }

    private func customTemplate(_ id: Int32) -> SCNNode? {
        var dffCrc: UInt32 = 0, txdCrc: UInt32 = 0
        var base = 0
        guard SampBridge.dlFiles(forModel: Int(id), dff: &dffCrc, txd: &txdCrc, base: &base),
              let dff = DLStore.shared.data(dffCrc, kind: 1) else { return nil }
        let txdKey = customTxd(txdCrc)
        let meshes = DFFReader.read(dff)
        guard !meshes.isEmpty else { return nil }
        let n = SCNNode()
        for mesh in meshes {
            if let g = geometry(mesh, txd: txdKey) { n.addChildNode(SCNNode(geometry: g)) }
        }
        return n.childNodes.isEmpty ? nil : (n.childNodes.count == 1 ? n.childNodes[0] : n)
    }

    private func geometry(_ m: ModelMesh, txd: String) -> SCNGeometry? {
        guard !m.positions.isEmpty else { return nil }
        var sources: [SCNGeometrySource] = []
        let pos = m.positions.map { SCNVector3($0.x, $0.y, $0.z) }
        sources.append(SCNGeometrySource(vertices: pos))
        if let n = m.normals, n.count == m.positions.count {
            sources.append(SCNGeometrySource(normals: n.map { SCNVector3($0.x, $0.y, $0.z) }))
        }
        if let uv = m.uvs, uv.count == m.positions.count {
            sources.append(SCNGeometrySource(textureCoordinates: uv.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }))
        }
        let prelit = m.colors != nil && m.colors!.count == m.positions.count
        if prelit, let cols = m.colors {
            var floats = [Float]()
            floats.reserveCapacity(cols.count * 4)
            for c in cols {
                // warna malam/siang HP biasanya redup, dinaikkan sedikit
                floats.append(min(1, Float(c.x) / 255 * 1.5)); floats.append(min(1, Float(c.y) / 255 * 1.5))
                floats.append(min(1, Float(c.z) / 255 * 1.5)); floats.append(1)
            }
            let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
            sources.append(SCNGeometrySource(data: data, semantic: .color, vectorCount: cols.count, usesFloatComponents: true,
                                             componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16))
        }
        var elements: [SCNGeometryElement] = []
        var materials: [SCNMaterial] = []
        for part in m.parts {
            elements.append(SCNGeometryElement(indices: part.indices, primitiveType: .triangles))
            let mat = part.material < m.materials.count ? m.materials[part.material] : ModelMesh.Material(texture: nil, color: SIMD4(255, 255, 255, 255))
            materials.append(material(mat, txd: txd, prelit: prelit))
        }
        let g = SCNGeometry(sources: sources, elements: elements)
        g.materials = materials
        return g
    }

    private static let cutout = """
    #pragma body
    if (_output.color.a < 0.35) { discard_fragment(); }
    """

    func material(_ m: ModelMesh.Material, txd: String, prelit: Bool) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = prelit ? .constant : .lambert
        mat.isDoubleSided = true
        let tint = UIColor(red: CGFloat(m.color.x) / 255, green: CGFloat(m.color.y) / 255, blue: CGFloat(m.color.z) / 255, alpha: 1)
        if let name = m.texture, let tex = texture(name, txd: txd) {
            mat.diffuse.contents = tex.contents
            mat.diffuse.wrapS = .repeat
            mat.diffuse.wrapT = .repeat
            mat.diffuse.mipFilter = .linear
            mat.multiply.contents = tint
            if tex.alpha {
                mat.shaderModifiers = [.fragment: Self.cutout]
            }
        } else {
            mat.diffuse.contents = tint
        }
        return mat
    }

    private struct Tex { let contents: Any; let alpha: Bool }

    private func texture(_ name: String, txd: String) -> Tex? {
        guard let key = world.tex.resolve(name, txd: txd) else { return nil }
        if let t = texCache[key] as? Tex { return t }
        guard let img = world.tex.load(key), let tex = makeTexture(img) else { return nil }
        let t = Tex(contents: tex, alpha: img.hasAlpha)
        texCache[key] = t
        return t
    }

    private func makeTexture(_ t: TexImage) -> MTLTexture? {
        guard let device else { return nil }
        var direct: MTLPixelFormat?
        if t.format == .rgb565 { direct = .b5g6r5Unorm }
        if t.format == .rgba8 { direct = .rgba8Unorm }
        if #available(iOS 16.4, *), useBC {
            if t.format == .dxt1 { direct = .bc1_rgba }
            if t.format == .dxt5 { direct = .bc3_rgba }
        }
        if let fmt = direct {
            // semua mip langsung ke GPU
            var levels = t.mipCount
            // RGB565 dan BC butuh ukuran minimal tertentu di mip kecil; berhenti sebelum 4x4 untuk BC
            if fmt != .b5g6r5Unorm && fmt != .rgba8Unorm {
                var l = 0
                while l < levels && min(t.mipSize(l).w, t.mipSize(l).h) >= 4 { l += 1 }
                levels = max(1, l)
            }
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: t.width, height: t.height, mipmapped: levels > 1)
            d.mipmapLevelCount = levels
            d.usage = .shaderRead
            d.storageMode = .shared
            guard let tex = device.makeTexture(descriptor: d) else { return nil }
            var off = 0
            t.data.withUnsafeBytes { raw in
                for l in 0..<levels {
                    let m = t.mipSize(l)
                    guard off + m.bytes <= raw.count, let base = raw.baseAddress else { break }
                    tex.replace(region: MTLRegionMake2D(0, 0, m.w, m.h), mipmapLevel: l, withBytes: base + off, bytesPerRow: m.rowBytes)
                    off += m.bytes
                }
            }
            return tex
        }
        // GPU tanpa BC: buka di CPU (lewati mip terbesar untuk tekstur besar), lalu buat mip di GPU
        var level = 0
        while level + 1 < t.mipCount && max(t.mipSize(level).w, t.mipSize(level).h) > 256 { level += 1 }
        let img = TexDecode.rgba(t, level: level)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: img.w, height: img.h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        img.pixels.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                tex.replace(region: MTLRegionMake2D(0, 0, img.w, img.h), mipmapLevel: 0, withBytes: base, bytesPerRow: img.w * 4)
            }
        }
        if tex.mipmapLevelCount > 1, let cb = commandQueue?.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: tex)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        return tex
    }
}
