import SwiftUI

/// HP dalam game khusus City Lights Roleplay, menggantikan gambar HP textdraw server. Tombolnya menekan
/// textdraw server yang sama (`HpServer`) dan dialog server tampil sebagai halaman di dalam HP, jadi semua
/// fungsi tetap milik server. Tambahan di sisi HP: chat per nama (`KotakPesan`) dan kontak sendiri.
///
/// Kalau susunan HP server tidak dikenali, HP server dibiarkan tampil apa adanya. Pemain juga bisa pindah
/// ke HP server kapan saja dari ikon "HP server".
@MainActor
final class HpModel: ObservableObject {
    enum Hal: Equatable {
        case utama, pesan, kontak, telepon, panggilan, sosial
        case chat(String), orang(String), tambah(String), lokasi(String)
        /// Halaman textdraw server; `nama` = label aplikasinya.
        case server(nama: String, judul: String)
        case dialog(DialogState)
        case tunggu(String)
    }

    struct Halaman: Identifiable, Equatable {
        let id = UUID()
        var hal: Hal
    }

    /// Kabar kecil di atas layar.
    struct Banner: Identifiable, Equatable {
        enum Aksi: Equatable { case tutup, telepon, chat(String) }
        let id = UUID()
        var nama: String, kunci: String, judul: String, teks: String
        var aksi: Aksi = .tutup
    }

    /// Warga yang menunggu petugas; `id` = ID pemainnya untuk /accept.
    struct Permintaan: Identifiable, Equatable {
        var id: Int
        var nama: String, perihal: String
        var waktu: Date
    }

    static let layanan: [(nama: String, no: String)] = [
        ("Polisi", "02"), ("Ambulans", "03"), ("Taksi / Ojek", "555"), ("Mekanik", "090"), ("Workshop", "080"), ("Pedagang makanan", "444"),
    ]

    /// Tumpukan halaman, yang terakhir sedang tampil. Kosong = HP tertutup.
    @Published private(set) var tumpuk: [Halaman] = []
    /// HP dimatikan di server (/togphone). Hanya diubah oleh jawaban server.
    @Published private(set) var mati = false
    @Published private(set) var tel: PanggilanHp?
    /// Panggilan yang baru berakhir, masih ditampilkan sebentar.
    @Published private(set) var telSelesai: PanggilanHp?
    @Published private(set) var banner: Banner?
    /// Terbaru dulu.
    @Published private(set) var permintaan: [Permintaan] = []
    @Published private(set) var minta: Permintaan?
    /// Keterangan pendek ("Lokasi dikirim ke ...").
    @Published private(set) var info: String?
    /// Isi halaman server yang sedang dibuka.
    @Published private(set) var isiServer: [HpServer.Baris] = []
    /// Nomor yang sedang diketik di aplikasi Telepon.
    @Published var nomor = ""

    private(set) var kotak: KotakPesan?
    private(set) var namaku = ""
    /// Textdraw server yang sudah diganti HP kita.
    private(set) var sembunyi: Set<Int> = []
    /// Dipanggil saat HP terbuka / tertutup atau `sembunyi` berubah.
    var saatLayar: (() -> Void)?

    private weak var sesi: SampSession?
    private var bingkai: HpServer.Bingkai?
    /// HP server sedang terbuka.
    private(set) var serverBuka = false
    /// Pemain memilih memakai tampilan HP server (sampai HP ditutup).
    private var pakaiServer = false
    /// Jawaban otomatis untuk dialog server berikutnya.
    private var jawab: (kata: String, isi: String, batas: Date)?
    private var dayaDikirim = Date.distantPast
    private var kabarTerakhir = Date.distantPast
    private var wargaDiterima = ""
    private var jadwal: [String: Task<Void, Never>] = [:]

    var terbuka: Bool { !tumpuk.isEmpty }
    var hal: Hal { tumpuk.last?.hal ?? .utama }
    /// Server CLRP dan tidak dimatikan di Pengaturan.
    var aktif: Bool { kotak != nil && UserDefaults.standard.object(forKey: "hp_clrp") as? Bool ?? true }

    // MARK: mulai & selesai

    /// Sambungan baru. Di server selain CLRP, HP ini tidak dipakai (format SMS dan teleponnya khusus CLRP).
    func mulai(_ s: SampSession, server: ServerEntry, nick: String) {
        bersihkan()
        sesi = s
        namaku = nick
        guard server.key == ServerEntry.cityLights.key else { kotak = nil; return }
        let aman = nick.replacingOccurrences(of: "[^A-Za-z0-9_]", with: "_", options: .regularExpression)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let k = KotakPesan(dir?.appendingPathComponent("hp_clrp", isDirectory: true).appendingPathComponent(aman + ".json"))
        k.saatBerubah = { [weak self] in self?.objectWillChange.send() }
        kotak = k
    }

    /// Sambungan putus, pindah server, atau HP dimatikan di Pengaturan.
    func bersihkan() {
        for t in jadwal.values { t.cancel() }
        jadwal = [:]
        serverBuka = false; pakaiServer = false; bingkai = nil; jawab = nil
        tel = nil; telSelesai = nil; mati = false
        permintaan = []; minta = nil; wargaDiterima = ""
        banner = nil; info = nil; isiServer = []
        idHp = []; idIntip = []; idPra = []; intipTampil = false
        tumpuk = []
        perbarui()
    }

    private func nanti(_ kunci: String, _ detik: Double, _ kerja: @escaping @MainActor () -> Void) {
        jadwal[kunci]?.cancel()
        jadwal[kunci] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(detik * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.jadwal[kunci] = nil
            kerja()
        }
    }

    private func batal(_ kunci: String) { jadwal.removeValue(forKey: kunci)?.cancel() }

    /// Dipanggil sesi tiap detik.
    func detak() {
        let kini = Date()
        kotak?.kedaluwarsa(kini)
        if let t = tel, t.kedaluwarsa(kini) { akhiri(t.warga ? "Server tidak membuka telepon untuk panggilan ini" : "Tidak ada jawaban") }
        if permintaan.contains(where: { kini.timeIntervalSince($0.waktu) > 300 }) { permintaan.removeAll { kini.timeIntervalSince($0.waktu) > 300 } }
    }

    func kabarkan(_ t: String) {
        info = t
        nanti("info", 3) { [weak self] in self?.info = nil }
    }

    // MARK: HP server

    /// Satu textdraw untuk dibaca: teks bersih, titik tengah, dan ukurannya di kanvas 640x448.
    private static func info(_ t: TextDrawItem) -> HpServer.T {
        let x = CGFloat(t.x), y = CGFloat(t.y), tx = CGFloat(t.textX), ty = CGFloat(t.textY)
        if t.style >= 4 {
            return HpServer.T(id: t.id, teks: "", cx: x + tx / 2, cy: y + ty / 2, w: abs(tx), h: abs(ty), tekan: t.selectable)
        }
        let teks = t.text.replacingOccurrences(of: "~[^~]*~", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        // bit perataan SA-MP: 4 kanan, 8 tengah, selain itu kiri
        let kanan = t.flags & 4 != 0, tengah = !kanan && t.flags & 8 != 0
        var lebar = CGFloat(teks.count) * CGFloat(t.letterX) * 18
        if tengah, ty > 0 { lebar = ty } else if !kanan, !tengah, tx > x { lebar = tx - x }
        let tinggi = max(CGFloat(t.letterY) * 9, 4)
        let cx = tengah ? x : (kanan ? x - lebar / 2 : x + lebar / 2)
        return HpServer.T(id: t.id, teks: teks, cx: cx, cy: y + tinggi / 2, w: lebar, h: tinggi, tekan: t.selectable)
    }

    private func semua() -> [HpServer.T] { (sesi?.textDraws ?? [:]).values.sorted { $0.id < $1.id }.map(Self.info) }

    /// Textdraw muncul / hilang, atau (`teks`) hanya tulisannya yang berganti. Diperiksa 45 ms kemudian,
    /// supaya puluhan perubahan yang datang bersamaan dibaca sekali saja.
    func tdBerubah(teks: Bool = false) {
        guard aktif, !teks || terbuka, jadwal["periksa"] == nil else { return }
        nanti("periksa", 0.045) { [weak self] in self?.periksaServer() }
    }

    private func periksaServer() {
        let t = semua()
        if let utama = HpServer.layarUtama(t) {
            bingkai = utama
            batal("kosong")
            if !serverBuka {
                serverBuka = true
                pakaiServer = false
                if !terbuka { bukaHp(.utama) }
            }
        } else if serverBuka, jadwal["kosong"] == nil, sisa(t) < 4 {
            // halaman lain masih di dalam bingkai HP; kalau hampir kosong, HP server sudah ditutup
            nanti("kosong", 0.5) { [weak self] in self?.tutupKalauKosong() }
        }
        samarkan(t)
        periksaIntip(serverBuka ? [] : HpServer.intip(t))
        if case .server = hal { segarkanServer(t) }
    }

    /// Jumlah textdraw yang masih ada di dalam bingkai HP.
    private func sisa(_ t: [HpServer.T]) -> Int { bingkai.map { b in t.filter(b.memuat).count } ?? 0 }

    private func tutupKalauKosong() {
        let t = semua()
        guard serverBuka, HpServer.layarUtama(t) == nil, sisa(t) < 4 else { return }
        serverBuka = false
        pakaiServer = false
        samarkan(t)
        tdBerubah()   // sisa HP server bisa jadi notifikasi kecil
        // chat yang sedang ditulis dan telepon tidak ikut tertutup
        let tahan = tumpuk.contains { h in
            switch h.hal { case .chat, .dialog, .panggilan: return true; default: return false }
        }
        if terbuka && !mati && !tahan { tumpuk = []; perbarui() }
    }

    // MARK: menyembunyikan gambar HP server

    private var idHp: Set<Int> = []
    private var idIntip: Set<Int> = []
    /// Baru muncul di tempat HP server biasa tampil: ditahan sebentar supaya HP server tidak berkedip.
    private var idPra: Set<Int> = []
    private var intipTampil = false

    /// Letak textdraw HP server yang pernah disembunyikan ("id,x,y"), diingat antar sesi. Isi awalnya layar
    /// utama HP CLRP dari log Android 23-12-2026, supaya pembukaan pertama pun tidak berkedip.
    private lazy var pra: Set<String> = Set((UserDefaults.standard.string(forKey: "hp_clrp_td") ?? Self.praAwal).components(separatedBy: ";"))
    private static let praAwal = "62,372,183;63,445,183;64,372,357;65,445,357;66,425,184;67,380,202;68,472,202;69,425,378;"
        + "70,370,180;71,447,360;72,370,360;73,447,180;74,426,379;75,381,198;76,471,198;77,426,187;78,380,193;105,408,187;"
        + "106,439,177;107,425,379;108,389,230;109,417,230;110,445,230;111,389,265;112,417,265;113,445,265;114,389,300;"
        + "115,417,300;116,445,300;117,389,335;118,460,187;124,426,200;125,479,215;126,398,246;127,426,246;128,454,246;"
        + "129,398,280;130,426,280;131,454,280;132,398,315;133,426,315;134,454,315;135,398,350"

    private static func letak(_ t: TextDrawItem) -> String { "\(t.id),\(Int(t.x.rounded(.down))),\(Int(t.y.rounded(.down)))" }

    /// Textdraw baru dari server.
    func tdMuncul(_ t: TextDrawItem) {
        guard aktif else { return }
        if !pakaiServer, !sembunyi.contains(t.id), pra.contains(Self.letak(t)) {
            idPra.insert(t.id)
            perbaruiSembunyi()
            nanti("pra", 0.7) { [weak self] in self?.idPra = []; self?.perbaruiSembunyi() }
        }
        tdBerubah()
    }

    private func ingatPra(_ ids: Set<Int>) {
        let baru = ids.compactMap { sesi?.textDraws[$0] }.map(Self.letak).filter { !pra.contains($0) }
        guard !baru.isEmpty else { return }
        if pra.count + baru.count > 600 { pra = [] }
        pra.formUnion(baru)
        UserDefaults.standard.set(pra.joined(separator: ";"), forKey: "hp_clrp_td")
    }

    private func samarkan(_ t: [HpServer.T]) {
        if serverBuka, !pakaiServer, let b = bingkai { idHp = Set(t.filter(b.memuat).map(\.id)) } else { idHp = [] }
        if pakaiServer { idPra = [] }
        ingatPra(idHp)
        perbaruiSembunyi()
    }

    private func perbaruiSembunyi() {
        let s = idHp.union(idIntip).union(idPra)
        guard s != sembunyi else { return }
        sembunyi = s
        saatLayar?()
    }

    /// HP kecil dari server di bawah layar: disembunyikan, isinya tampil sebagai kabar HP kita.
    private func periksaIntip(_ l: [HpServer.T]) {
        idIntip = Set(l.map(\.id))
        ingatPra(idIntip)
        perbaruiSembunyi()
        let baru = !l.isEmpty && !intipTampil
        intipTampil = !l.isEmpty
        // SMS dan telepon sudah dikabarkan dari baris chat-nya; selain itu tampilkan tulisan dari server
        guard baru else { return }
        nanti("intip", 0.7) { [weak self] in
            guard let self, Date().timeIntervalSince(self.kabarTerakhir) > 3, !self.terbuka else { return }
            let teks = HpServer.intip(self.semua()).filter { $0.teks.contains { $0.isLetter || $0.isNumber } }.sorted { $0.cy < $1.cy }.map(\.teks)
            guard let judul = teks.first else { return }
            self.tampil(Banner(nama: "HP", kunci: "server", judul: judul.trimmingCharacters(in: CharacterSet(charactersIn: ": ")),
                               teks: teks.dropFirst().joined(separator: " ")))
        }
    }

    // MARK: menekan tombol HP server

    private func ketuk(_ id: Int) { sesi?.clickTextDraw(id) }

    /// Tekan aplikasi `nama` di HP server. false = HP server tidak terbuka.
    private func tekan(_ nama: String) -> Bool {
        guard serverBuka, let b = bingkai else {
            kabarkan("Buka HP dari game dulu untuk memakai aplikasi ini")
            return false
        }
        let t = semua()
        if HpServer.layarUtama(t) == nil {
            if let r = HpServer.beranda(t, b) { ketuk(r) }   // kembali ke layar utama dulu
        } else if let id = HpServer.tombol(t, b, nama) {
            ketuk(id)
            return true
        }
        nanti("tekan", 0.7) { [weak self] in
            guard let self, let b = self.bingkai else { return }
            if let id = HpServer.tombol(self.semua(), b, nama) { self.ketuk(id) } else {
                self.kabarkan("Tombol \(nama) tidak ditemukan, pakai HP server")
                self.keServer()
            }
        }
        return true
    }

    /// Buka aplikasi server. `halamanServer` = isinya textdraw; selain itu server membuka dialog.
    func aplikasi(_ label: String, _ judul: String, halamanServer: Bool = false) {
        guard tekan(label) else { return }
        dorong(halamanServer ? .server(nama: label, judul: judul) : .tunggu(judul))
        guard !halamanServer, let ini = tumpuk.last?.id else { return }
        nanti("tunggu", 2.5) { [weak self] in
            // server tidak membuka dialog: tampilkan saja isi HP server yang ada
            guard let self, self.tumpuk.last?.id == ini else { return }
            self.tumpuk[self.tumpuk.count - 1].hal = .server(nama: label, judul: judul)
            self.segarkanServer(self.semua())
        }
    }

    private func segarkanServer(_ t: [HpServer.T]) {
        var l: [HpServer.Baris] = []
        if let b = bingkai, HpServer.layarUtama(t) == nil { l = HpServer.halaman(t, b) }
        if case .server("KONTAK", _) = hal, let k = kotak {
            for r in l { if let o = HpServer.kontak(r.teks), !k.tersimpan(o.no) { k.simpanKontak(o.no, o.nama) } }
        }
        if l != isiServer { isiServer = l }
    }

    func ketukServer(_ id: Int) { ketuk(id) }

    /// Pakai tampilan HP dari server sampai HP ditutup.
    func keServer() {
        guard serverBuka else { kabarkan("HP server sedang tertutup"); return }
        pakaiServer = true
        tumpuk = []
        perbarui()
        samarkan(semua())
    }

    // MARK: dialog server

    /// true = ditampilkan di dalam HP (dialog biasa tidak perlu muncul).
    func terimaDialog(_ d: DialogState) -> Bool {
        guard aktif else { return false }
        if let j = jawab {
            jawab = nil
            let isi = SampText.stripColors(d.title + " " + d.body)
            if Date() < j.batas, d.style == 1, isi.range(of: j.kata, options: .caseInsensitive) != nil {
                sesi?.bridge.dialogResponse(d.id, button1: true, listItem: -1, text: j.isi)
                return true
            }
        }
        guard terbuka, !mati, d.style != 3 else { return false }
        // halaman tunggu / dialog sebelumnya diganti
        switch hal {
        case .tunggu, .dialog: tumpuk.removeLast()
        default: break
        }
        dorong(.dialog(d))
        return true
    }

    /// Server menutup dialognya sendiri.
    func dialogDitutup() { if case .dialog = hal { mundur() } }

    func balas(_ d: DialogState, _ tombol1: Bool, baris: Int = -1, teks: String = "") {
        sesi?.bridge.dialogResponse(d.id, button1: tombol1, listItem: baris, text: teks)
        if case .dialog(let x) = hal, x == d { mundur() }
    }

    // MARK: daya

    func tekanDaya() {
        guard Date().timeIntervalSince(dayaDikirim) > 1.5 else { return }
        dayaDikirim = Date()
        sesi?.bridge.sendChat(TeleponFormat.daya)
        nanti("daya", 4) { [weak self] in self?.kabarkan("Server tidak menjawab \(TeleponFormat.daya). Coba lagi sebentar") }
    }

    private func setMati(_ ya: Bool) {
        batal("daya")
        guard mati != ya else { return }
        mati = ya
        if ya {
            if tel != nil { akhiri("Panggilan berakhir") }
            telSelesai = nil
            if case .dialog(let d) = hal { sesi?.bridge.dialogResponse(d.id, button1: false, listItem: -1, text: "") }
            if terbuka { tumpuk = [Halaman(hal: .utama)]; perbarui() }
        }
        if !terbuka { kabarkan(ya ? "HP dimatikan" : "HP dinyalakan") }
    }

    // MARK: buka, tutup, pindah halaman

    private func bukaHp(_ awal: Hal) {
        banner = nil
        tumpuk = [Halaman(hal: .utama)]
        if awal != .utama { tumpuk.append(Halaman(hal: awal)) }
        sesi?.refreshScores()   // daftar pemain untuk kirim lokasi
        perbarui()
    }

    /// Buka halaman di atas yang sekarang (membuka HP kalau tertutup).
    func dorong(_ h: Hal) {
        guard terbuka else { bukaHp(h); return }
        tumpuk.append(Halaman(hal: h))
        perbarui()
    }

    func mundur() {
        if tumpuk.count > 1 { tumpuk.removeLast() }
        perbarui()
    }

    /// Tombol kembali di halaman: dialog dijawab batal, selain itu mundur satu halaman.
    func kembali() {
        if case .dialog(let d) = hal { balas(d, false); return }
        mundur()
    }

    /// Garis beranda: ke layar utama; dari layar utama = tutup HP.
    func keUtama() {
        if case .dialog(let d) = hal { sesi?.bridge.dialogResponse(d.id, button1: false, listItem: -1, text: "") }
        if mati || tumpuk.count <= 1 { tutup(); return }
        tumpuk.removeSubrange(1...)
        perbarui()
        if serverBuka, let b = bingkai {
            let t = semua()
            if HpServer.layarUtama(t) == nil, let r = HpServer.beranda(t, b) { ketuk(r) }
        }
    }

    /// Tutup HP kita dan HP server.
    func tutup() {
        if tumpuk.count > 1, case .dialog(let d) = hal { sesi?.bridge.dialogResponse(d.id, button1: false, listItem: -1, text: "") }
        tumpuk = []
        perbarui()
        guard serverBuka, let b = bingkai else { return }
        sesi?.cancelTextDrawSelect()
        // server yang tidak menutup HP lewat batal: tekan tombol berandanya
        nanti("beranda", 0.9) { [weak self] in
            guard let self, self.serverBuka, !self.terbuka, !self.pakaiServer else { return }
            let t = self.semua()
            if HpServer.layarUtama(t) != nil, let r = HpServer.beranda(t, b) { self.ketuk(r) }
        }
    }

    private func perbarui() {
        if case .chat(let no) = hal, terbuka { kotak?.terbuka = no } else { kotak?.terbuka = nil }
        if tel != nil { minta = nil }   // tetap ada di aplikasi Telepon
        saatLayar?()
    }

    // MARK: kabar

    private func tampil(_ b: Banner) {
        guard minta == nil || b.aksi == .telepon else { return }
        banner = b
        nanti("banner", 6) { [weak self] in self?.banner = nil }
    }

    func tekanBanner(_ b: Banner) {
        banner = nil
        switch b.aksi {
        case .tutup: break
        case .telepon: if hal != .telepon || !terbuka { dorong(.telepon) }
        case .chat(let no): bukaChat(no)
        }
    }

    func bukaChat(_ no: String) { if terbuka { dorong(.chat(no)) } else { bukaHp(.chat(no)) } }

    // MARK: SMS & baris chat server

    /// Semua baris chat dari server, tanpa kode warna.
    func barisChat(_ polos: String) {
        guard let k = kotak else { return }
        let kini = Date()
        if k.baris(polos, kini) {
            guard aktif else { return }
            kabarTerakhir = kini
            if let p = SmsFormat.baca(polos, kini), !p.keluar, !k.diblokir(p.no) { smsMasuk(p) }
        } else if aktif { barisTelepon(polos, kini) }
    }

    private func smsMasuk(_ p: Sms) {
        setMati(false)
        if terbuka, hal == .chat(p.no) { return }
        let nama = kotak?.nama(p.no) ?? p.no
        tampil(Banner(nama: nama, kunci: p.no, judul: nama, teks: p.teks, aksi: .chat(p.no)))
        Getar.ringan()
    }

    /// Kirim SMS dari halaman chat. false = pesannya kosong.
    @discardableResult
    func kirimSms(_ no: String, _ teks: String) -> Bool {
        guard let cmd = SmsFormat.perintah(no, teks) else { return false }
        kotak?.mengirim(no, teks, Date())
        sesi?.bridge.sendChat(cmd)
        return true
    }

    // MARK: lokasi

    /// Pemain online selain kita, urut nama.
    var pemain: [(id: Int, nama: String)] {
        let aku = PedLive.shared.myId
        return (sesi?.scores ?? []).filter { $0.id != aku }.map { (id: $0.id, nama: $0.name) }.sorted { $0.nama.lowercased() < $1.nama.lowercased() }
    }

    /// /shareloc memakai ID pemain, bukan nomor HP: nama kontak dicocokkan dengan daftar online.
    func pemilik(_ no: String) -> (id: Int, nama: String)? {
        guard let k = kotak else { return nil }
        let n = (k.namaServer(no).isEmpty ? k.nama(no) : k.namaServer(no)).replacingOccurrences(of: " ", with: "_").lowercased()
        return pemain.first { $0.nama.lowercased() == n }
    }

    func kirimLokasi(_ id: Int, _ nama: String) {
        sesi?.bridge.sendChat("/shareloc \(id)")
        kabarkan("Lokasi dikirim ke \(nama.replacingOccurrences(of: "_", with: " ")) (ID \(id))")
        mundur()
    }

    // MARK: telepon

    func namaTelp(_ t: PanggilanHp) -> String {
        if !t.layanan.isEmpty { return t.layanan }
        if !t.no.isEmpty, let n = kotak?.nama(t.no), n != t.no { return n }
        let n = t.nama.replacingOccurrences(of: "_", with: " ")
        return !n.isEmpty ? n : (t.no.isEmpty ? "Telepon" : t.no)
    }

    func statusTelp(_ t: PanggilanHp, _ kini: Date) -> String {
        switch t.tahap {
        case .berdering:
            if t.diangkat { return "Menyambungkan…" }
            if !t.layanan.isEmpty { return "Menunggu petugas…" }
            return t.masuk ? "Panggilan masuk" : "Memanggil…"
        case .tersambung: return t.lama(kini)
        case .selesai: return t.alasan
        }
    }

    /// Telepon lewat server: aplikasi CALL, lalu dialog "Nomor sambung" diisi otomatis.
    func telepon(_ no: String) {
        guard !no.isEmpty else { return }
        if tel != nil { kabarkan("Tutup telepon yang sedang berlangsung dulu"); bukaPanggilan(); return }
        jawab = ("sambung", no, Date().addingTimeInterval(5))
        guard tekan("CALL") else { jawab = nil; return }
        tel = PanggilanHp(no: no, nama: "", masuk: false, sejak: Date(), layanan: Self.layanan.first { $0.no == no }?.nama ?? "")
        dorong(.panggilan)
    }

    func bukaPanggilan() {
        guard tel != nil else { return }
        if terbuka {
            if hal == .panggilan { return }
            tumpuk.removeAll { $0.hal == .panggilan }
        }
        dorong(.panggilan)
    }

    func angkat() {
        guard let t = tel, t.tahap == .berdering, !t.diangkat else { return }
        tel?.diangkat = true
        sesi?.bridge.sendChat(TeleponFormat.jawab)
        bukaPanggilan()
    }

    /// Tolak / tutup dari sisi kita.
    func tutupTelepon() {
        guard tel != nil else { return }
        sesi?.bridge.sendChat(TeleponFormat.tutup)
        tel?.ditutupSendiri = true
        akhiri("Panggilan berakhir")
    }

    /// Bicara lewat ketikan: server meneruskan chat biasa ke lawan bicara dan mengirim balik baris [Telp].
    @discardableResult
    func ucapkan(_ teks: String) -> Bool {
        var t = teks.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        while t.hasPrefix("/") { t.removeFirst() }
        guard !t.isEmpty, tel != nil else { return false }
        sesi?.bridge.sendChat(String(t.prefix(TeleponFormat.maks)))
        return true
    }

    private func akhiri(_ sebab: String) {
        guard var t = tel else { return }
        let luput = t.luput
        t.selesai(sebab)
        let kini = Date()
        kotak?.catatPanggilan(t.no, nama: t.layanan.isEmpty ? t.nama : t.layanan, keluar: !t.masuk, teks: t.catatan(kini), luput: luput, kini)
        tel = nil
        let tampak = terbuka && hal == .panggilan
        if tampak {
            telSelesai = t
            nanti("selesai", 1.8) { [weak self] in self?.lepasPanggilan(t.kunci) }
        } else {
            tumpuk.removeAll { $0.hal == .panggilan }
        }
        perbarui()
        if luput {
            tampil(Banner(nama: namaTelp(t), kunci: t.no, judul: namaTelp(t), teks: "Panggilan tak terjawab", aksi: t.no.isEmpty ? .tutup : .chat(t.no)))
        } else if !tampak { kabarkan(sebab) }
    }

    private func lepasPanggilan(_ kunci: UUID) {
        guard telSelesai?.kunci == kunci else { return }
        telSelesai = nil
        guard tel == nil else { return }
        let atas = hal == .panggilan
        tumpuk.removeAll { $0.hal == .panggilan }
        if atas, tumpuk.count <= 1, !serverBuka { tumpuk = [] }
        perbarui()
    }

    // MARK: panggilan warga (kita petugasnya)

    private func hapusMinta(_ nama: String) {
        if minta?.nama == nama { minta = nil }
        permintaan.removeAll { $0.nama == nama }
    }

    func tundaMinta() { minta = nil }

    /// /accept dengan ID dari server.
    func terima(_ m: Permintaan) {
        if tel != nil { kabarkan("Tutup telepon yang sedang berlangsung dulu"); return }
        hapusMinta(m.nama)
        var t = PanggilanHp(no: "", nama: m.nama, masuk: true, sejak: Date(), warga: true)
        t.diangkat = true
        tel = t
        sesi?.bridge.sendChat(TeleponFormat.terima(m.id))
        bukaPanggilan()
    }

    // MARK: kabar telepon dari chat server

    private func barisTelepon(_ polos: String, _ kini: Date) {
        if let n = TeleponFormat.lokasi(polos) {
            kabarTerakhir = kini
            tampil(Banner(nama: n, kunci: n, judul: n.replacingOccurrences(of: "_", with: " "), teks: "Mengirim lokasinya kepadamu"))
            return
        }
        guard let k = TeleponFormat.baca(polos) else { return }
        switch k {
        case .daya(let nyala):
            // "Telepon terputus" di tengah panggilan yang bukan karena tombol daya kita: panggilannya yang putus
            if !nyala, tel != nil, kini.timeIntervalSince(dayaDikirim) > 5 { akhiri("Telepon terputus") } else { setMati(!nyala) }
        case .masuk(let no, let nama):
            setMati(false)   // telepon hanya masuk ke HP yang nyala
            kabarTerakhir = kini
            tel = PanggilanHp(no: no, nama: nama, masuk: true, sejak: kini)
            Getar.ringan()
            banner = nil
            // jangan memotong pesan yang sedang ditulis: tampil sebagai kotak kecil di atas
            if terbuka, !sedangMenulis { bukaPanggilan() } else { perbarui() }
        case .keluar(let no, let nama):
            setMati(false)
            kabarTerakhir = kini
            if let t = tel, !t.masuk, t.tahap == .berdering { tel?.nama = nama } else {
                tel = PanggilanHp(no: no, nama: nama, masuk: false, sejak: kini)   // dari HP server / perintah
                perbarui()
            }
        case .warga(let id, let nama, let perihal):
            guard nama.lowercased() != namaku.lowercased() else { return }
            kabarTerakhir = kini
            let m = Permintaan(id: id, nama: nama, perihal: perihal, waktu: kini)
            permintaan.removeAll { $0.nama == nama }
            permintaan.insert(m, at: 0)
            if permintaan.count > 10 { permintaan.removeLast() }
            if tel == nil {
                banner = nil
                minta = m
                nanti("minta", 30) { [weak self] in if self?.minta == m { self?.minta = nil } }
            } else {
                tampil(Banner(nama: nama, kunci: nama, judul: nama.replacingOccurrences(of: "_", with: " "),
                              teks: perihal + ". Ada di aplikasi Telepon", aksi: .telepon))
            }
        case .diambil(let petugas, let warga):
            hapusMinta(warga)
            if petugas.lowercased() == namaku.lowercased() {
                wargaDiterima = warga   // baris berikutnya "Anda berhasil menerima panggilan!" tidak menyebut nama
            } else if let t = tel, t.warga, t.nama == warga, t.tahap == .berdering { akhiri("Sudah diterima petugas lain") }
        case .tersambung(let nama):
            if tel == nil { tel = PanggilanHp(no: "", nama: nama.isEmpty ? wargaDiterima : nama, masuk: true, sejak: kini) }
            if tel?.nama.isEmpty == true { tel?.nama = nama }
            if tel?.tahap == .berdering { tel?.tersambung(kini); kabarTerakhir = kini }
            perbarui()
        case .bicara(let nama, let teks):
            let aku = nama.lowercased() == namaku.lowercased()
            if tel == nil { tel = PanggilanHp(no: "", nama: aku ? "" : nama, masuk: true, sejak: kini) }
            if !aku, tel?.nama.isEmpty == true { tel?.nama = nama }
            tel?.bicara(nama, teks, kini)
            kabarTerakhir = kini
            perbarui()
        case .selesai:
            if tel != nil { kabarTerakhir = kini; akhiri("Panggilan berakhir") }
        case .gagal(let sebab):
            if let t = tel, !t.masuk, t.tahap == .berdering { kabarTerakhir = kini; akhiri(sebab) }
        }
    }

    /// Halaman yang sedang dipakai mengetik (diisi tampilan).
    var sedangMenulis = false
}
