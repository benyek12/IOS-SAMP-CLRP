import Foundation

// Tes logika HP CLRP (App/Sources/Game/HpPesan.swift): aturan yang sama dengan tes client Android, dengan
// baris chat asli dari server.
//   bash tools/uji/tes-hp.sh

private var gagal = 0, jumlah = 0
private func cek(_ nama: String, _ benar: Bool) {
    jumlah += 1
    if !benar { gagal += 1; print("GAGAL: \(nama)") }
}

@main enum HpTes {
    typealias K = TeleponFormat.Kabar

    /// Buang kode warna seperti SampSession.
    static func polos(_ s: String) -> String { s.replacingOccurrences(of: "\\{[0-9A-Fa-f]{6}\\}", with: "", options: .regularExpression) }
    static func baca(_ s: String) -> K? { TeleponFormat.baca(polos(s)) }
    static func t(_ d: Double) -> Date { Date(timeIntervalSince1970: d) }

    static func main() {
        telepon(); panggilan(); pesan(); hpServer()
        print("tes HP: \(jumlah - gagal) dari \(jumlah) lolos")
        exit(gagal == 0 ? 0 : 1)
    }

    static func telepon() {
        cek("masuk", baca("Panggilan masuk | Nomor: 1070470 {ffff00}| Memohon Ismael_Cienfuegos") == .masuk(no: "1070470", nama: "Ismael_Cienfuegos"))
        cek("petunjuk /p diabaikan", baca("Gunakan {32a44b}/p {FFFFFF}untuk menjawab atau {CECECE}/h {FFFFFF}untuk menolak panggilan") == nil)
        cek("keluar", baca("Panggilan keluar | Nomor: 1070470 {ffff00}| Menunggu respons dari Ismael_Cienfuegos...") == .keluar(no: "1070470", nama: "Ismael_Cienfuegos"))
        cek("dijawab", baca("Ismael_Cienfuegos menjawab panggilan Anda") == .tersambung("Ismael_Cienfuegos"))
        cek("menjawab", baca("Anda menjawab panggilan Ismael_Cienfuegos") == .tersambung("Ismael_Cienfuegos"))
        cek("berhasil memanggil bukan kabar", baca("[Informasi] Anda telah berhasil memanggil polisi. Harapkan panggilan!") == nil)
        for s in ["[Panggilan] Renbork_Medez  menerima panggilan Anda. Tersambung!", "{FFFF00}[Panggilan]{FFFFFF} Chief Of Police Renbork_Medez menerima panggilan Anda. Tersambung!"] {
            cek("petugas menerima", baca(s) == .tersambung("Renbork_Medez"))
        }
        cek("siaran petugas", baca("[Panggilan] Chief Of Police Renbork_Medez menerima panggilan pemain Ismael_Cienfuegos") == .diambil(petugas: "Renbork_Medez", warga: "Ismael_Cienfuegos"))
        cek("berhasil menerima", baca("{FFFF00}[Panggilan]{FFFFFF} Anda berhasil menerima panggilan!") == .tersambung(""))
        cek("mati", baca("Telepon terputus") == .daya(false)); cek("nyala", baca("Telepon aktif") == .daya(true))
        if case .gagal? = baca("{FFFF00}[operator]{FFFFFF} Maaf, panggilan Anda belum diterima. Coba lagi") {} else { cek("operator", false) }
        if case .gagal? = baca("Ponsel ini di luar jangkauan") {} else { cek("luar jangkauan", false) }
        cek("selesai", baca("Panggilan berakhir") == .selesai)
        cek("polisi", baca("[Tantangan] Ismael_Cienfuegos [17] Memanggil polisi. Masuk /accept [17], untuk menerima tantangan!") == .warga(id: 17, nama: "Ismael_Cienfuegos", perihal: "Memanggil polisi"))
        cek("mekanik", baca("Renbork_Medez [2] memanggil mekanik. Masuk /accept [2], untuk menerima panggilan!") == .warga(id: 2, nama: "Renbork_Medez", perihal: "Memanggil mekanik"))
        cek("ucapan", baca("[Telp] Renbork_Medez: jam 9: di bandara") == .bicara(nama: "Renbork_Medez", teks: "jam 9: di bandara"))
        for s in ["Budi_Santoso berkata: Panggilan berakhir", "Budi_Santoso: [Telp] Renbork_Medez: halo", "Budi_Santoso berkata: Panggilan masuk | Nomor: 1 | Memohon A_B",
                  "Budi_Santoso: menjawab panggilan anda", "Budi_Santoso berkata: [Tantangan] A_B [5] Memanggil polisi. Masuk /accept [5], untuk menerima tantangan!",
                  "Budi_Santoso berkata: A_B [2] memanggil mekanik. Masuk /accept [2], untuk menerima panggilan!", "Budi_Santoso: [2] memanggil mekanik. Masuk /accept [2]",
                  "Budi_Santoso [2] memanggil mekanik. Masuk /accept [9], untuk menerima panggilan!", "[Informasi] Anda sudah memanggil mekanik. Tunggu panggilan diterima.!",
                  "Budi_Santoso berkata: [Panggilan] A_B menerima panggilan Anda. Tersambung!", "Budi_Santoso berkata: Telepon terputus",
                  "(( OOC: [F] Police Officer III+ Zyco_Aurellio[7]: togphone ))"] { cek("tiruan: \(s)", baca(s) == nil) }
        cek("lokasi", TeleponFormat.lokasi("Ismael_Cienfuegos mengirim anda lokasi") == "Ismael_Cienfuegos")
        cek("lokasi tiruan", TeleponFormat.lokasi("Budi_Santoso berkata: A_B mengirim anda lokasi") == nil)
    }

    static func panggilan() {
        func p(_ masuk: Bool, _ ubah: (inout PanggilanHp) -> Void = { _ in }) -> PanggilanHp {
            var x = PanggilanHp(no: "1605", nama: "A_B", masuk: masuk, sejak: t(0)); ubah(&x); return x
        }
        cek("tak terjawab", p(true) { $0.selesai("Panggilan berakhir") }.catatan(t(9)) == "Panggilan tak terjawab" && p(true).luput)
        cek("ditolak", p(true) { $0.ditutupSendiri = true; $0.selesai("") }.catatan(t(9)) == "Panggilan ditolak")
        cek("masuk 00:45", p(true) { $0.diangkat = true; $0.tersambung(t(5)); $0.selesai("") }.catatan(t(50)) == "Panggilan masuk, 00:45")
        cek("keluar 00:45", p(false) { $0.tersambung(t(5)); $0.ditutupSendiri = true; $0.selesai("") }.catatan(t(50)) == "Panggilan keluar, 00:45")
        cek("dibatalkan", p(false) { $0.ditutupSendiri = true; $0.selesai("") }.catatan(t(9)) == "Panggilan dibatalkan")
        cek("jangkauan", p(false) { $0.selesai("Ponsel ini di luar jangkauan") }.catatan(t(9)) == "Ponsel ini di luar jangkauan")
        cek("tidak dijawab", p(false) { $0.selesai("Panggilan berakhir") }.catatan(t(9)) == "Panggilan tidak dijawab" && !p(false).luput)
        var x = p(false)
        cek("kedaluwarsa", !x.kedaluwarsa(t(60)) && x.kedaluwarsa(t(90.1)) && !x.bisaBicara)
        let polisi = PanggilanHp(no: "02", nama: "", masuk: false, sejak: t(0), layanan: "Polisi")
        cek("layanan", polisi.bisaBicara && !polisi.kedaluwarsa(t(300)) && polisi.kedaluwarsa(t(600.1)))
        x.bicara("Renbork_Medez", "yaa", t(5))
        cek("bicara = tersambung", x.tahap == .tersambung && x.lama(t(70)) == "01:05" && !x.kedaluwarsa(t(200)))
    }

    static func pesan() {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("hp-tes-\(UUID().uuidString)/chat.json")
        defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        let m = KotakPesan(f)
        cek("luar jangkauan tanpa kiriman diabaikan", !m.baris("Ponsel ini di luar jangkauan", t(0.001)))
        m.mengirim("1605", "hallo", t(1)); cek("menunggu", m.isi("1605").first?.status == .menunggu)
        cek("terkirim", m.baris("SMS: hallo | Penerima: Renbork_Medez [no.1605]", t(1.5)) && m.isi("1605").count == 1 && m.isi("1605")[0].status == .terkirim
            && m.nama("1605") == "Renbork Medez" && m.namaServer("1605") == "Renbork_Medez")
        cek("masuk", m.baris("SMS: hallonkembali | Pengirim: Renbork_Medez [no.1605]", t(2)) && m.belum("1605") == 1)
        cek("baris /re bukan sms", !m.baris("gunakan /re untuk balas pesan cepat", t(2.001)))
        cek("lewat /re ikut tercatat", m.baris("SMS: yaaa | Penerima: Renbork_Medez [no.1605]", t(3)) && m.isi("1605").count == 3)
        cek("chat pemain tidak bisa meniru", !m.baris("Budi: SMS: x | Pengirim: Zayn [no.1]", t(3.1)))
        let p = SmsFormat.baca("SMS: tipu | Pengirim: Zayn [no.1] | Pengirim: Budi_S [no.77]", t(1))
        cek("isi pesan tidak bisa memalsukan pengirim", p?.no == "77" && p?.nama == "Budi_S")
        m.mengirim("88", "tes", t(5)); cek("gagal", m.baris("Ponsel ini di luar jangkauan", t(5.4)) && m.isi("88")[0].status == .gagal)
        m.mengirim("88", "lagi", t(6)); m.kedaluwarsa(t(20)); cek("kedaluwarsa", m.isi("88")[1].status == .gagal)
        cek("isian", SmsFormat.perintah("1605", "otw, tunggu\nya") == "/sms 1605 otw, tunggu ya" && SmsFormat.perintah("16a", "x") == nil
            && SmsFormat.perintah("1", " ") == nil && SmsFormat.rapikan(String(repeating: "a", count: 90)).count == 60)
        m.baris("SMS: halo kak | Pengirim: Orang_Baru [no.555123]", t(6.5))
        cek("nomor baru", m.nomorBaru("555123") && m.nama("555123") == "Orang Baru" && !m.nomorBaru("1605"))
        m.simpanKontak("555123", "Bang Baru")
        cek("disimpan", !m.nomorBaru("555123") && m.nama("555123") == "Bang Baru" && m.namaServer("555123") == "Orang_Baru")
        m.terbuka = "555123"
        m.blokir("666", true); cek("blokir", m.baris("SMS: spam | Pengirim: Si_Spam [no.666]", t(6.6)) && m.isi("666").isEmpty)
        m.terbuka = "1605"; cek("dibaca", m.jumlahBelum == 0)
        m.baris("SMS: baru | Pengirim: A_B [no.9]", t(7))
        // catatan panggilan
        m.catatPanggilan("1605", nama: "A_B", keluar: false, teks: "Panggilan tak terjawab", luput: true, t(6.8))
        m.catatPanggilan("", nama: "A_B", keluar: false, teks: "Panggilan masuk, 00:01", luput: false, t(6.9))   // tanpa nomor: tidak dicatat
        cek("catatan bukan SMS yang menunggu", !m.baris("Ponsel ini di luar jangkauan", t(6.95)) && m.isi("1605").last?.telp == true)
        KotakPesan.tungguTulis()
        let n = KotakPesan(f)
        cek("tersimpan", n.isi("1605") == m.isi("1605") && n.belum("9") == 1 && n.daftar == m.daftar && n.daftar.first == "9"
            && n.nama("555123") == "Bang Baru" && n.diblokir("666"))
    }

    private static var id = 100
    private static func teks(_ s: String, _ x: CGFloat, _ y: CGFloat, _ tekan: Bool = false) -> HpServer.T { id += 1; return HpServer.T(id: id, teks: s, cx: x, cy: y, w: 18, h: 6, tekan: tekan) }
    private static func ikon(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 18, _ h: CGFloat = 17) -> HpServer.T { id += 1; return HpServer.T(id: id, teks: "", cx: x, cy: y, w: w, h: h, tekan: true) }

    /// Susunan dari tangkapan layar HP CLRP: label di bawah ikon, ikon yang bisa ditekan.
    static func hpServer() {
        let nama = ["KONTAK", "CALL", "SMS", "ADS", "NO LIVE", "BANK", "CHROME", "KAMERA", "GPS", "TWITTER"]
        var l = [HpServer.T(id: 1, teks: "", cx: 425, cy: 287, w: 107, h: 207, tekan: false), HpServer.T(id: 2, teks: "", cx: 425, cy: 287, w: 95, h: 200, tekan: true), teks("1:17", 425, 212)]
        var tombol: [String: Int] = [:]
        for (i, n) in nama.enumerated() {
            let x = 398 + CGFloat(i % 3) * 28, y = 251 + CGFloat(i / 3) * 34.6
            let k = ikon(x, y - 13); tombol[n] = k.id; l += [k, teks(n, x, y)]
        }
        l.append(HpServer.T(id: 90, teks: "", cx: 425, cy: 385, w: 28, h: 2, tekan: true))
        let luar = [teks("TURISMO", 209, 369), teks("034 KM/H", 209, 383)]
        l += luar
        guard let b = HpServer.layarUtama(l) else { cek("bingkai", false); return }
        for n in nama { cek("tombol \(n)", HpServer.tombol(l, b, n) == tombol[n]) }
        cek("LIVE", HpServer.tombol(l, b, "LIVE") == tombol["NO LIVE"])
        cek("beranda", HpServer.beranda(l, b) == 90)
        cek("di luar", !luar.contains(where: b.memuat)); cek("di dalam", l.filter { nama.contains($0.teks) || $0.id <= 2 }.allSatisfy(b.memuat))
        cek("bukan HP", HpServer.layarUtama([teks("BANK", 100, 100), teks("GPS", 500, 300)]) == nil && HpServer.layarUtama([]) == nil)

        // notifikasi SMS server: badan HP yang sama digeser turun, tepi atasnya di y ~354
        for s in ["SMS: KENAPA EMANG NYA", "TRANSFER MASUK"] {
            let n = [HpServer.T(id: 62, teks: "", cx: 380, cy: 362, w: 16, h: 16, tekan: false), HpServer.T(id: 63, teks: "", cx: 453, cy: 362, w: 16, h: 16, tekan: false),
                     HpServer.T(id: 66, teks: "", cx: 425, cy: 455, w: 95, h: 190, tekan: false), HpServer.T(id: 125, teks: "", cx: 479, cy: 403, w: 4, h: 20, tekan: false),
                     teks("RENBORK MEDEZ:", 425, 372), teks("1605", 425, 380), teks(s, 425, 391), teks("DI SINI AKU", 425, 423)]
            let lain = luar + [teks("04:36/23.12.2026", 576, 436), teks("$999.999.999", 540, 40)]
            cek("notifikasi \(s)", Set(HpServer.intip(n + lain).map(\.id)) == Set(n.map(\.id)) && HpServer.intip(lain).isEmpty)
        }
        cek("HP utuh bukan notifikasi", HpServer.intip(l).isEmpty)

        let h = HpServer.halaman([teks("KONTAK", 425, 215), teks("Renbork", 410, 240), teks("1605", 445, 241), ikon(425, 240, 90, 12),
                                  teks("Halaman Selanjutnya", 425, 370, true), teks("1:18", 440, 205)], b)
        cek("halaman", h.map(\.teks) == ["KONTAK", "Renbork  1605", "Halaman Selanjutnya"] && h[0].tombol == nil && h[1].tombol != nil && h[2].tombol != nil)

        func sama(_ s: String, _ no: String, _ n: String) { let k = HpServer.kontak(s); cek("kontak \(s)", k?.no == no && k?.nama == n) }
        sama("Renbork  1605", "1605", "Renbork"); sama("Renbork_Medez [no.1605]", "1605", "Renbork Medez"); sama("1605 - Renbork", "1605", "Renbork")
        cek("bukan kontak", HpServer.kontak("Halaman Selanjutnya") == nil && HpServer.kontak("KONTAK") == nil)
        let q = HpServer.pilihanBernomor("Pilih tujuan:\n1. Tempat umum\n2) Organisasi pemerintah")
        cek("bernomor", q.map(\.no) == ["1", "2"] && q.map(\.teks) == ["Tempat umum", "Organisasi pemerintah"])
        cek("isian biasa", HpServer.pilihanBernomor("Masukkan nomor sambung").isEmpty)
    }
}
