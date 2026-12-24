import ObjectiveC
import XCTest

// Uji otomatis client di simulator iPhone, melawan server tes open.mp (tools/uji). Dijalankan oleh
// .github/workflows/uji-simulator.yml. Tangkapan layar dan catatan ditulis ke folder UJI_KELUAR di Mac.
// Tidak ada laporan bug atau donasi yang dikirim; server asli juga tidak dihubungi.

/// XCTest menunggu semua animasi berhenti sebelum menyentuh layar, padahal tampilan komik terus bergerak.
/// Penantian itu dimatikan supaya tesnya tidak macet.
private enum TanpaTunggu {
    static let pasang: Void = {
        guard let kelas = NSClassFromString("XCUIApplicationProcess") else { return }
        if let m = class_getInstanceMethod(kelas, NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:")) {
            let b: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
            method_setImplementation(m, imp_implementationWithBlock(b))
        }
        if let m = class_getInstanceMethod(kelas, NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")) {
            let b: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
            method_setImplementation(m, imp_implementationWithBlock(b))
        }
    }()
}

final class UjiSimulator: XCTestCase {
    private static var nomor = 0
    private static let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["UJI_KELUAR"] ?? "/tmp/uji-ios")
    private var app: XCUIApplication!
    private let nama = "Uji_Zayn"
    /// Dua alamat server tes di mesin CI: alamat server resmi yang dialihkan, dan "server lain".
    private let resmi = "31.58.143.45:7777", lain = "10.77.7.7:7777"

    override func setUpWithError() throws {
        continueAfterFailure = true
        _ = TanpaTunggu.pasang
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(id)", "-AppleLocale", "id_ID"]
    }

    // MARK: alat bantu

    private func jeda(_ detik: Double) { Thread.sleep(forTimeInterval: detik) }

    private func catat(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.S"
        let baris = "\(f.string(from: Date())) \(s)\n"
        print("UJI " + baris, terminator: "")
        let u = Self.folder.appendingPathComponent("catatan.txt")
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(Data(baris.utf8)); try? h.close() } else { try? Data(baris.utf8).write(to: u) }
    }

    private func foto(_ judul: String) {
        let gambar = XCUIScreen.main.screenshot()
        Self.nomor += 1
        let berkas = String(format: "%03d_%@.jpg", Self.nomor, judul)
        try? gambar.image.jpegData(compressionQuality: 0.82)?.write(to: Self.folder.appendingPathComponent(berkas))
        catat("foto \(berkas) \(Int(gambar.image.size.width))x\(Int(gambar.image.size.height))")
    }

    @discardableResult
    private func ada(_ e: XCUIElement, _ judul: String, _ detik: TimeInterval = 8, wajib: Bool = true) -> Bool {
        if e.waitForExistence(timeout: detik) { return true }
        catat("TIDAK ADA: \(judul)")
        if wajib { foto("GAGAL_\(judul)"); XCTFail("tidak ada: \(judul)") }
        return false
    }

    @discardableResult
    private func ketuk(_ e: XCUIElement, _ judul: String, _ detik: TimeInterval = 8, wajib: Bool = true) -> Bool {
        guard ada(e, judul, detik, wajib: wajib) else { return false }
        // tombol yang menghilang di antara dicari dan ditekan bukan kegagalan
        guard var f = (try? e.snapshot())?.frame else { catat("sudah hilang: \(judul)"); return false }
        if f.maxY > ukuran.height - 80, tombol("Pengaturan").exists, tombol("Mod").exists, !["Beranda", "Server", "Mod", "Pengaturan"].contains(e.label) {
            // tertutup bilah tab di bawah: gulir dulu seperti pemain
            geser(0.5, 0.62, 0.5, 0.42, tahan: 0.1); jeda(0.5)
            f = (try? e.snapshot())?.frame ?? f
        }
        catat("ketuk \(judul) \(f)")
        if e.exists && e.isHittable { e.tap() } else { catat("tertutup: \(judul)"); titik(f.midX, f.midY).tap() }
        return true
    }

    private func tombol(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    /// Titik layar dalam poin.
    private func titik(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    private var ukuran: CGSize { app.windows.firstMatch.frame.size }

    private func geser(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, tahan: Double = 0) {
        let s = ukuran
        titik(s.width * x1, s.height * y1).press(forDuration: 0.05, thenDragTo: titik(s.width * x2, s.height * y2), withVelocity: .default, thenHoldForDuration: tahan)
    }

    private func gulir(_ judul: String, kali: Int) {
        for i in 1...kali { geser(0.5, 0.78, 0.5, 0.26, tahan: 0.1); jeda(0.7); foto("\(judul)_\(i)") }
    }

    /// Gulir sampai tombol terlihat, lalu ketuk. Nama yang sama bisa ada di kepala halaman dan di bawahnya.
    private func gulirKetuk(_ label: String) -> Bool {
        let semua = app.buttons.matching(identifier: label)
        for _ in 0..<9 {
            for e in semua.allElementsBoundByIndex where e.isHittable && e.frame.minY > 50 && e.frame.maxY < ukuran.height - 80 {
                e.tap(); catat("ketuk \(label)"); return true
            }
            geser(0.5, 0.7, 0.5, 0.42, tahan: 0.1); jeda(0.4)
        }
        catat("TIDAK ADA: \(label)"); foto("GAGAL_\(label)"); XCTFail("tidak ada: \(label)")
        return false
    }

    private func keAtas() { for _ in 0..<4 { geser(0.5, 0.3, 0.5, 0.85) }; jeda(0.5) }

    private func isi(_ kolom: XCUIElement, _ teks: String, hapus: Bool = true) {
        guard ada(kolom, "kolom isian") else { return }
        // selama papan ketik terbuka XCTest kadang salah mengira kolom tertutup: ketuk titik tengahnya
        if kolom.isHittable && app.keyboards.count == 0 { kolom.tap() } else { titik(kolom.frame.midX, kolom.frame.midY).tap() }
        jeda(0.8)
        if hapus, let lama = kolom.value as? String, !lama.isEmpty, lama != kolom.placeholderValue {
            kolom.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: lama.count))
        }
        kolom.typeText(teks)
    }

    private func buka(_ argumen: [String] = []) {
        app.launchArguments += argumen
        app.launch()
        ada(tombol("Main sekarang"), "beranda", 25)
        jeda(1.5)
    }

    // MARK: 1. Launcher

    func test1_Launcher() {
        app.launch()
        for i in 1...5 { foto("pembuka_\(i)"); jeda(0.15) }
        ada(tombol("Main sekarang"), "beranda", 25)
        jeda(5)
        foto("beranda")
        gulir("beranda_gulir", kali: 4)
        keAtas()

        // nama salah lalu benar
        let kolom = app.textFields["Nama_Karakter"].firstMatch
        isi(kolom, "a!"); foto("nama_salah")
        isi(kolom, nama + "\n"); jeda(0.6); foto("nama_benar")

        for (panel, judul) in [("Berita", "berita"), ("Tim CLRP", "tim"), ("Traktir kopi", "kopi"), ("Lapor bug", "bug")] {
            guard gulirKetuk(panel) else { continue }
            jeda(2.5); foto("lembar_\(judul)")
            if judul == "tim" { ketuk(tombol("Anggota berikutnya"), "anggota berikutnya", wajib: false); jeda(1.2); foto("lembar_tim_2") }
            if !ketuk(tombol("Tutup"), "tutup \(judul)", 3, wajib: false) { ketuk(tombol("Kembali"), "kembali \(judul)", 3) }
            jeda(1.2)
        }

        ketuk(tombol("Server"), "tab server"); jeda(3.5); foto("server_resmi")
        ketuk(tombol("Internet"), "tab internet"); jeda(6); foto("server_internet")
        ketuk(tombol("Favorit"), "tab favorit"); jeda(1); foto("server_favorit")
        ketuk(tombol("Tambah server"), "tambah server"); jeda(1)
        isi(app.textFields.element(boundBy: 0), lain); foto("server_tambah")
        isi(app.textFields.element(boundBy: 1), "Server Uji\n")
        ketuk(tombol("Simpan"), "simpan server"); jeda(4); foto("server_favorit_isi")

        ketuk(tombol("Mod"), "tab mod"); jeda(3); foto("mod"); gulir("mod_gulir", kali: 2)
        ketuk(tombol("Pengaturan"), "tab pengaturan"); jeda(1.5); foto("pengaturan"); gulir("pengaturan_gulir", kali: 5)
        ketuk(tombol("Beranda"), "tab beranda"); jeda(1); foto("beranda_lagi")
    }

    // MARK: 2. Unduh kota

    func test2_UnduhKota() throws {
        buka()
        let unduh = tombol("Unduh")
        guard unduh.waitForExistence(timeout: 15) else { catat("kota sudah ada"); foto("kota_sudah_ada"); return }
        foto("kota_belum")
        ketuk(tombol("Main sekarang"), "main tanpa kota"); jeda(1.2); foto("tanya_kota")
        ketuk(tombol("Batal"), "batal"); jeda(0.8)
        ketuk(unduh, "unduh"); jeda(4); foto("unduh_jalan")
        // jeda lalu lanjut: bagian yang sudah ada harus tetap dipakai
        ketuk(tombol("Jeda"), "jeda unduhan"); jeda(3); foto("unduh_jeda")
        if !ketuk(tombol("Unduh"), "unduh lagi", 8, wajib: false) { ketuk(tombol("Lanjut"), "lanjut", 5) }
        let mulai = Date()
        while Date().timeIntervalSince(mulai) < 1500 {
            jeda(4)
            if tombol("Lanjut").exists { foto("unduh_berhenti"); ketuk(tombol("Lanjut"), "lanjut lagi"); jeda(2); continue }
            if !tombol("Jeda").exists && !app.staticTexts["Membuka data kota"].exists && !unduh.exists { break }
        }
        catat("unduhan selesai dalam \(Int(Date().timeIntervalSince(mulai))) detik")
        jeda(2); foto("kota_siap")
        XCTAssertFalse(tombol("Unduh").exists, "kota belum terunduh")
    }

    // MARK: 3. Bermain

    /// Kirim pesan atau perintah lewat chat, seperti pemain.
    private func chat(_ t: String, fotoSaatMengetik: String? = nil) {
        let s = ukuran
        titik(s.width * 0.34, s.height * 0.12).tap()
        let k = app.textFields.firstMatch
        guard ada(k, "kolom chat", 5) else { return }
        jeda(0.7)
        k.typeText(t)
        if let f = fotoSaatMengetik { jeda(0.4); foto(f) }
        k.typeText("\n")
        catat("chat \(t)")
        jeda(0.6)
    }

    private func tahan(_ label: String, _ detik: Double) {
        let e = app.descendants(matching: .any)[label].firstMatch
        guard ada(e, label, 4) else { return }
        catat("tahan \(label) \(e.frame)")
        titik(e.frame.midX, e.frame.midY).press(forDuration: detik)
    }

    private func joystick(_ dx: CGFloat, _ dy: CGFloat, _ detik: Double) {
        let e = app.descendants(matching: .any)["Joystick gerak"].firstMatch
        guard ada(e, "joystick", 6) else { return }
        let f = e.frame
        titik(f.midX, f.midY).press(forDuration: 0.05, thenDragTo: titik(f.midX + dx * f.width * 0.45, f.midY + dy * f.height * 0.45),
                                    withVelocity: .fast, thenHoldForDuration: detik)
    }

    /// Dari Beranda sampai spawn di Grove Street.
    private func masukServer(fotoAwal: Bool) -> Bool {
        ketuk(tombol("Server"), "tab server"); jeda(1)
        ketuk(tombol("Favorit"), "tab favorit"); jeda(3)
        let baris = app.buttons.matching(NSPredicate(format: "label CONTAINS '10.77.7.7:7777'")).firstMatch
        if !baris.waitForExistence(timeout: 4) {
            ketuk(tombol("Tambah server"), "tambah server"); jeda(1)
            isi(app.textFields.element(boundBy: 0), lain + "\n")
            ketuk(tombol("Simpan"), "simpan server"); jeda(3)
        }
        ketuk(baris, "baris server uji"); jeda(3)
        if fotoAwal { foto("server_detail") }
        let kolom = app.textFields.firstMatch
        if (kolom.value as? String) != nama { isi(kolom, nama + "\n"); jeda(0.5) }
        ketuk(tombol("Masuk"), "masuk")
        for i in 1...(fotoAwal ? 6 : 1) { jeda(0.6); if fotoAwal { foto("muat_\(i)") } }
        if tombol("Main tanpa kota").exists { ketuk(tombol("Main tanpa kota"), "main tanpa kota") }
        return login(fotoAwal: fotoAwal)
    }

    /// Lewat tombol besar di Beranda, seperti pemain CLRP. Alamat server resmi sudah dialihkan ke server tes.
    private func masukDariBeranda() -> Bool {
        ketuk(tombol("Main sekarang"), "main sekarang"); jeda(1.5)
        if tombol("Main tanpa kota").exists { ketuk(tombol("Main tanpa kota"), "main tanpa kota") }
        return login(fotoAwal: false)
    }

    private func login(fotoAwal: Bool) -> Bool {
        let sandi = app.secureTextFields.firstMatch
        // sesudah aplikasi ditutup paksa, server masih menganggap nama ini online sebentar
        for _ in 0..<12 where !sandi.waitForExistence(timeout: 5) {
            if tombol("Sambung lagi").exists { catat("nama masih online, sambung lagi"); jeda(4); ketuk(tombol("Sambung lagi"), "sambung lagi", wajib: false) }
        }
        guard ada(sandi, "dialog login", 5) else { return false }
        jeda(1.5)
        if fotoAwal {
            foto("login")
            sandi.typeText("salah"); foto("login_diisi"); sandi.typeText("\n"); jeda(1.5); foto("login_salah")
        }
        ada(sandi, "dialog login lagi", 10)
        jeda(0.6)
        sandi.typeText("rahasia\n")
        let karakter = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Zayn_Benyek'")).firstMatch
        guard ada(karakter, "pilih karakter", 10) else { return false }
        jeda(1); if fotoAwal { foto("karakter") }
        ketuk(karakter, "Zayn_Benyek"); ketuk(tombol("Pilih"), "pilih"); jeda(1.2)
        if fotoAwal { foto("aturan") }
        ketuk(tombol("Setuju"), "setuju")
        ada(app.descendants(matching: .any)["Joystick gerak"].firstMatch, "joystick sesudah spawn", 25)
        return ada(tombol("Menu jeda"), "spawn", 5)
    }

    func test3_Main() {
        buka()
        guard masukServer(fotoAwal: true) else { return }
        for i in 1...5 { foto("spawn_\(i)"); jeda(2) }

        joystick(0, -1, 2.5); foto("jalan_maju")
        joystick(1, 0, 1.2); foto("jalan_kanan")
        geser(0.55, 0.5, 0.3, 0.5); jeda(0.5); foto("kamera_putar")
        ketuk(tombol("Lompat"), "lompat"); jeda(0.25); foto("lompat")
        ketuk(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ganti senjata'")).firstMatch, "ganti senjata"); jeda(0.5); foto("senjata")
        tahan("Tembak", 1.2); foto("tembak")

        chat("halo semua, ini uji client iOS", fotoSaatMengetik: "chat_ketik"); jeda(1); foto("chat_terkirim")
        chat("/bantuan"); foto("bantuan")
        chat("/kabar"); chat("/bubble"); jeda(1); foto("kabar_bubble")

        chat("/dlg0"); jeda(1); foto("dialog_pesan"); ketuk(tombol("Oke"), "oke"); jeda(0.6)
        chat("/dlg1"); jeda(1.6); foto("dialog_isian")
        app.textFields.firstMatch.typeText("081234567"); foto("dialog_isian_diisi"); ketuk(tombol("Telepon"), "telepon"); jeda(0.6)
        chat("/dlg2"); jeda(1); foto("dialog_daftar")
        ketuk(tombol("Barang nomor 3"), "barang 3"); foto("dialog_daftar_pilih"); ketuk(tombol("Pakai"), "pakai"); jeda(0.6)
        chat("/dlg4"); jeda(1); foto("dialog_tab"); ketuk(tombol("Tutup"), "tutup garasi"); jeda(0.6)

        chat("/toko"); jeda(1.2); foto("menu_toko")
        ketuk(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Roti'")).firstMatch, "roti"); jeda(0.6)
        chat("/pilih"); jeda(2); foto("pilih_textdraw")
        let s = ukuran
        titik(s.width * 240 / 640, s.height * 215 / 448).tap(); jeda(1); foto("pilih_selesai")
        if tombol("Tutup").exists { ketuk(tombol("Tutup"), "tutup pilihan") }
        // HP dari server: puluhan textdraw kecil, ikonnya harus bisa ditekan dengan jari
        chat("/hp"); jeda(1.5); foto("hp_server")
        titik(s.width * 454 / 640, s.height * 240 / 448).tap(); jeda(1); foto("hp_sms")
        if tombol("Tutup").exists { ketuk(tombol("Tutup"), "tutup hp") }

        chat("/malam"); jeda(1.5); foto("malam"); chat("/siang")
        chat("/radio"); jeda(6); chat("/diam"); chat("/lagu"); jeda(4); chat("/diam")
        chat("/nonton"); jeda(3); foto("nonton_1"); jeda(3); foto("nonton_2")
        ada(app.descendants(matching: .any)["Joystick gerak"].firstMatch, "kembali dari menonton", 20); jeda(1); foto("nonton_selesai")
    }

    func test4_Kendaraan() {
        buka(["-last_server", resmi])
        guard masukDariBeranda() else { return }
        jeda(4)
        if ada(tombol("Naik dan menyetir"), "tombol naik", 6, wajib: false) { foto("dekat_mobil") }
        chat("/mobil")
        guard ada(app.descendants(matching: .any)["Gas"].firstMatch, "di mobil", 10) else { return }
        jeda(1); foto("mobil")
        tahan("Gas", 2.5); foto("mobil_gas")
        tahan("Belok kiri", 0.8); tahan("Gas", 1.5); foto("mobil_belok")
        tahan("Rem dan mundur", 2); foto("mobil_rem")
        ketuk(tombol("Nyalakan lampu"), "lampu"); tahan("Klakson", 0.6); foto("mobil_lampu")
        ketuk(tombol("Turun dari kendaraan"), "turun"); jeda(1.5); foto("turun")
        ketuk(tombol("Naik dan menyetir"), "naik lagi", 6, wajib: false); jeda(1.5); foto("naik_lagi")
        ketuk(tombol("Turun dari kendaraan"), "turun lagi", 5, wajib: false); jeda(1)

        chat("/heli"); jeda(2); foto("heli")
        tahan("Naikkan ketinggian", 3); foto("heli_naik")
        joystick(0, -1, 2); foto("heli_maju")
        chat("/pusat"); jeda(9); foto("pusat_kota")
        joystick(0, -1, 3); jeda(2); foto("pusat_kota_jalan")
        chat("/toko247"); jeda(6); foto("interior_toko")
        chat("/rumah"); jeda(5); foto("interior_rumah")
        chat("/pulang"); jeda(6); foto("pulang")
        chat("/mati"); jeda(1.2); foto("tewas"); jeda(6); foto("hidup_lagi")
    }

    func test5_Menu() {
        buka()
        guard masukServer(fotoAwal: false) else { return }
        jeda(3)
        ketuk(app.descendants(matching: .any)["Radar, ketuk untuk membuka peta"].firstMatch, "radar"); jeda(4); foto("peta")
        geser(0.6, 0.6, 0.45, 0.5); titik(ukuran.width * 0.6, ukuran.height * 0.4).tap(); jeda(1); foto("peta_tanda")
        ketuk(tombol("Seluruh kota"), "seluruh kota"); jeda(1.5); foto("peta_semua")
        ketuk(tombol("Kembali"), "tutup peta"); jeda(1.2); foto("sesudah_peta")

        ketuk(tombol("Menu jeda"), "menu jeda"); jeda(1.5); foto("jeda")
        ketuk(tombol("Pemain online"), "pemain online"); jeda(1.5); foto("pemain")
        ketuk(tombol("Tutup"), "tutup pemain"); jeda(0.8)
        ketuk(tombol("Pengaturan"), "pengaturan game"); jeda(1.8); foto("pengaturan_game")
        ketuk(tombol("Tutup"), "tutup pengaturan"); jeda(1.2)
        ketuk(tombol("Lapor bug"), "lapor bug"); jeda(1.8); foto("bug_game")
        ketuk(tombol("Tutup"), "tutup bug"); jeda(1.2)
        ketuk(tombol("Log koneksi"), "log koneksi"); jeda(1.2); foto("log")
        ketuk(tombol("Tutup"), "tutup log"); jeda(0.8)
        ketuk(tombol("Lanjutkan main"), "lanjut main"); jeda(1); foto("lanjut")
        for k in ["ALT", "Y", "N", "H", "C", "2"] { ketuk(tombol(k), "kunci \(k)", 3, wajib: false) }
        ketuk(tombol("TAB"), "kunci TAB", 3, wajib: false); jeda(1.2); foto("tab")
        ketuk(tombol("Tutup"), "tutup tab", 3, wajib: false)

        // pindah aplikasi sebentar lalu kembali
        XCUIDevice.shared.press(.home); jeda(4); app.activate(); jeda(3); foto("kembali_ke_app")

        ketuk(tombol("Menu jeda"), "menu jeda"); jeda(1)
        ketuk(tombol("Keluar dari game"), "keluar"); jeda(1); foto("tanya_keluar")
        ketuk(tombol("Keluar"), "ya keluar"); jeda(2.5); foto("kembali_launcher")
        ada(tombol("Beranda"), "launcher sesudah main", 8)
    }

    // MARK: 4. HP dalam game

    /// Baris daftar di HP; namanya digabung dengan keterangannya.
    private func barisHp(_ isi: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", isi)).firstMatch }

    /// Garis beranda HP sampai layar utamanya tampil.
    private func hpUtama() {
        if tombol("Layar utama HP").exists { ketuk(tombol("Layar utama HP"), "ke layar utama hp") }
        ada(tombol("Aplikasi Kontak"), "layar utama hp", 5); jeda(0.8)
    }

    private func bukaHp() -> Bool {
        chat("/hp")
        return ada(tombol("Aplikasi Kontak"), "HP terbuka", 8)
    }

    func test7_Hp() {
        buka(["-last_server", resmi])
        guard masukDariBeranda() else { return }
        jeda(3)
        guard bukaHp() else { return }
        jeda(1.2); foto("hp_utama")

        // kontak: halaman server dibaca, lalu tambah sendiri
        ketuk(tombol("Aplikasi Kontak"), "app kontak"); jeda(0.8); foto("hp_kontak_kosong")
        ketuk(tombol("Kontak di HP server"), "kontak server"); jeda(1.6); foto("hp_kontak_server")
        ketuk(tombol("Kembali di HP"), "kembali"); jeda(0.8)
        ketuk(tombol("Tambah kontak"), "tambah kontak"); jeda(0.8)
        isi(app.textFields["Nama"].firstMatch, "Ibu Kos"); foto("hp_kontak_baru")
        app.textFields["Nama"].firstMatch.typeText("\n"); jeda(0.6)
        app.textFields["Nomor"].firstMatch.typeText("7788\n"); jeda(1.2); foto("hp_kontak")

        // SMS: terkirim, dibalas, dan nomor yang tidak aktif
        ketuk(barisHp("Renbork"), "kontak Renbork"); jeda(0.8); foto("hp_orang")
        ketuk(tombol("Pesan"), "tulis pesan"); jeda(0.8)
        isi(app.textFields["Ketik pesan"].firstMatch, "bang jemput di Grove ya"); foto("hp_sms_ketik")
        ketuk(tombol("Kirim"), "kirim sms"); jeda(1.2); foto("hp_sms_terkirim")
        ada(app.staticTexts["siap, aku meluncur ke sana"], "balasan sms", 8); foto("hp_sms_balasan")
        ketuk(tombol("Kembali di HP"), "kembali"); jeda(0.8); hpUtama()
        ketuk(tombol("Aplikasi Kontak"), "app kontak"); jeda(0.8)
        ketuk(barisHp("Ibu Kos"), "kontak Ibu Kos"); jeda(0.7); ketuk(tombol("Pesan"), "tulis pesan"); jeda(0.8)
        isi(app.textFields["Ketik pesan"].firstMatch, "bu, saya telat bayar\n"); jeda(1.5); foto("hp_sms_gagal")
        ketuk(tombol("Kembali di HP"), "kembali"); jeda(0.8); hpUtama()
        ketuk(tombol("Aplikasi Pesan"), "app pesan"); jeda(0.8); foto("hp_pesan"); hpUtama()

        // telepon keluar sampai bicara
        ketuk(tombol("Aplikasi Telepon"), "app telepon"); jeda(0.8)
        for a in ["1", "6", "0", "5"] { ketuk(tombol("Angka \(a)"), "angka \(a)") }
        foto("hp_telepon")
        ketuk(tombol("Panggil"), "panggil"); jeda(1.5); foto("hp_memanggil")
        if ada(app.textFields["Ketik untuk bicara"].firstMatch, "telepon tersambung", 12) {
            jeda(0.6); foto("hp_tersambung")
            isi(app.textFields["Ketik untuk bicara"].firstMatch, "halo bang, ini Zayn\n"); jeda(1.2); foto("hp_bicara")
        }
        ketuk(tombol("Tutup telepon"), "tutup telepon"); jeda(0.6); foto("hp_telepon_selesai"); jeda(2)
        hpUtama()
        ketuk(tombol("Aplikasi Telepon"), "app telepon"); jeda(0.6)
        geser(0.8, 0.8, 0.8, 0.35, tahan: 0.1); jeda(0.8); foto("hp_layanan")
        ketuk(barisHp("Polisi"), "telepon polisi"); jeda(1.5); foto("hp_polisi")
        ada(app.staticTexts["polisi di sini, ada apa?"], "polisi menerima", 10); foto("hp_polisi_tersambung")
        ketuk(tombol("Tutup telepon"), "tutup telepon"); jeda(2.6); hpUtama()

        // aplikasi yang isinya dari server
        ketuk(tombol("Aplikasi GPS"), "app gps"); jeda(1.5); foto("hp_gps")
        ketuk(barisHp("Pekerjaan"), "gps pekerjaan"); jeda(0.8); hpUtama()
        ketuk(tombol("Aplikasi Bank"), "app bank"); jeda(1.5); foto("hp_bank")
        ketuk(barisHp("Cek saldo"), "cek saldo"); jeda(1.2); foto("hp_saldo")
        ketuk(tombol("Oke"), "oke saldo"); jeda(0.8); hpUtama()
        ketuk(tombol("Aplikasi Iklan"), "app iklan"); jeda(1.6); foto("hp_iklan")
        ketuk(tombol("Halaman selanjutnya"), "iklan berikutnya", 4, wajib: false); jeda(1); foto("hp_iklan_2"); hpUtama()
        ketuk(tombol("Aplikasi Kamera"), "app kamera"); jeda(1.5); foto("hp_kamera"); hpUtama()

        // daya
        ketuk(tombol("Tombol daya HP"), "tombol daya"); jeda(1.2); foto("hp_mati")
        ketuk(tombol("Nyalakan"), "nyalakan"); jeda(1.2); foto("hp_nyala")
        ketuk(tombol("Tutup HP"), "tutup hp"); jeda(1.8); foto("hp_tertutup")
        XCTAssertFalse(tombol("Aplikasi Kontak").exists, "HP tidak tertutup")

        // kabar saat HP tertutup: SMS dari nomor baru, telepon masuk, panggilan warga
        chat("/disms"); jeda(0.8); foto("hp_kabar_sms")
        ketuk(barisHp("motornya masih dijual"), "kabar sms", 4); jeda(1.2); foto("hp_nomor_baru")
        ketuk(tombol("Kembali di HP"), "kembali"); jeda(0.7); ketuk(tombol("Tutup HP"), "tutup hp"); jeda(1.2)
        chat("/ditelepon"); jeda(0.8); foto("hp_telepon_masuk")
        ketuk(tombol("Angkat"), "angkat", 4); jeda(1.8); foto("hp_diangkat")
        ketuk(tombol("Tutup telepon"), "tutup telepon"); jeda(3); foto("hp_sesudah_telepon")
        chat("/warga"); jeda(0.8); foto("hp_warga")
        ketuk(tombol("Terima"), "terima warga", 4); jeda(1.8); foto("hp_warga_diterima")
        ketuk(tombol("Tutup telepon"), "tutup telepon"); jeda(3)

        // pindah ke HP bawaan server, lalu tutup
        guard bukaHp() else { return }
        jeda(1); ketuk(tombol("Aplikasi HP server"), "pakai hp server"); jeda(1.2); foto("hp_server_asli")
        ketuk(tombol("Tutup"), "tutup hp server", 4); jeda(1.5); foto("hp_server_tertutup")
        ada(app.descendants(matching: .any)["Joystick gerak"].firstMatch, "kendali sesudah hp", 5)
    }

    // MARK: 5. Server mati

    func test6_ServerMati() {
        buka()
        ketuk(tombol("Server"), "tab server"); ketuk(tombol("Favorit"), "tab favorit"); jeda(1)
        ketuk(tombol("Tambah server"), "tambah server"); jeda(1)
        isi(app.textFields.element(boundBy: 0), "10.77.7.7:7999\n")
        ketuk(tombol("Simpan"), "simpan"); jeda(3.5); foto("server_mati_baris")
        ketuk(app.buttons.matching(NSPredicate(format: "label CONTAINS '10.77.7.7:7999'")).firstMatch, "baris mati"); jeda(3); foto("server_mati_detail")
        ketuk(tombol("Masuk"), "masuk"); jeda(2)
        if tombol("Main tanpa kota").exists { ketuk(tombol("Main tanpa kota"), "main tanpa kota") }
        if ada(tombol("Sambung lagi"), "kartu gagal", 90) {
            jeda(1); foto("server_mati_kartu")
            ketuk(tombol("Kembali"), "kembali"); jeda(2); foto("server_mati_kembali")
        }
    }
}
