import Foundation

// Membaca SELURUH kota asli (semua model, tekstur, tabrakan, skin, animasi) dengan pembaca yang sama dengan aplikasi.
// Dijalankan di Linux oleh tools/uji/tes-kota.sh. Satu model rusak di pojok kota akan ketahuan di sini,
// bukan saat pemain lewat di situ.

@main
struct KotaTes {
    static var gagal = 0
    static func cek(_ nama: String, _ benar: Bool, _ ket: String = "") {
        print((benar ? "  ok     " : "  GAGAL  ") + nama + (ket.isEmpty ? "" : ": " + ket))
        if !benar { gagal += 1 }
    }
    static func contoh(_ s: [String]) -> String { s.isEmpty ? "" : " contoh " + s.prefix(12).joined(separator: ", ") }

    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let akar = CommandLine.arguments[1]
        func url(_ p: String) -> URL { URL(fileURLWithPath: akar + "/" + p) }
        func isi(_ p: String) -> Data? { try? Data(contentsOf: url(p)) }

        print("peta")
        let daftar = WorldIndex.mapList(isi("data/gta.dat") ?? Data())
        cek("daftar peta", daftar.count >= 100, "\(daftar.count) berkas")
        guard let img = ImgArchive(["texdb/gta3.img", "texdb/gta_int.img", "texdb/samp.img", "texdb/SAMPCOL.img"].map(url)) else {
            cek("arsip IMG", false); exit(1)
        }
        cek("arsip IMG", img.files.count == 4, "\(img.items.count) isi")
        let idx = WorldIndex.susun(daftar, img: img, isi: isi)
        cek("model", idx.models.count > 14000, "\(idx.models.count)")
        cek("letak gedung", idx.instances.count > 40000, "\(idx.instances.count) di \(idx.cells.count) sel")
        let tanpaModel = Set(idx.instances.map(\.model)).filter { idx.models[$0] == nil }
        cek("letak tanpa model", tanpaModel.count < 20, "\(tanpaModel.count)" + contoh(tanpaModel.sorted().map(String.init)))
        let lodSalah = idx.instances.filter { $0.lod >= 0 && idx.models[idx.instances[Int($0.lod)].model]?.isLOD != true }.count
        let lodAda = idx.instances.filter { $0.lod >= 0 }.count
        cek("sambungan LOD", lodAda > 5000 && lodSalah * 50 < lodAda, "\(lodAda), \(lodSalah) tidak menunjuk model LOD")

        print("tekstur dan model")
        func db(_ n: String) -> TexDB? {
            guard let toc = isi("texdb/\(n)/\(n).dxt.toc"), let txt = isi("texdb/\(n)/\(n).txt") else { return nil }
            return TexDB(txt: txt, toc: toc, dat: url("texdb/\(n)/\(n).dxt.dat"))
        }
        let dbs = ["gta3", "gta_int", "samp"].compactMap(db)
        cek("database tekstur", dbs.count == 3)
        let tex = TexSet(dbs)
        var dipakai = Set<Int32>()
        for i in idx.instances where idx.models[i.model] != nil { dipakai.insert(i.model) }
        var tanpaDff: [String] = [], kosong: [String] = [], aneh: [String] = [], tanpaTekstur: [String] = []
        var kunci = Set<String>(), materi = 0, titik = 0
        func periksa(_ nama: String, _ m: ModelMesh, txd: String) {
            titik += m.positions.count
            let n = m.positions.count
            if m.positions.contains(where: { !$0.x.isFinite || abs($0.x) > 4000 || abs($0.y) > 4000 || abs($0.z) > 4000 }) { aneh.append(nama) }
            if let u = m.uvs, u.count != n { aneh.append(nama + " uv") }
            if let c = m.colors, c.count != n { aneh.append(nama + " warna") }
            for p in m.parts {
                guard p.material < m.materials.count, let t = m.materials[p.material].texture, !t.isEmpty else { continue }
                materi += 1
                if let k = tex.resolve(t, txd: txd) { kunci.insert(k) } else { tanpaTekstur.append(nama + ":" + t) }
            }
        }
        for id in dipakai.sorted() {
            let m = idx.models[id]!
            guard let d = img.read(m.name + ".dff") else { tanpaDff.append(m.name); continue }
            let mesh = DFFReader.read(d)
            if mesh.isEmpty { kosong.append(m.name); continue }
            for x in mesh { periksa(m.name, x, txd: m.txd) }
        }
        cek("model yang dipakai", dipakai.count > 9000, "\(dipakai.count), \(titik) titik")
        cek("model tanpa DFF", tanpaDff.count * 50 < dipakai.count, "\(tanpaDff.count)" + contoh(tanpaDff))
        cek("model tidak terbaca", kosong.count * 100 < dipakai.count, "\(kosong.count)" + contoh(kosong))
        cek("bentuk model wajar", aneh.count < 10, "\(aneh.count) aneh" + contoh(aneh))
        cek("tekstur ketemu", tanpaTekstur.count * 20 < materi, "\(materi - tanpaTekstur.count) dari \(materi)" + contoh(tanpaTekstur))
        // objek SA-MP dan interior yang tidak ada di peta tetapi bisa dipasang server
        var rusak: [String] = []
        for (n, _) in img.items where n.hasSuffix(".dff") {
            if let d = img.read(n), DFFReader.read(d).isEmpty { rusak.append(n) }
        }
        cek("semua DFF di arsip terbaca", rusak.count * 50 < img.items.count, "\(rusak.count) kosong" + contoh(rusak.sorted()))
        var texGagal: [String] = [], texBeda = 0
        for k in kunci.sorted() {
            guard let t = tex.load(k) else { texGagal.append(k); continue }
            var perlu = 0
            for l in 0..<t.mipCount { perlu += t.mipSize(l).bytes }
            if t.data.count != perlu { texBeda += 1 }
            let r = TexDecode.rgba(t, level: min(2, t.mipCount - 1))
            if r.pixels.count != r.w * r.h * 4 { texBeda += 1 }
        }
        cek("tekstur terbuka", texGagal.count * 100 < kunci.count && texBeda == 0, "\(kunci.count - texGagal.count) dari \(kunci.count)" + contoh(texGagal))

        print("tabrakan")
        let cols = ColLibrary(img: img)
        cek("pustaka tabrakan", cols.count > 8000, "\(cols.count)")
        var tanpaCol: [String] = []
        for id in dipakai where !idx.models[id]!.isLOD { if cols.load(idx.models[id]!.name) == nil { tanpaCol.append(idx.models[id]!.name) } }
        cek("model tanpa tabrakan", tanpaCol.count * 5 < dipakai.count, "\(tanpaCol.count)" + contoh(tanpaCol.sorted()))
        let dunia = WorldData(index: idx, img: img, tex: tex, cols: cols)
        // tinggi tanah yang sudah dikenal di GTA SA
        let titikUji: [(String, Float, Float, Float, Float)] = [
            ("Grove Street", 2495.3, -1687.2, 12.5, 14), ("Balai kota LS", 1481, -1750, 13, 16), ("Unity Station", 1757, -1896, 12, 14.5),
            ("Doherty SF", -2026, 170, 27, 30), ("The Strip LV", 2027, 1343, 9, 12), ("Mount Chiliad", -2321, -1636, 480, 486),
        ]
        let q = DispatchQueue(label: "tes")
        for (nama, x, y, bawah, atas) in titikUji {
            let c = WorldCollision(world: dunia, cols: cols)
            c.update(center: SIMD2(x, y), area: 0, queue: q)
            q.sync {}
            let batas = Date().addingTimeInterval(20)
            while !c.ready(SIMD2(x, y)), Date() < batas { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            let z = c.ground(x, y, maxZ: atas + 1)
            cek("tanah " + nama, z.map { $0 >= bawah && $0 <= atas } ?? false, z.map { String(format: "%.2f", $0) } ?? "tidak ada")
        }

        print("karakter")
        var kat = PedCatalog()
        for p in ["data/peds.ide", "SAMP/peds.ide"] { if let d = isi(p) { kat.add(String(decoding: d, as: UTF8.self)) } }
        cek("daftar skin", kat.skins.count > 280, "\(kat.skins.count)")
        guard let anim = isi("anim/ped.ifp").flatMap({ AnimLibrary($0) }) else { cek("animasi", false); exit(1) }
        var skinGagal: [String] = [], skinTekstur: [String] = [], gerak = Set<String>(), tinggiAneh: [String] = []
        for (id, e) in kat.skins.sorted(by: { $0.key < $1.key }) {
            guard let d = img.read(e.model + ".dff"), let m = PedReader.read(d) else { skinGagal.append("\(id) \(e.model)"); continue }
            for p in m.mesh.parts {
                guard p.material < m.mesh.materials.count, let t = m.mesh.materials[p.material].texture else { continue }
                if tex.resolve(t, txd: e.txd) == nil { skinTekstur.append("\(id) \(t)") }
            }
            let mv = PedMoveSet.forGroup(e.animGroup)
            gerak.formUnion([mv.idle, mv.walk, mv.run, mv.sprint])
            // berdiri diam: titik mesh lewat tulang harus membentuk orang setinggi 1,4 sampai 2,5 m
            var pose = m.frames
            if let diam = anim.anim(mv.idle) {
                for (i, f) in pose.enumerated() where f.boneId >= 0 {
                    guard let tr = diam.tracks[f.boneId] else { continue }
                    let (r, t) = diam.sample(tr, 0)
                    pose[i].rot = r
                    if f.boneId == 0, let t { pose[i].pos.z = t.z }
                }
            }
            let dunia = PedReader.bindWorld(pose)
            var lo = Float.infinity, hi = -Float.infinity
            for (i, p) in m.mesh.positions.enumerated() {
                var z: Float = 0
                for j in 0..<4 where m.weights[i][j] > 0 {
                    let b = Int(m.bones[i][j])
                    z += m.weights[i][j] * (dunia[m.nodeFrames[b]] * m.inverseBind[b] * SIMD4(p, 1)).z
                }
                lo = min(lo, z); hi = max(hi, z)
            }
            if !(hi - lo > 1.4 && hi - lo < 2.5) { tinggiAneh.append(String(format: "%d %.2f", id, hi - lo)) }
        }
        cek("skin terbaca", skinGagal.count < 10, "\(kat.skins.count - skinGagal.count)" + contoh(skinGagal))
        cek("tekstur skin", skinTekstur.count < 10, "\(skinTekstur.count) tidak ada" + contoh(skinTekstur))
        cek("tinggi skin saat diam", tinggiAneh.count < 10, "\(tinggiAneh.count) aneh" + contoh(tinggiAneh))
        gerak.formUnion(["fall_fall", "car_sit", "car_sitp"])
        let tanpaAnim = gerak.filter { !anim.has($0) }.sorted()
        cek("animasi gerak", tanpaAnim.isEmpty, "\(gerak.count - tanpaAnim.count) dari \(gerak.count)" + contoh(tanpaAnim))
        for n in ["idle_stance", "walk_civi", "run_civi"] {
            let a = anim.anim(n)
            cek("animasi " + n, (a?.tracks.count ?? 0) > 15 && (a?.duration ?? 0) > 0.2, "\(a?.tracks.count ?? 0) tulang, laju \(a?.speed ?? 0)")
        }

        print("radar")
        let px = isi("SAMP/samaps.txd").flatMap { try? MapDecode.samapsRGBA($0) }
        cek("gambar peta", px?.count == MapDecode.sisiPeta * MapDecode.sisiPeta * 4)
        if let px {
            // pojok kiri bawah laut (biru), tengah Los Santos bukan laut
            func warna(_ x: Float, _ y: Float) -> [UInt8] {
                let i = (Int((3000 - y) / 6000 * 1024) * 1024 + Int((x + 3000) / 6000 * 1024)) * 4
                return Array(px[i..<(i + 3)])
            }
            let laut = warna(-2900, -2900), kota = warna(1480, -1750)
            cek("laut dan kota berbeda", laut != kota, "laut \(laut), kota \(kota)")
        }
        let gxt = MapDecode.gxt(isi("Text/american.gxt") ?? Data())
        let daerah = MapDecode.zones(isi("data/info.zon") ?? Data(), gxt)
        cek("nama daerah", daerah.contains { $0.name == "Ganton" }, "\(daerah.count)")

        print(gagal == 0 ? "tes kota: semua lolos" : "tes kota: \(gagal) gagal")
        exit(gagal == 0 ? 0 : 1)
    }
}
