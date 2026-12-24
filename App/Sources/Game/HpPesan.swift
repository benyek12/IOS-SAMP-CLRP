import CoreGraphics
import Foundation

// Logika HP CLRP: format SMS dan telepon City Lights Roleplay, kotak pesan, dan pembaca HP textdraw server.
// Aturannya sama dengan client Android (PhoneMessages.kt, TeleponHp.kt, HpServer.kt). Tanpa tampilan,
// supaya bisa dites sendiri (tools/uji/HpTes.swift).

/// Pola teks; hasil `cari` = semua kelompok (0 = seluruhnya), nil = tidak cocok.
struct Pola {
    private let re: NSRegularExpression?
    init(_ p: String, kecil: Bool = false) { re = try? NSRegularExpression(pattern: p, options: kecil ? [.caseInsensitive] : []) }

    func cari(_ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = re?.firstMatch(in: s, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i -> String in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }
}

// MARK: SMS

/// Satu pesan di chat HP. `no` = nomor lawan bicara.
struct Sms: Identifiable, Equatable, Codable {
    enum Status: String, Codable { case menunggu, terkirim, gagal }
    var id = UUID()
    var no: String
    var nama: String
    var teks: String
    var keluar: Bool
    var waktu: Date
    var status: Status = .terkirim
    /// Catatan panggilan ("Panggilan masuk, 00:45"), bukan SMS.
    var telp = false
}

/// Server menulis SMS sebagai baris chat biasa:
///
///     SMS: hallo | Penerima: Nama_Pemain [no.1605]      -> pesan keluar, sudah terkirim
///     SMS: hallo | Pengirim: Nama_Pemain [no.1605]      -> pesan masuk
///     Ponsel ini di luar jangkauan                      -> gagal (penerima tidak online)
///     Tidak ditemukan kecocokan                         -> gagal (nomor tidak ada)
///
/// Mengirim: "/sms nomor pesan". Paling banyak 60 huruf, tiap SMS memotong uang pemain.
enum SmsFormat {
    static let maks = 60
    // Harus dari awal baris (chat pemain selalu diawali nama, jadi tidak bisa meniru SMS), dan bagian pesan
    // rakus: kalau isinya memuat " | Pengirim: ...", yang dipakai tetap yang terakhir, yaitu tulisan server.
    private static let baris = Pola(#"^SMS: (.*) \| (Pengirim|Penerima): (\S.*?) \[no\.(\d{1,12})\]\s*$"#)
    private static let daftarGagal = ["Ponsel ini di luar jangkauan", "Tidak ditemukan kecocokan"]

    static func baca(_ s: String, _ waktu: Date) -> Sms? {
        guard let m = baris.cari(s.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Sms(no: m[4], nama: m[3], teks: m[1], keluar: m[2] == "Penerima", waktu: waktu)
    }

    static func gagal(_ s: String) -> Bool { daftarGagal.contains(s.trimmingCharacters(in: .whitespacesAndNewlines)) }

    /// Rapikan ketikan: satu baris, tanpa kode warna, paling banyak `maks` huruf.
    static func rapikan(_ teks: String) -> String {
        let t = teks.replacingOccurrences(of: "[\\r\\n\\t]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\{[0-9A-Fa-f]{6}\\}", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(t.prefix(maks)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Perintah chat untuk mengirim SMS; nil kalau nomor atau pesan tidak sah.
    static func perintah(_ no: String, _ teks: String) -> String? {
        let t = rapikan(teks)
        guard !no.isEmpty, no.allSatisfy({ "0123456789".contains($0) }), !t.isEmpty else { return nil }
        return "/sms \(no) \(t)"
    }
}

/// Kotak pesan HP: percakapan per nomor, disimpan di perangkat pemain (server hanya mengirim SMS sebagai
/// baris chat, tanpa riwayat). Dipakai dari main thread; berkas ditulis di antrean sendiri.
final class KotakPesan {
    private struct Simpanan: Codable {
        var chat: [String: [Sms]] = [:]
        var belum: [String: Int] = [:]
        /// Nama yang disimpan pemain untuk sebuah nomor.
        var kontak: [String: String] = [:]
        /// Nomor yang diblokir: pesannya tidak masuk ke HP (baris chat server tetap tampil).
        var blokir: Set<String> = []
    }

    static let maksPesan = 200, maksChat = 60
    static let tunggu: TimeInterval = 12
    private static let antrean = DispatchQueue(label: "hp-pesan", qos: .utility)

    private var s = Simpanan()
    private let berkas: URL?
    /// Dipanggil setiap isi berubah.
    var saatBerubah: (() -> Void)?
    /// Nomor yang chat-nya sedang dibuka: pesan masuk langsung dianggap dibaca.
    var terbuka: String? {
        didSet { if let no = terbuka, s.belum.removeValue(forKey: no) != nil { simpan() } }
    }

    init(_ berkas: URL?) {
        self.berkas = berkas
        guard let berkas, let d = try? Data(contentsOf: berkas), let isi = try? JSONDecoder().decode(Simpanan.self, from: d) else { return }
        s = isi
        // game ditutup sebelum server menjawab: hasilnya tidak diketahui, anggap gagal
        s.chat = isi.chat.mapValues { $0.map { p in var q = p; if q.status == .menunggu { q.status = .gagal }; return q } }
    }

    /// Nomor, terbaru dulu.
    var daftar: [String] { s.chat.sorted { ($0.value.last?.waktu ?? .distantPast) > ($1.value.last?.waktu ?? .distantPast) }.map { $0.key } }
    func isi(_ no: String) -> [Sms] { s.chat[no] ?? [] }
    /// Nama untuk ditampilkan: nama kontak, lalu nama pemain dari server, lalu nomornya.
    func nama(_ no: String) -> String {
        if let k = s.kontak[no] { return k }
        let n = namaServer(no).replacingOccurrences(of: "_", with: " ")
        return n.isEmpty ? no : n
    }
    /// Nama pemain dari baris SMS server (untuk mencari ID-nya di daftar online).
    func namaServer(_ no: String) -> String { s.chat[no]?.last { !$0.nama.isEmpty }?.nama ?? "" }
    func tersimpan(_ no: String) -> Bool { s.kontak[no] != nil }
    func diblokir(_ no: String) -> Bool { s.blokir.contains(no) }
    func belum(_ no: String) -> Int { s.belum[no] ?? 0 }
    var jumlahBelum: Int { s.belum.values.reduce(0, +) }

    /// Pengirim belum tersimpan dan belum pernah dibalas: tampilkan pilihan Simpan / Blokir.
    func nomorBaru(_ no: String) -> Bool {
        guard s.kontak[no] == nil, let q = s.chat[no], !q.isEmpty else { return false }
        return !q.contains { $0.keluar }
    }

    /// Kontak tersimpan, urut nama.
    var daftarKontak: [(no: String, nama: String)] {
        s.kontak.map { (no: $0.key, nama: $0.value) }.sorted { $0.nama.lowercased() < $1.nama.lowercased() }
    }

    func simpanKontak(_ no: String, _ nama: String) {
        let n = String(nama.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        guard !n.isEmpty, !no.isEmpty, s.kontak[no] != n else { return }
        s.kontak[no] = n
        berubah()
    }

    func hapusKontak(_ no: String) { if s.kontak.removeValue(forKey: no) != nil { berubah() } }

    func hapusChat(_ no: String) {
        s.belum[no] = nil
        if s.chat.removeValue(forKey: no) != nil { berubah() }
    }

    func blokir(_ no: String, _ ya: Bool) {
        if ya { s.blokir.insert(no); s.belum[no] = nil } else { s.blokir.remove(no) }
        berubah()
    }

    /// Pesan yang baru ditekan "kirim": tampil menunggu sampai server menjawab.
    func mengirim(_ no: String, _ teks: String, _ waktu: Date) {
        tambah(Sms(no: no, nama: namaServer(no), teks: SmsFormat.rapikan(teks), keluar: true, waktu: waktu, status: .menunggu))
        berubah()
    }

    /// Catat panggilan yang sudah berakhir di percakapan nomornya. `luput` = tak terjawab, dihitung belum dibaca.
    func catatPanggilan(_ no: String, nama: String, keluar: Bool, teks: String, luput: Bool, _ waktu: Date) {
        guard !no.isEmpty, !diblokir(no) else { return }
        tambah(Sms(no: no, nama: nama.isEmpty ? namaServer(no) : nama, teks: teks, keluar: keluar, waktu: waktu,
                   status: luput ? .gagal : .terkirim, telp: true))
        if luput && terbuka != no { s.belum[no] = belum(no) + 1 }
        berubah()
    }

    /// Baris chat server (tanpa kode warna). true = baris ini SMS atau jawaban kirim SMS.
    @discardableResult
    func baris(_ polos: String, _ waktu: Date) -> Bool {
        if SmsFormat.gagal(polos) {
            guard let (no, i) = menunggu(waktu, { _ in true }) else { return false }
            s.chat[no]?[i].status = .gagal
            berubah()
            return true
        }
        guard let p = SmsFormat.baca(polos, waktu) else { return false }
        if p.keluar {
            // jawaban untuk pesan yang dikirim dari HP; kalau dikirim lewat /re, tambahkan
            if let (no, i) = menunggu(waktu, { $0.no == p.no && $0.teks == p.teks }) {
                s.chat[no]?[i].status = .terkirim
                s.chat[no]?[i].nama = p.nama
            } else { tambah(p) }
        } else {
            if diblokir(p.no) { return true }
            tambah(p)
            if terbuka != p.no { s.belum[p.no] = belum(p.no) + 1 }
        }
        berubah()
        return true
    }

    /// Pesan yang tidak pernah dijawab server dianggap gagal.
    func kedaluwarsa(_ waktu: Date) {
        var ada = false
        for (no, q) in s.chat {
            for i in q.indices where q[i].status == .menunggu && waktu.timeIntervalSince(q[i].waktu) > Self.tunggu {
                s.chat[no]?[i].status = .gagal
                ada = true
            }
        }
        if ada { berubah() }
    }

    /// Pesan menunggu paling lama yang masih mungkin dijawab server.
    private func menunggu(_ waktu: Date, _ cocok: (Sms) -> Bool) -> (String, Int)? {
        var hasil: (String, Int, Date)?
        for (no, q) in s.chat {
            for i in q.indices where q[i].status == .menunggu && cocok(q[i]) {
                let umur = waktu.timeIntervalSince(q[i].waktu)
                guard umur >= 0, umur <= Self.tunggu else { continue }
                if hasil == nil || q[i].waktu < hasil!.2 { hasil = (no, i, q[i].waktu) }
            }
        }
        return hasil.map { ($0.0, $0.1) }
    }

    private func tambah(_ p: Sms) {
        s.chat[p.no, default: []].append(p)
        if let n = s.chat[p.no]?.count, n > Self.maksPesan { s.chat[p.no]?.removeFirst(n - Self.maksPesan) }
        while s.chat.count > Self.maksChat, let lama = daftar.last {
            s.chat[lama] = nil
            s.belum[lama] = nil
        }
    }

    private func berubah() {
        simpan()
        saatBerubah?()
    }

    private func simpan() {
        guard let berkas, let d = try? JSONEncoder().encode(s) else { return }
        Self.antrean.async {
            try? FileManager.default.createDirectory(at: berkas.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: berkas, options: .atomic)
        }
    }

    /// Tunggu semua tulisan berkas selesai (untuk tes).
    static func tungguTulis() { antrean.sync {} }
}

// MARK: telepon

/// Baris chat telepon City Lights Roleplay (tanpa kode warna):
///
///     Panggilan masuk | Nomor: 1070470 | Memohon Ismael_Cienfuegos
///     Panggilan keluar | Nomor: 1070470 | Menunggu respons dari Ismael_Cienfuegos...
///     Ismael_Cienfuegos menjawab panggilan Anda / Anda menjawab panggilan Ismael_Cienfuegos
///     [Telp] Ismael_Cienfuegos: hLo                    (bicara lewat ketikan, dua arah)
///     Panggilan berakhir
///     Telepon terputus / Telepon aktif                 (/togphone: HP dimatikan / dinyalakan)
///     [Tantangan] Nama [5] Memanggil polisi. Masuk /accept [5], untuk menerima tantangan!
///
/// Semua pola harus cocok dari awal baris: chat pemain diawali namanya, jadi tidak bisa menirunya.
enum TeleponFormat {
    enum Kabar: Equatable {
        case masuk(no: String, nama: String)
        case keluar(no: String, nama: String)
        /// Warga menelepon layanan tempat kita bertugas; diterima dengan /accept id.
        case warga(id: Int, nama: String, perihal: String)
        /// `petugas` sudah menerima panggilan `warga`.
        case diambil(petugas: String, warga: String)
        /// Nama kosong kalau server tidak menyebutnya.
        case tersambung(String)
        case bicara(nama: String, teks: String)
        case selesai
        case daya(Bool)
        case gagal(String)
    }

    static let jawab = "/p", tutup = "/h", daya = "/togphone"
    static func terima(_ id: Int) -> String { "/accept \(id)" }
    static let maks = 100

    private static let masuk = Pola(#"^Panggilan masuk \| Nomor: (\d{1,12})\s*\| Memohon (\S+)\s*$"#)
    private static let keluar = Pola(#"^Panggilan keluar \| Nomor: (\d{1,12})\s*\| Menunggu respons dari (\w+?)\.*\s*$"#)
    private static let dijawab = Pola(#"^Anda menjawab panggilan (\S+)\s*$"#)
    private static let petugas = Pola(#"^(?:\[Panggilan\]\s*)?(?:[^:]*\s)?(\w+_\w+)\s+menerima panggilan Anda\. Tersambung!\s*$"#, kecil: true)
    // awalan [Tantangan] hanya dipakai polisi; kedua ID harus sama
    private static let warga = Pola(#"^(?:\[[^\]\d]{1,20}\]\s*)?([^\s:]+) \[(\d{1,4})\] (memanggil [^.:]{1,40})\. Masuk /accept \[\2\]"#, kecil: true)
    private static let diambil = Pola(#"^(?:\[Panggilan\]\s*)?(?:[^:]*\s)?(\w+_\w+)\s+menerima panggilan pemain (\S+)\s*$"#)
    private static let operatorGagal = Pola(#"^\[operator\]\s*Maaf, panggilan Anda belum diterima"#, kecil: true)
    private static let bicara = Pola(#"^\[Telp\] ([^\s:]+): (.*)$"#)
    private static let diangkat = Pola(#"^(?:\[Panggilan\]\s*)?(?:(\w+_\w+) (?:telah )?(?:menjawab|menerima|mengangkat) (?:panggilan|telepon|telpon)(?: anda)?|(?:Panggilan|Telepon|Telpon) (?:anda )?(?:telah )?(?:dijawab|diterima|diangkat|tersambung|terhubung))\W*$"#, kecil: true)
    private static let pengirimLokasi = Pola(#"^(\w+_\w+) mengirim anda lokasi\s*$"#)

    static func baca(_ baris: String) -> Kabar? {
        let t = baris.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = masuk.cari(t) { return .masuk(no: m[1], nama: m[2]) }
        if let m = keluar.cari(t) { return .keluar(no: m[1], nama: m[2]) }
        if let m = bicara.cari(t) { return .bicara(nama: m[1], teks: m[2]) }
        if let m = dijawab.cari(t) { return .tersambung(m[1]) }
        if let m = warga.cari(t) { return .warga(id: Int(m[2]) ?? 0, nama: m[1], perihal: m[3].prefix(1).uppercased() + m[3].dropFirst()) }
        if let m = diambil.cari(t) { return .diambil(petugas: m[1], warga: m[2]) }
        if let m = petugas.cari(t) { return .tersambung(m[1]) }
        let tanpaAwalan = t.hasPrefix("[Panggilan]") ? t.dropFirst(11).trimmingCharacters(in: .whitespaces) : t
        if tanpaAwalan == "Anda berhasil menerima panggilan!" { return .tersambung("") }
        if t == "Panggilan berakhir" { return .selesai }
        if t == "Telepon aktif" { return .daya(true) }
        if t == "Telepon terputus" { return .daya(false) }
        if operatorGagal.cari(t) != nil { return .gagal("Belum ada petugas yang menerima") }
        if SmsFormat.gagal(t) { return .gagal(t) }
        if let m = diangkat.cari(t) { return .tersambung(m[1]) }
        return nil
    }

    /// Nama pengirim dari "Nama_Pemain mengirim anda lokasi".
    static func lokasi(_ baris: String) -> String? { pengirimLokasi.cari(baris.trimmingCharacters(in: .whitespacesAndNewlines))?[1] }
}

/// Satu panggilan yang sedang berlangsung. `no` kosong kalau server tidak menyebut nomornya.
struct PanggilanHp: Equatable {
    enum Tahap { case berdering, tersambung, selesai }
    struct Ucapan: Identifiable, Equatable {
        let id = UUID()
        let nama: String
        let teks: String
    }

    let kunci = UUID()
    let no: String
    var nama: String
    let masuk: Bool
    let sejak: Date
    /// Nama layanan ("Polisi"): menunggu petugas yang bersedia, jadi bisa jauh lebih lama. Kosong = telepon biasa.
    let layanan: String
    /// Panggilan warga yang kita terima sebagai petugas: server menjawab seketika atau tidak sama sekali.
    let warga: Bool
    private(set) var tahap = Tahap.berdering
    /// Pemain sudah menekan Angkat, menunggu server.
    var diangkat = false
    /// Ditolak / ditutup / dibatalkan dari sisi kita.
    var ditutupSendiri = false
    private(set) var mulai: Date?
    private(set) var alasan = ""
    private(set) var ucapan: [Ucapan] = []

    init(no: String, nama: String, masuk: Bool, sejak: Date, layanan: String = "", warga: Bool = false) {
        self.no = no; self.nama = nama; self.masuk = masuk; self.sejak = sejak; self.layanan = layanan; self.warga = warga
    }

    /// Panggilan masuk yang tidak sempat diangkat.
    var luput: Bool { masuk && mulai == nil && !diangkat && !ditutupSendiri }
    /// Kolom ketik tampil. Untuk layanan sudah sejak menunggu, karena jawaban server saat petugas menerima
    /// tidak selalu dikenali; baris [Telp] pertama menandai tersambung.
    var bisaBicara: Bool { tahap == .tersambung || (tahap == .berdering && !layanan.isEmpty) }

    mutating func tersambung(_ waktu: Date) {
        guard tahap == .berdering else { return }
        tahap = .tersambung
        mulai = waktu
    }

    mutating func bicara(_ nama: String, _ teks: String, _ waktu: Date) {
        tersambung(waktu)
        ucapan.append(Ucapan(nama: nama, teks: teks))
        if ucapan.count > 60 { ucapan.removeFirst(ucapan.count - 60) }
    }

    mutating func selesai(_ sebab: String) {
        tahap = .selesai
        alasan = sebab
    }

    /// Server tidak pernah menjawab (berdering di CLRP paling lama sekitar 60 detik).
    func kedaluwarsa(_ waktu: Date) -> Bool {
        tahap == .berdering && waktu.timeIntervalSince(sejak) > (warga ? 12 : (layanan.isEmpty ? 90 : 600))
    }

    /// Tulisan untuk catatan di percakapan SMS, dibaca sesudah `selesai`.
    func catatan(_ waktu: Date) -> String {
        if mulai != nil { return (masuk ? "Panggilan masuk, " : "Panggilan keluar, ") + lama(waktu) }
        if masuk && ditutupSendiri { return "Panggilan ditolak" }
        if luput { return "Panggilan tak terjawab" }
        if masuk { return "Panggilan berakhir" }
        if ditutupSendiri { return "Panggilan dibatalkan" }
        return SmsFormat.gagal(alasan) ? alasan : "Panggilan tidak dijawab"
    }

    func lama(_ waktu: Date) -> String {
        let d = Int(max(0, waktu.timeIntervalSince(mulai ?? waktu)))
        return String(format: "%02d:%02d", d / 60, d % 60)
    }
}

// MARK: HP textdraw server

/// Server menggambar HP sebagai puluhan textdraw. Di sini dikenali letak bingkainya, halaman yang sedang
/// tampil, dan tombol di belakang setiap label, supaya HP kita bisa menekan tombol server yang sama.
/// Hanya mengandalkan tulisan dan letak, bukan nomor ID.
enum HpServer {
    /// `teks` kosong untuk gambar. Koordinat kanvas 640x448.
    struct T: Equatable {
        var id: Int
        var teks: String
        var cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat
        var tekan: Bool
    }

    struct Bingkai: Equatable {
        var kiri: CGFloat, atas: CGFloat, kanan: CGFloat, bawah: CGFloat
        func memuat(_ t: T) -> Bool { t.cx >= kiri && t.cx <= kanan && t.cy >= atas && t.cy <= bawah }
    }

    /// Label aplikasi di layar utama HP server.
    private static let aplikasi = ["KONTAK", "CALL", "SMS", "ADS", "BANK", "CHROME", "KAMERA", "GPS", "TWITTER"]

    private static func label(_ l: [T], _ nama: String) -> T? {
        l.first { $0.teks.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(nama) == .orderedSame }
    }

    /// Bingkai HP kalau layar utamanya sedang tampil, dihitung dari letak label aplikasinya.
    static func layarUtama(_ semua: [T]) -> Bingkai? {
        guard let kontak = label(semua, "KONTAK") else { return nil }
        let ada = aplikasi.compactMap { label(semua, $0) }
        guard ada.count >= 6, let kiri = ada.map(\.cx).min(), let kanan = ada.map(\.cx).max(), let bawah = ada.map(\.cy).max() else { return nil }
        // semua label harus berkumpul sebesar satu HP
        guard (25...140).contains(kanan - kiri), (30...200).contains(bawah - kontak.cy) else { return nil }
        let jarak = (kanan - kiri) / 2
        let baris = (label(semua, "GPS")?.cy ?? kontak.cy + 69) - kontak.cy
        return Bingkai(kiri: kiri - jarak, atas: kontak.cy - baris * 1.05, kanan: kanan + jarak, bawah: kontak.cy + baris * 2.1)
    }

    /// Textdraw yang bisa ditekan untuk aplikasi `nama`: labelnya sendiri, atau yang paling dekat dengan
    /// ikonnya (sedikit di atas label). nil = tidak ada.
    static func tombol(_ semua: [T], _ b: Bingkai, _ nama: String) -> Int? {
        let dalam = semua.filter(b.memuat)
        guard let l = label(dalam, nama) ?? dalam.first(where: { $0.teks.range(of: nama, options: .caseInsensitive) != nil }) else { return nil }
        if l.tekan { return l.id }
        let lebar = b.kanan - b.kiri
        return dalam
            // kotak sebesar HP (latar / bingkai) bukan tombol aplikasi
            .filter { $0.tekan && $0.w < lebar * 0.8 }
            .map { (id: $0.id, jauh: hypot($0.cx - l.cx, min(abs($0.cy - l.cy), abs($0.cy - (l.cy - lebar * 0.13))))) }
            .filter { $0.jauh <= lebar * 0.24 }
            .min { $0.jauh < $1.jauh }?.id
    }

    /// Tombol beranda: textdraw yang bisa ditekan paling bawah di tengah HP.
    static func beranda(_ semua: [T], _ b: Bingkai) -> Int? {
        let tengah = (b.kiri + b.kanan) / 2, tinggi = b.bawah - b.atas
        return semua.filter { $0.tekan && b.memuat($0) && $0.cy > b.bawah - tinggi * 0.14 && abs($0.cx - tengah) < (b.kanan - b.kiri) * 0.3 }
            .max { $0.cy < $1.cy }?.id
    }

    /// Satu baris di halaman server: tulisan, dan tombolnya kalau bisa ditekan.
    struct Baris: Equatable {
        var teks: String
        var tombol: Int?
    }

    private static let jam = Pola(#"^\d{1,2}[:.]\d{2}$"#)

    /// Halaman server sebagai daftar baris, dari atas ke bawah. Jam di bilah atas dibuang.
    static func halaman(_ semua: [T], _ b: Bingkai) -> [Baris] {
        let dalam = semua.filter(b.memuat)
        let teks = dalam.filter { t in
            t.teks.contains { $0.isLetter || $0.isNumber || "+<>".contains($0) } && jam.cari(t.teks) == nil
        }.sorted { $0.cy < $1.cy }
        var baris: [[T]] = []
        for t in teks {
            if let akhir = baris.last, abs(akhir[0].cy - t.cy) < 4 { baris[baris.count - 1].append(t) } else { baris.append([t]) }
        }
        return baris.map { grup in
            let g = grup.sorted { $0.cx < $1.cx }
            let tekan = g.first { $0.tekan }?.id ?? dalam.first { k in
                k.tekan && k.w < (b.kanan - b.kiri) * 1.05 && k.h < 40 && abs(k.cy - g[0].cy) < max(k.h / 2, 5)
                    && g.contains { abs(k.cx - $0.cx) <= (k.w + $0.w) / 2 + 2 }
            }?.id
            return Baris(teks: g.map(\.teks).joined(separator: "  "), tombol: tekan)
        }
    }

    /// HP kecil yang "mengintip" dari bawah layar saat ada SMS / notifikasi: badan HP yang sama, digeser turun
    /// sampai hanya bagian atasnya terlihat. Hasil = semua textdraw-nya, kosong = tidak sedang tampil.
    static func intip(_ semua: [T]) -> [T] {
        func kolom(_ t: T) -> Bool { t.cx >= 360 && t.cx <= 490 }
        // ada bagian HP di atasnya: ini HP utuh yang sedang dibuka, bukan notifikasi
        if semua.contains(where: { kolom($0) && $0.teks.isEmpty && $0.cy >= 170 && $0.cy <= 330 }) { return [] }
        let l = semua.filter { kolom($0) && $0.cy > 340 && $0.w < 135 }
        let sms = l.contains { $0.teks.lowercased().hasPrefix("sms:") || $0.teks.lowercased().hasPrefix("sms :") }
        let sudut = l.filter { $0.teks.isEmpty && $0.w < 40 && $0.cy >= 345 && $0.cy <= 380 }
        let bingkai = l.count >= 6 && sudut.contains { a in a.cx < 395 && sudut.contains { b in b.cx > 440 && abs(a.cy - b.cy) < 2 } }
        return sms || bingkai ? l : []
    }

    private static let kontakMaju = Pola(#"^(.*?\p{L}[\p{L} _.'\-]*?)\s*[\[(:#|\-]*\s*(?:no\.?)?\s*(\d{2,8})\W*$"#, kecil: true)
    private static let kontakBalik = Pola(#"^\W*(\d{3,8})\W+(\p{L}.*)$"#)

    /// Nama dan nomor dari satu baris halaman KONTAK server ("Renbork 1605", "1605 - Renbork").
    static func kontak(_ baris: String) -> (no: String, nama: String)? {
        let t = baris.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        if let m = kontakMaju.cari(t) { return (m[2], m[1].trimmingCharacters(in: .whitespaces)) }
        if let m = kontakBalik.cari(t) { return (m[1], m[2].trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static let bernomor = Pola(#"^\s*(\d{1,2})\s*[.)\-:]\s*(\S.*)$"#)

    /// Dialog isian yang isinya daftar bernomor ("1. Tempat umum"): (nomor, teks). Kosong = bukan daftar.
    static func pilihanBernomor(_ isi: String) -> [(no: String, teks: String)] {
        let l = isi.components(separatedBy: "\n").compactMap { bernomor.cari($0) }
            .map { (no: $0[1], teks: $0[2].trimmingCharacters(in: .whitespaces)) }
        return l.count >= 2 ? l : []
    }
}
