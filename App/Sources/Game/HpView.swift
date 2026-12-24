import SwiftUI

// Tampilan HP CLRP (isi dan cara kerjanya di HpModel.swift), sama dengan HP di client Android.

private enum WarnaHp {
    static let latar = Color(hex: 0x0A0F24)
    static let kartu = Color(hex: 0x141B3A)
    static let redup = Color(hex: 0xAEB8DC)
    static let emas = Color(hex: 0xFFC93D)
    static let hijau = Color(hex: 0x27C46B)
    static let hijauMuda = Color(hex: 0x7BE495)
    static let merah = Color(hex: 0xE0263A)
    static let gelap = Color(hex: 0x04160D)
    static let cyan = Color(hex: 0x00D5F0)
    static let tombol = Color(hex: 0x222D5C)
    static let kotak = Color(hex: 0x1C2549)
    static let kita = Color(hex: 0x0B6F57)
    static let dia = Color(hex: 0x1F2A55)
    static let avatar: [UInt32] = [0xFFC93D, 0x5FD9FF, 0xFF9AC1, 0x7BE495, 0xFFB072, 0xC1A4FF]
}

private enum JamHp {
    private static func buat(_ pola: String) -> DateFormatter { let f = DateFormatter(); f.locale = Locale(identifier: "id_ID"); f.dateFormat = pola; return f }
    private static let jam = buat("HH.mm"), hari = buat("EEEE, d MMMM"), tanggal = buat("d MMM")
    static func pukul(_ t: Date) -> String { jam.string(from: t) }
    static func lengkap(_ t: Date) -> String { hari.string(from: t) }
    static func kapan(_ t: Date) -> String { Date().timeIntervalSince(t) < 20 * 3600 ? pukul(t) : tanggal.string(from: t) }
}

/// Papan ketik terbuka di posisi mendatar: ruangnya tinggal sedikit, kepala halaman dirapatkan.
private struct SempitKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var hpSempit: Bool {
        get { self[SempitKey.self] }
        set { self[SempitKey.self] = newValue }
    }
}

// MARK: lapisan HP di atas permainan

/// HP di kanan layar, dan kabar kecil (SMS, telepon, panggilan warga) di atas bagian yang tidak tertutup HP.
struct LapisanHp: View {
    @ObservedObject var hp: HpModel

    var body: some View {
        GeometryReader { g in
            // lebar mengikuti tinggi layar tanpa papan ketik, supaya HP tidak menyempit saat mengetik
            let layar = min(UIScreen.main.bounds.width, UIScreen.main.bounds.height)
            let lebar = min(max(300, layar - 33) * 0.68, layar > 600 ? 330 : 272)
            let tinggi = min(max(130, g.size.height - 12), lebar * 2.05)
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 6) {
                    kabar
                    if let t = hp.info { InfoHp(teks: t).transition(.opacity) }
                }
                .padding(.top, 6)
                .frame(maxWidth: .infinity, alignment: .top)
                if hp.terbuka {
                    BadanHp(hp: hp, sempit: g.size.height < 270)
                        .frame(width: lebar + 14, height: tinggi)
                        .padding(.trailing, 6)
                        .frame(height: g.size.height, alignment: g.size.height > tinggi + 60 ? .bottom : .center)
                        .transition(.move(edge: .bottom))
                }
            }
            .animation(Komik.ringan ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: hp.terbuka)
            .animation(Komik.ringan ? nil : .easeOut(duration: 0.2), value: hp.banner)
            .animation(Komik.ringan ? nil : .easeOut(duration: 0.2), value: hp.minta)
        }
    }

    @ViewBuilder private var kabar: some View {
        if let t = hp.tel, !(hp.terbuka && hp.hal == .panggilan) {
            PilTelepon(hp: hp, t: t).transition(.move(edge: .top).combined(with: .opacity))
        } else if let m = hp.minta {
            PilWarga(hp: hp, m: m).transition(.move(edge: .top).combined(with: .opacity))
        }
        if let b = hp.banner {
            Button { hp.tekanBanner(b) } label: {
                HStack(spacing: 10) {
                    Avatar(nama: b.nama, kunci: b.kunci, ukuran: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(b.judul).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                        Text(b.teks).font(.system(size: 13)).foregroundColor(WarnaHp.redup)
                    }
                    .lineLimit(1)
                }
                .kotakKabar()
            }
            .buttonStyle(GayaTekan())
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

private extension View {
    func kotakKabar() -> some View {
        padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 20).fill(WarnaHp.kartu.opacity(0.96)))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Komik.tinta, lineWidth: 1.5))
    }
}

private struct InfoHp: View {
    var teks: String
    var body: some View {
        Text(teks).font(.system(size: 13, weight: .medium)).foregroundColor(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 15).fill(Color(hex: 0x050816, alpha: 0.86)))
            .padding(.horizontal, 10)
    }
}

/// Telepon berlangsung tapi halamannya tidak terlihat: angkat / tolak, atau ketuk untuk kembali.
private struct PilTelepon: View {
    @ObservedObject var hp: HpModel
    var t: PanggilanHp

    var body: some View {
        let nama = hp.namaTelp(t)
        let dering = t.masuk && t.tahap == .berdering
        HStack(spacing: 8) {
            Button { hp.bukaPanggilan() } label: {
                HStack(spacing: 10) {
                    Avatar(nama: nama, kunci: t.no, ukuran: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nama).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                        TimelineView(.periodic(from: .now, by: 0.5)) { c in
                            Text(hp.statusTelp(t, c.date)).font(.system(size: 13)).foregroundColor(WarnaHp.hijauMuda)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Telepon \(nama)")
            if dering && !t.diangkat {
                TombolBundar(ikon: "phone.fill", nama: "Angkat", latar: WarnaHp.hijau, warna: WarnaHp.gelap, sisi: 42) { hp.angkat() }
            }
            TombolBundar(ikon: "phone.down.fill", nama: dering ? "Tolak" : "Tutup telepon", latar: WarnaHp.merah, warna: .white, sisi: 42) { hp.tutupTelepon() }
        }
        .fixedSize(horizontal: true, vertical: false)
        .kotakKabar()
    }
}

/// Warga menelepon layanan tempat kita bertugas.
private struct PilWarga: View {
    @ObservedObject var hp: HpModel
    var m: HpModel.Permintaan

    var body: some View {
        HStack(spacing: 8) {
            Avatar(nama: m.nama, kunci: m.nama, ukuran: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(m.nama.replacingOccurrences(of: "_", with: " ")) (ID \(m.id))").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                Text(m.perihal).font(.system(size: 13)).foregroundColor(WarnaHp.emas)
            }
            .lineLimit(1)
            .frame(maxWidth: 190, alignment: .leading)
            TombolBesar(judul: "Terima", latar: WarnaHp.hijau, warna: WarnaHp.gelap, tinggi: 40) { hp.terima(m) }.frame(width: 84)
            TombolBesar(judul: "Nanti", tinggi: 40) { hp.tundaMinta() }.frame(width: 70)
        }
        .fixedSize(horizontal: true, vertical: false)
        .kotakKabar()
    }
}

// MARK: badan HP

private struct BadanHp: View {
    @ObservedObject var hp: HpModel
    var sempit: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // tombol daya di sisi kanan
            Button { Getar.ringan(); hp.tekanDaya() } label: {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x55629A)).frame(width: 6, height: 46)
                    .frame(width: 30, height: 66, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: 6, y: sempit ? 24 : 74)
            .accessibilityLabel("Tombol daya HP")
            rangka.padding(.trailing, 14)
        }
    }

    private var rangka: some View {
        ZStack {
            WarnaHp.latar
            if hp.mati { LayarMati(hp: hp) } else {
                halaman
                    .id(hp.tumpuk.last?.id)
                    .transition(Komik.ringan ? .identity : .scale(scale: 0.9).combined(with: .opacity))
            }
            VStack(spacing: 0) {
                if !sempit { bilahStatus }
                Spacer(minLength: 0)
                beranda
            }
        }
        .animation(Komik.ringan ? nil : .easeOut(duration: 0.18), value: hp.tumpuk.last?.id)
        .environment(\.hpSempit, sempit)
        .clipShape(RoundedRectangle(cornerRadius: sempit ? 18 : 28))
        .padding(sempit ? 5 : 8)
        .background(RoundedRectangle(cornerRadius: sempit ? 22 : 35).fill(Komik.tinta))
        .overlay(RoundedRectangle(cornerRadius: sempit ? 22 : 35).stroke(Color(hex: 0x3A4570), lineWidth: 2))
    }

    private var bilahStatus: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 10)) { c in Text(JamHp.pukul(c.date)) }
            Spacer()
            Text("CLRP 4G")
        }
        .font(BenyekFont.condensed(13)).foregroundColor(.white)
        .opacity(hp.mati ? 0 : 1)
        .padding(.horizontal, 17).padding(.top, 5)
        .overlay(Capsule().fill(.black).frame(width: 62, height: 17).padding(.top, 6), alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Garis beranda: ke layar utama; dari layar utama = tutup HP.
    private var beranda: some View {
        Button { Getar.ringan(); hp.keUtama() } label: {
            Capsule().fill(.white).frame(width: 84, height: 4)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity).frame(height: sempit ? 16 : 22, alignment: .bottom)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hp.tumpuk.count > 1 ? "Layar utama HP" : "Tutup HP")
    }

    @ViewBuilder private var halaman: some View {
        switch hp.hal {
        case .utama: LayarUtama(hp: hp)
        case .pesan: DaftarPesan(hp: hp)
        case .chat(let no): HalamanChat(hp: hp, no: no)
        case .kontak: DaftarKontak(hp: hp)
        case .orang(let no): HalamanOrang(hp: hp, no: no)
        case .tambah(let no): HalamanTambah(hp: hp, no: no)
        case .telepon: HalamanTelepon(hp: hp)
        case .panggilan: HalamanPanggilan(hp: hp)
        case .lokasi(let no): HalamanLokasi(hp: hp, no: no)
        case .sosial:
            HalamanHp(judul: "Sosial", mundur: hp.kembali) {
                Text("Segera hadir").font(BenyekFont.condensedItalic(26)).foregroundColor(.white).frame(maxWidth: .infinity).frame(height: 180)
            }
        case .server(_, let judul): HalamanServer(hp: hp, judul: judul)
        case .dialog(let d): HalamanDialog(hp: hp, d: d)
        case .tunggu(let judul):
            HalamanHp(judul: judul, mundur: hp.kembali) {
                Text("Menunggu server…").font(.system(size: 15)).foregroundColor(WarnaHp.redup).frame(maxWidth: .infinity).frame(height: 120)
            }
        }
    }
}

private struct LayarMati: View {
    @ObservedObject var hp: HpModel
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "power").font(.system(size: 40, weight: .semibold)).foregroundColor(WarnaHp.redup)
            Text("HP mati").font(BenyekFont.condensedItalic(24)).foregroundColor(.white)
            Text("Nyalakan untuk memakai SMS dan telepon lagi.").font(.system(size: 13)).foregroundColor(WarnaHp.redup).multilineTextAlignment(.center)
            TombolBesar(judul: "Nyalakan", latar: WarnaHp.hijau, warna: WarnaHp.gelap, tinggi: 46) { hp.tekanDaya() }.padding(.top, 10)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x020308))
    }
}

// MARK: layar utama

private struct LayarUtama: View {
    @ObservedObject var hp: HpModel

    private struct Aplikasi: Identifiable {
        var id: String { nama }
        var nama: String, ikon: String, warna: UInt32
        var buka: () -> Void
    }

    private var aplikasi: [Aplikasi] {
        [Aplikasi(nama: "Kontak", ikon: "person.fill", warna: 0xFF9F33) { hp.dorong(.kontak) },
         Aplikasi(nama: "Telepon", ikon: "phone.fill", warna: 0x27C46B) { hp.nomor = ""; hp.dorong(.telepon) },
         Aplikasi(nama: "Pesan", ikon: "message.fill", warna: 0x17B890) { hp.dorong(.pesan) },
         Aplikasi(nama: "Kamera", ikon: "camera.fill", warna: 0xDFE5F7) { hp.aplikasi("KAMERA", "Kamera") },
         Aplikasi(nama: "Bank", ikon: "building.columns.fill", warna: 0xFFC93D) { hp.aplikasi("BANK", "Bank") },
         Aplikasi(nama: "GPS", ikon: "mappin.and.ellipse", warna: 0xFF5F6E) { hp.aplikasi("GPS", "GPS") },
         Aplikasi(nama: "Iklan", ikon: "megaphone.fill", warna: 0xFF7A3D) { hp.aplikasi("ADS", "Iklan", halamanServer: true) },
         Aplikasi(nama: "Live", ikon: "dot.radiowaves.left.and.right", warna: 0xB76BFF) { hp.aplikasi("LIVE", "Live") },
         Aplikasi(nama: "Browser", ikon: "globe", warna: 0x49A6FF) { hp.aplikasi("CHROME", "Browser", halamanServer: true) },
         Aplikasi(nama: "Sosial", ikon: "person.2.fill", warna: 0x7C88B8) { hp.dorong(.sosial) },
         Aplikasi(nama: "HP server", ikon: "iphone", warna: 0x39456F) { hp.keServer() }]
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                Image("k_latar").resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height, alignment: .leading).clipped()
                    .allowsHitTesting(false)   // bagian yang terpotong tetap menangkap sentuhan, termasuk di atas tombol daya
                LinearGradient(colors: [Color(hex: 0x0A0F24, alpha: 0.25), Color(hex: 0x0A0F24, alpha: 0.85)], startPoint: .top, endPoint: .bottom)
                VStack(spacing: 0) {
                    TimelineView(.periodic(from: .now, by: 5)) { c in
                        VStack(spacing: 0) {
                            Text(JamHp.pukul(c.date)).font(BenyekFont.condensedItalic(40))
                            Text(JamHp.lengkap(c.date)).font(.system(size: 13))
                        }
                    }
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.7), radius: 2, y: 1)
                    Spacer(minLength: 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 8) {
                        ForEach(aplikasi) { a in ikon(a) }
                    }
                }
                .padding(.horizontal, 8).padding(.top, 25).padding(.bottom, 26)
            }
        }
    }

    private func ikon(_ a: Aplikasi) -> some View {
        Button { Getar.ringan(); a.buka() } label: {
            VStack(spacing: 2) {
                Image(systemName: a.ikon).font(.system(size: 20, weight: .bold))
                    .foregroundColor(a.nama == "HP server" ? .white : WarnaHp.latar)
                    .frame(width: 43, height: 43)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: a.warna)))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(WarnaHp.latar, lineWidth: 2))
                    .overlay(lencana(a), alignment: .topTrailing)
                Text(a.nama).font(.system(size: 11.5)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
                    .shadow(color: .black, radius: 1, y: 0.5)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel("Aplikasi \(a.nama)")
    }

    @ViewBuilder private func lencana(_ a: Aplikasi) -> some View {
        if a.nama == "Pesan", let n = hp.kotak?.jumlahBelum, n > 0 { Lencana(n: n).offset(x: 5, y: -4) }
    }
}

// MARK: pesan

private struct DaftarPesan: View {
    @ObservedObject var hp: HpModel
    var body: some View {
        HalamanHp(judul: "Pesan", mundur: hp.kembali, kanan: { TombolKepala(ikon: "plus", nama: "Pesan baru") { hp.dorong(.kontak) } }) {
            let daftar = hp.kotak?.daftar ?? []
            if daftar.isEmpty { Catatan("Belum ada pesan. Tekan + untuk memilih kontak, atau buka Kontak.") }
            if let k = hp.kotak {
                ForEach(daftar, id: \.self) { no in
                    if let akhir = k.isi(no).last {
                        BarisHp(avatar: (k.nama(no), no), judul: k.nama(no), ket: (akhir.keluar && !akhir.telp ? "Kamu: " : "") + akhir.teks,
                                emas: k.nomorBaru(no) ? "Nomor baru" : nil, kanan: JamHp.kapan(akhir.waktu), belum: k.belum(no)) { hp.dorong(.chat(no)) }
                    }
                }
            }
        }
    }
}

private struct HalamanChat: View {
    @ObservedObject var hp: HpModel
    var no: String
    @Environment(\.hpSempit) private var sempit
    @State private var isi = ""
    @FocusState private var fokus: Bool

    var body: some View {
        let nama = hp.kotak?.nama(no) ?? no
        VStack(spacing: 0) {
            Kepala(judul: nama, kecil: nama == no ? "" : no, mundur: hp.kembali) {
                TombolKepala(ikon: "location.fill", nama: "Kirim lokasi") { hp.dorong(.lokasi(no)) }
                TombolKepala(ikon: "phone.fill", nama: "Telepon") { hp.telepon(no) }
            }
            if !sempit, hp.kotak?.nomorBaru(no) == true { nomorBaru }
            DaftarUcapan(jumlah: hp.kotak?.isi(no).count ?? 0) {
                ForEach(hp.kotak?.isi(no) ?? []) { s in
                    if s.telp { catatanTelepon(s) } else { gelembung(s) }
                }
            }
            HStack(spacing: 6) {
                KolomHp(petunjuk: "Ketik pesan", teks: $isi, maks: SmsFormat.maks, fokus: $fokus, kirim: kirim)
                Text("\(SmsFormat.maks - isi.count)").font(.system(size: 12)).foregroundColor(WarnaHp.redup).frame(width: 20)
                TombolBundar(ikon: "paperplane.fill", nama: "Kirim", latar: WarnaHp.hijau, warna: WarnaHp.gelap, sisi: 38, aksi: kirim)
            }
            .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, sempit ? 14 : 24)
            .background(WarnaHp.kartu)
        }
        .onChange(of: fokus) { hp.sedangMenulis = $0 }
        .onDisappear { hp.sedangMenulis = false }
    }

    private func kirim() {
        if hp.kirimSms(no, isi) { isi = ""; Getar.ringan() }
        fokus = true
    }

    private var nomorBaru: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Nomor ini belum ada di kontak.").font(.system(size: 13)).foregroundColor(.white)
            HStack(spacing: 8) {
                TombolBesar(judul: "Simpan", latar: WarnaHp.emas, warna: WarnaHp.latar, tinggi: 36) { hp.dorong(.tambah(no)) }
                TombolBesar(judul: "Blokir", tinggi: 36) {
                    hp.kotak?.blokir(no, true)
                    hp.kotak?.hapusChat(no)
                    hp.kembali()
                    hp.kabarkan("Nomor \(no) diblokir di HP ini")
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(WarnaHp.kotak)
    }

    private func gelembung(_ s: Sms) -> some View {
        let gagal = s.status == .gagal
        return VStack(alignment: .trailing, spacing: 1) {
            Text(s.teks).font(.system(size: 14)).foregroundColor(.white).frame(minWidth: 40, alignment: .leading)
            Text(s.status == .menunggu ? "Mengirim…" : (gagal ? "Gagal, ponsel di luar jangkauan" : JamHp.pukul(s.waktu)))
                .font(.system(size: 11.5)).foregroundColor(gagal ? Color(hex: 0xFFB3BD) : .white.opacity(0.7))
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 13).fill(s.keluar ? WarnaHp.kita : WarnaHp.dia))
        .padding(s.keluar ? .leading : .trailing, 34)
        .frame(maxWidth: .infinity, alignment: s.keluar ? .trailing : .leading)
    }

    /// Catatan panggilan di tengah percakapan; ketuk = telepon lagi.
    private func catatanTelepon(_ s: Sms) -> some View {
        Button { hp.telepon(s.no) } label: {
            HStack(spacing: 7) {
                Image(systemName: "phone.fill").font(.system(size: 13)).foregroundColor(s.status == .gagal ? Color(hex: 0xFF8A97) : WarnaHp.hijauMuda)
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.teks).font(.system(size: 13)).foregroundColor(.white)
                    Text(JamHp.kapan(s.waktu)).font(.system(size: 11.5)).foregroundColor(WarnaHp.redup)
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 13).fill(WarnaHp.kartu))
        }
        .buttonStyle(GayaTekan())
        .frame(maxWidth: .infinity)
        .accessibilityHint("Telepon lagi")
    }
}

/// Daftar ucapan yang menempel di bawah dan selalu bergulir ke yang terbaru.
private struct DaftarUcapan<Isi: View>: View {
    var jumlah: Int
    @ViewBuilder var isi: () -> Isi

    var body: some View {
        GeometryReader { g in
            ScrollViewReader { p in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 5) {
                        Spacer(minLength: 0)
                        isi()
                        Color.clear.frame(height: 1).id("bawah")
                    }
                    .padding(.horizontal, 10).padding(.top, 6)
                    .frame(minHeight: g.size.height)
                }
                .onAppear { p.scrollTo("bawah", anchor: .bottom) }
                .onChange(of: jumlah) { _ in withAnimation(.easeOut(duration: 0.2)) { p.scrollTo("bawah", anchor: .bottom) } }
                .onChange(of: g.size.height) { _ in p.scrollTo("bawah", anchor: .bottom) }
            }
        }
    }
}

// MARK: kontak

private struct DaftarKontak: View {
    @ObservedObject var hp: HpModel
    @State private var cari = ""
    @FocusState private var fokus: Bool

    /// Kontak tersimpan, lalu nomor lain yang pernah berkirim pesan.
    private var orang: [(no: String, nama: String)] {
        guard let k = hp.kotak else { return [] }
        return k.daftarKontak + k.daftar.filter { !k.tersimpan($0) }.map { (no: $0, nama: k.nama($0)) }
    }

    var body: some View {
        HalamanHp(judul: "Kontak", mundur: hp.kembali, kanan: { TombolKepala(ikon: "plus", nama: "Tambah kontak") { hp.dorong(.tambah("")) } }) {
            KolomHp(petunjuk: "Cari nama atau nomor", teks: $cari, maks: 24, fokus: $fokus) { fokus = false }.padding(.top, 4)
            let q = cari.trimmingCharacters(in: .whitespaces).lowercased()
            let semua = orang
            let l = q.isEmpty ? semua : semua.filter { $0.nama.lowercased().contains(q) || $0.no.contains(q) }
            ForEach(l, id: \.no) { o in
                BarisHp(avatar: (o.nama, o.no), judul: o.nama, ket: o.nama == o.no ? "Belum disimpan" : o.no) { hp.dorong(.orang(o.no)) }
            }
            if l.isEmpty { Catatan(semua.isEmpty ? "Belum ada kontak. Tekan + untuk menambah, atau ambil dari HP server di bawah." : "Tidak ada yang cocok.") }
            TombolBesar(judul: "Kontak di HP server") { hp.aplikasi("KONTAK", "Kontak server", halamanServer: true) }.padding(.top, 8)
        }
    }
}

private struct HalamanOrang: View {
    @ObservedObject var hp: HpModel
    var no: String

    var body: some View {
        let nama = hp.kotak?.nama(no) ?? no, ada = hp.kotak?.tersimpan(no) == true
        HalamanHp(judul: "", mundur: hp.kembali, kanan: {
            if ada { TombolKepala(ikon: "trash", nama: "Hapus kontak") { hp.kotak?.hapusKontak(no); hp.kembali() } }
        }) {
            Avatar(nama: nama, kunci: no, ukuran: 74).frame(maxWidth: .infinity)
            Text(nama).font(BenyekFont.condensedItalic(25)).foregroundColor(.white).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            if nama != no { Text(no).font(.system(size: 15)).foregroundColor(WarnaHp.redup).frame(maxWidth: .infinity) }
            HStack(spacing: 7) {
                aksi("phone.fill", "Telepon") { hp.telepon(no) }
                aksi("message.fill", "Pesan") { hp.dorong(.chat(no)) }
                aksi("location.fill", "Lokasi") { hp.dorong(.lokasi(no)) }
            }
            .padding(.top, 8)
            if !ada { TombolBesar(judul: "Simpan ke kontak", latar: WarnaHp.emas, warna: WarnaHp.latar, tinggi: 44) { hp.dorong(.tambah(no)) } }
        }
    }

    private func aksi(_ ikon: String, _ nama: String, _ kerja: @escaping () -> Void) -> some View {
        Button { Getar.ringan(); kerja() } label: {
            VStack(spacing: 4) {
                Image(systemName: ikon).font(.system(size: 19, weight: .semibold))
                Text(nama).font(.system(size: 13))
            }
            .foregroundColor(WarnaHp.cyan)
            .frame(maxWidth: .infinity).frame(height: 60)
            .background(RoundedRectangle(cornerRadius: 13).fill(WarnaHp.kotak))
        }
        .buttonStyle(GayaTekan())
    }
}

private struct HalamanTambah: View {
    @ObservedObject var hp: HpModel
    var no: String
    @State private var nama = ""
    @State private var nomor = ""
    @FocusState private var fokusNama: Bool
    @FocusState private var fokusNomor: Bool

    var body: some View {
        HalamanHp(judul: hp.kotak?.tersimpan(no) == true ? "Ubah kontak" : "Kontak baru", mundur: hp.kembali) {
            KolomHp(petunjuk: "Nama", teks: $nama, maks: 24, fokus: $fokusNama, kapital: .words) { fokusNomor = true }.padding(.top, 6)
            KolomHp(petunjuk: "Nomor", teks: $nomor, maks: 12, fokus: $fokusNomor, angka: true, kirim: simpan)
            TombolBesar(judul: "Simpan", latar: WarnaHp.emas, warna: WarnaHp.latar, tinggi: 46, aksi: simpan)
            Catatan("Kontak ini tersimpan di HP kamu, khusus karakter ini.")
        }
        .onAppear {
            nomor = no
            if let n = hp.kotak?.nama(no), n != no { nama = n }
        }
    }

    private func simpan() {
        let n = nama.trimmingCharacters(in: .whitespaces), a = nomor.filter { "0123456789".contains($0) }
        guard !n.isEmpty, !a.isEmpty else { hp.kabarkan("Isi nama dan nomornya dulu"); return }
        fokusNama = false; fokusNomor = false
        hp.kotak?.simpanKontak(a, n)
        hp.kembali()
    }
}

// MARK: telepon

private struct HalamanTelepon: View {
    @ObservedObject var hp: HpModel

    var body: some View {
        HalamanHp(judul: "Telepon", mundur: hp.kembali) {
            if !hp.permintaan.isEmpty {
                Text("Panggilan warga").font(BenyekFont.condensed(15)).foregroundColor(WarnaHp.emas)
                ForEach(hp.permintaan) { m in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.nama.replacingOccurrences(of: "_", with: " ")).font(.system(size: 14, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                            Text("ID \(m.id), \(JamHp.pukul(m.waktu))").font(.system(size: 12)).foregroundColor(WarnaHp.redup)
                        }
                        Spacer(minLength: 0)
                        TombolBesar(judul: "Terima", latar: WarnaHp.hijau, warna: WarnaHp.gelap, tinggi: 36) { hp.terima(m) }.frame(width: 78)
                    }
                }
            }
            Text(hp.nomor.isEmpty ? " " : hp.nomor).font(BenyekFont.condensed(30)).foregroundColor(.white)
                .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).frame(height: 32)
                .accessibilityLabel(hp.nomor.isEmpty ? "Nomor kosong" : "Nomor \(hp.nomor)")
            ForEach(["123", "456", "789", " 0x"], id: \.self) { baris in
                HStack(spacing: 7) {
                    ForEach(baris.map(String.init), id: \.self) { c in tuts(c) }
                }
            }
            TombolBesar(judul: "Panggil", latar: WarnaHp.hijau, warna: WarnaHp.gelap, tinggi: 40) { hp.telepon(hp.nomor) }.padding(.top, 3)
            Catatan("Nomor layanan")
            ForEach(HpModel.layanan, id: \.no) { l in
                BarisHp(judul: l.nama, kanan: l.no) { hp.telepon(l.no) }
            }
        }
    }

    @ViewBuilder private func tuts(_ c: String) -> some View {
        if c == " " { Color.clear.frame(maxWidth: .infinity).frame(height: 36) } else {
            Button {
                Getar.ringan()
                if c == "x" { hp.nomor = String(hp.nomor.dropLast()) } else if hp.nomor.count < 12 { hp.nomor += c }
            } label: {
                Group {
                    if c == "x" { Image(systemName: "delete.left").font(.system(size: 17, weight: .semibold)) } else { Text(c).font(BenyekFont.condensed(23)) }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 13).fill(WarnaHp.kotak))
            }
            .buttonStyle(GayaTekan())
            .accessibilityLabel(c == "x" ? "Hapus angka" : "Angka \(c)")
        }
    }
}

private struct HalamanPanggilan: View {
    @ObservedObject var hp: HpModel
    @Environment(\.hpSempit) private var sempit
    @State private var isi = ""
    @FocusState private var fokus: Bool

    var body: some View {
        Group {
            if let t = hp.tel ?? hp.telSelesai {
                VStack(spacing: 0) { if t.bisaBicara { bicara(t) } else { dering(t) } }
                    .padding(.horizontal, 12).padding(.top, sempit ? 8 : 28).padding(.bottom, sempit ? 14 : 26)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [Color(hex: 0x142A5E), WarnaHp.latar], startPoint: .top, endPoint: .bottom))
            } else {
                HalamanHp(judul: "Telepon", mundur: hp.kembali) { Catatan("Tidak ada telepon.") }
            }
        }
        .onChange(of: fokus) { hp.sedangMenulis = $0 }
        .onDisappear { hp.sedangMenulis = false }
    }

    private func status(_ t: PanggilanHp) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { c in
            Text(hp.statusTelp(t, c.date)).font(.system(size: 15)).multilineTextAlignment(.center)
                .foregroundColor(t.tahap == .tersambung ? WarnaHp.hijauMuda : WarnaHp.redup)
        }
    }

    @ViewBuilder private func dering(_ t: PanggilanHp) -> some View {
        let nama = hp.namaTelp(t)
        Spacer(minLength: 0)
        Avatar(nama: nama, kunci: t.no, ukuran: 84).napas()
        Text(nama).font(BenyekFont.condensedItalic(26)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 12)
        if !t.no.isEmpty, t.no != nama { Text(t.no).font(.system(size: 14)).foregroundColor(WarnaHp.redup) }
        status(t).padding(.top, 6)
        Spacer(minLength: 0)
        Spacer(minLength: 0)
        if t.tahap == .berdering {
            HStack(spacing: 44) {
                let bisaAngkat = t.masuk && !t.diangkat
                bulat("phone.down.fill", bisaAngkat ? "Tolak" : "Tutup", WarnaHp.merah, .white) { hp.tutupTelepon() }
                if bisaAngkat { bulat("phone.fill", "Angkat", WarnaHp.hijau, WarnaHp.gelap) { hp.angkat() } }
            }
        }
    }

    private func bulat(_ ikon: String, _ nama: String, _ latar: Color, _ warna: Color, _ kerja: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            TombolBundar(ikon: ikon, nama: nama, latar: latar, warna: warna, sisi: 58, aksi: kerja)
            Text(nama).font(.system(size: 13)).foregroundColor(.white).accessibilityHidden(true)
        }
    }

    @ViewBuilder private func bicara(_ t: PanggilanHp) -> some View {
        Text(hp.namaTelp(t)).font(BenyekFont.condensedItalic(23)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
        status(t)
        DaftarUcapan(jumlah: t.ucapan.count) {
            if t.ucapan.isEmpty {
                Text(t.tahap == .tersambung ? "Ketik di bawah untuk bicara."
                     : "Begitu petugas menerima, ketik di bawah untuk bicara. Sebelum itu ucapanmu hanya terdengar orang di sekitarmu.")
                    .font(.system(size: 13)).foregroundColor(WarnaHp.redup).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            ForEach(t.ucapan) { u in
                let aku = u.nama.lowercased() == hp.namaku.lowercased()
                Text(u.teks).font(.system(size: 14)).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 13).fill(aku ? WarnaHp.kita : WarnaHp.dia))
                    .padding(aku ? .leading : .trailing, 34)
                    .frame(maxWidth: .infinity, alignment: aku ? .trailing : .leading)
            }
        }
        HStack(spacing: 6) {
            KolomHp(petunjuk: "Ketik untuk bicara", teks: $isi, maks: TeleponFormat.maks, fokus: $fokus, kirim: kirim)
            TombolBundar(ikon: "paperplane.fill", nama: "Kirim", latar: WarnaHp.hijau, warna: WarnaHp.gelap, sisi: 38, aksi: kirim)
            if sempit { TombolBundar(ikon: "phone.down.fill", nama: "Tutup telepon", latar: WarnaHp.merah, warna: .white, sisi: 38) { hp.tutupTelepon() } }
        }
        .padding(.top, 6)
        if !sempit { TombolBesar(judul: "Tutup telepon", latar: WarnaHp.merah, warna: .white) { hp.tutupTelepon() }.padding(.top, 6) }
    }

    private func kirim() {
        if hp.ucapkan(isi) { isi = "" }
        fokus = true
    }
}

private struct HalamanLokasi: View {
    @ObservedObject var hp: HpModel
    var no: String

    var body: some View {
        HalamanHp(judul: "Kirim lokasi", mundur: hp.kembali) {
            if let o = hp.pemilik(no) {
                Text("\(o.nama.replacingOccurrences(of: "_", with: " ")) sedang online dengan ID \(o.id).").font(.system(size: 15)).foregroundColor(.white).padding(.top, 6)
                TombolBesar(judul: "Kirim lokasiku", latar: WarnaHp.emas, warna: WarnaHp.latar, tinggi: 46) { hp.kirimLokasi(o.id, o.nama) }
            } else {
                Text("\(hp.kotak?.nama(no) ?? no) tidak ada di daftar online. Pilih pemainnya:").font(.system(size: 14)).foregroundColor(.white).padding(.top, 4)
                let online = Array(hp.pemain.prefix(120))
                if online.isEmpty { Catatan("Daftar pemain belum ada. Coba lagi sebentar.") }
                ForEach(online, id: \.id) { p in
                    BarisHp(avatar: ("\(p.id)", "\(p.id)"), judul: p.nama.replacingOccurrences(of: "_", with: " "), ket: "ID \(p.id)") { hp.kirimLokasi(p.id, p.nama) }
                }
            }
        }
    }
}

// MARK: halaman & dialog dari server

private struct HalamanServer: View {
    @ObservedObject var hp: HpModel
    var judul: String

    var body: some View {
        HalamanHp(judul: judul, mundur: hp.kembali) {
            if hp.isiServer.isEmpty { Catatan("Menunggu server…") }
            ForEach(Array(hp.isiServer.enumerated()), id: \.offset) { _, r in
                if let id = r.tombol {
                    BarisHp(judul: rapi(r.teks)) { hp.ketukServer(id) }
                } else {
                    Text(r.teks).font(.system(size: 14)).foregroundColor(.white).padding(.top, 3)
                }
            }
            TombolBesar(judul: "Buka tampilan server") { hp.keServer() }.padding(.top, 10)
        }
    }

    private func rapi(_ t: String) -> String {
        switch t.trimmingCharacters(in: .whitespaces) {
        case "+": return "Tambah"
        case ">", ">>", ">>>": return "Halaman selanjutnya"
        case "<", "<<", "<<<": return "Halaman sebelumnya"
        default: return t
        }
    }
}

private struct HalamanDialog: View {
    @ObservedObject var hp: HpModel
    var d: DialogState
    @State private var isi = ""
    @FocusState private var fokus: Bool

    private func polos(_ s: String) -> String { SampText.stripColors(s).trimmingCharacters(in: .whitespaces) }

    /// Baris daftar; baris kosong di tengah tetap dihitung supaya nomor yang dikirim ke server benar.
    private var baris: [String] {
        var r = d.body.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        while let l = r.last, l.isEmpty { r.removeLast() }
        return r
    }

    var body: some View {
        let judul = polos(d.title)
        HalamanHp(judul: judul.isEmpty ? "Pesan server" : judul, mundur: { hp.balas(d, false) }) {
            switch d.style {
            case 2, 4, 5: daftar
            case 1: isian
            default:
                Text(SampText.colored(d.body.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\t", with: "   "), base: Color(hex: 0xE8ECFA)))
                    .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                tombol { "" }
            }
        }
    }

    @ViewBuilder private var daftar: some View {
        let l = d.style == 5 ? Array(baris.dropFirst()) : baris
        if d.style == 5, let kepala = baris.first {
            Text(polos(kepala.replacingOccurrences(of: "\t", with: "   "))).font(BenyekFont.condensed(13)).foregroundColor(WarnaHp.redup).padding(.top, 4)
        }
        ForEach(Array(l.enumerated()), id: \.offset) { i, s in
            let kolom = s.components(separatedBy: "\t").map(polos)
            BarisHp(avatar: ("\(i + 1)", "\(i)"), judul: kolom[0].isEmpty ? "Pilihan \(i + 1)" : kolom[0],
                    ket: kolom.dropFirst().joined(separator: "  ")) {
                hp.balas(d, true, baris: i, teks: d.style == 2 ? SampText.stripColors(s) : SampText.stripColors(s.components(separatedBy: "\t")[0]))
            }
        }
        if !d.button2.isEmpty { TombolBesar(judul: polos(d.button2)) { hp.balas(d, false) }.padding(.top, 8) }
    }

    @ViewBuilder private var isian: some View {
        let teks = SampText.stripColors(d.body.replacingOccurrences(of: "\r", with: ""))
        let pilihan = HpServer.pilihanBernomor(teks)
        if pilihan.isEmpty {
            Text(teks).font(.system(size: 14)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        } else {
            ForEach(pilihan, id: \.no) { p in
                BarisHp(avatar: (p.no, p.no), judul: p.teks) { hp.balas(d, true, teks: p.no) }
            }
        }
        KolomHp(petunjuk: pilihan.isEmpty ? "Ketik di sini" : "Atau ketik nomornya", teks: $isi, maks: 128, fokus: $fokus, angka: !pilihan.isEmpty) {
            hp.balas(d, true, teks: isi)
        }
        .padding(.top, 6)
        tombol { isi }
    }

    private func tombol(_ teks: @escaping () -> String) -> some View {
        HStack(spacing: 8) {
            if !d.button1.isEmpty { TombolBesar(judul: polos(d.button1), latar: WarnaHp.emas, warna: WarnaHp.latar, tinggi: 44) { hp.balas(d, true, teks: teks()) } }
            if !d.button2.isEmpty { TombolBesar(judul: polos(d.button2), tinggi: 44) { hp.balas(d, false, teks: teks()) } }
        }
        .padding(.top, 8)
    }
}

// MARK: bahan

private struct HalamanHp<Kanan: View, Isi: View>: View {
    var judul: String
    var mundur: () -> Void
    @ViewBuilder var kanan: () -> Kanan
    @ViewBuilder var isi: () -> Isi

    var body: some View {
        VStack(spacing: 0) {
            Kepala(judul: judul, mundur: mundur, kanan: kanan)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) { isi() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.top, 5).padding(.bottom, 30)
            }
        }
    }
}

private extension HalamanHp where Kanan == EmptyView {
    init(judul: String, mundur: @escaping () -> Void, @ViewBuilder isi: @escaping () -> Isi) {
        self.init(judul: judul, mundur: mundur, kanan: { EmptyView() }, isi: isi)
    }
}

private struct Kepala<Kanan: View>: View {
    var judul: String
    var kecil = ""
    var mundur: () -> Void
    @ViewBuilder var kanan: () -> Kanan
    @Environment(\.hpSempit) private var sempit

    var body: some View {
        HStack(spacing: 0) {
            TombolKepala(ikon: "chevron.left", nama: "Kembali di HP", aksi: mundur)
            VStack(alignment: .leading, spacing: 0) {
                Text(judul).font(BenyekFont.condensedItalic(21)).foregroundColor(.white).minimumScaleFactor(0.75)
                if !kecil.isEmpty { Text(kecil).font(.system(size: 12)).foregroundColor(WarnaHp.redup) }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            kanan()
        }
        .frame(height: 40)
        .padding(.horizontal, 4).padding(.top, sempit ? 0 : 25).padding(.bottom, sempit ? 0 : 3)
        .background(WarnaHp.kartu)
    }
}

private struct TombolKepala: View {
    var ikon: String
    var nama: String
    var aksi: () -> Void
    var body: some View {
        Button { Getar.ringan(); aksi() } label: {
            Image(systemName: ikon).font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                .frame(width: 39, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(nama)
    }
}

private struct TombolBundar: View {
    var ikon: String
    var nama: String
    var latar: Color
    var warna: Color
    var sisi: CGFloat
    var aksi: () -> Void
    var body: some View {
        Button { Getar.ringan(); aksi() } label: {
            Image(systemName: ikon).font(.system(size: sisi * 0.42, weight: .semibold)).foregroundColor(warna)
                .frame(width: sisi, height: sisi).background(Circle().fill(latar)).contentShape(Circle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(nama)
    }
}

private struct TombolBesar: View {
    var judul: String
    var latar = WarnaHp.tombol
    var warna = Color.white
    var tinggi: CGFloat = 42
    var aksi: () -> Void
    var body: some View {
        Button { Getar.ringan(); aksi() } label: {
            Text(judul).font(BenyekFont.condensedItalic(18)).foregroundColor(warna).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity).frame(height: tinggi)
                .background(RoundedRectangle(cornerRadius: 13).fill(latar))
                .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
    }
}

private struct Avatar: View {
    var nama: String
    var kunci: String
    var ukuran: CGFloat = 38

    var body: some View {
        let angka = !nama.isEmpty && nama.allSatisfy(\.isNumber)
        // jumlah kode huruf: warnanya tetap sama tiap kali aplikasi dibuka
        let n = kunci.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 100_003 }
        Text(nama.prefix(angka ? 3 : 1).uppercased()).font(BenyekFont.condensed(ukuran * 0.44)).foregroundColor(WarnaHp.latar)
            .frame(width: ukuran, height: ukuran)
            .background(Circle().fill(Color(hex: WarnaHp.avatar[n % WarnaHp.avatar.count])))
            .accessibilityHidden(true)
    }
}

private struct Lencana: View {
    var n: Int
    var warna = WarnaHp.merah
    var tulisan = Color.white
    var body: some View {
        Text("\(n)").font(BenyekFont.condensed(12)).foregroundColor(tulisan)
            .padding(.horizontal, 5).frame(minWidth: 17).frame(height: 17)
            .background(Capsule().fill(warna))
            .accessibilityLabel("\(n) belum dibaca")
    }
}

private struct Catatan: View {
    var teks: String
    init(_ teks: String) { self.teks = teks }
    var body: some View {
        Text(teks).font(.system(size: 13)).foregroundColor(WarnaHp.redup).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
    }
}

private struct BarisHp: View {
    var avatar: (nama: String, kunci: String)?
    var judul: String
    var ket = ""
    var emas: String?
    var kanan: String?
    var belum = 0
    var aksi: () -> Void

    var body: some View {
        Button { Getar.ringan(); aksi() } label: {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if let a = avatar { Avatar(nama: a.nama, kunci: a.kunci, ukuran: 36) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(judul).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                        if let emas { Text(emas).font(.system(size: 12)).foregroundColor(WarnaHp.emas) }
                        if !ket.isEmpty { Text(ket).font(.system(size: 13)).foregroundColor(WarnaHp.redup).lineLimit(1) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        if let kanan { Text(kanan).font(.system(size: 12)).foregroundColor(WarnaHp.redup) }
                        if belum > 0 { Lencana(n: belum, warna: WarnaHp.hijau, tulisan: WarnaHp.gelap) }
                    }
                }
                .frame(minHeight: 44)
                .padding(.vertical, 2)
                Color(hex: 0x222C56).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct KolomHp: View {
    var petunjuk: String
    @Binding var teks: String
    var maks: Int
    var fokus: FocusState<Bool>.Binding
    var angka = false
    var kapital: TextInputAutocapitalization = .sentences
    var kirim: () -> Void

    init(petunjuk: String, teks: Binding<String>, maks: Int, fokus: FocusState<Bool>.Binding, angka: Bool = false,
         kapital: TextInputAutocapitalization = .sentences, kirim: @escaping () -> Void) {
        self.petunjuk = petunjuk; _teks = teks; self.maks = maks; self.fokus = fokus
        self.angka = angka; self.kapital = kapital; self.kirim = kirim
    }

    var body: some View {
        TextField("", text: $teks, prompt: Text(petunjuk).foregroundColor(WarnaHp.redup))
            .focused(fokus)
            .keyboardType(angka ? .numbersAndPunctuation : .default)
            .textInputAutocapitalization(kapital)
            .submitLabel(.send)
            .onSubmit(kirim)
            .onChange(of: teks) { if $0.count > maks { teks = String($0.prefix(maks)) } }
            .font(.system(size: 15)).foregroundColor(.white).tint(WarnaHp.cyan)
            .padding(.horizontal, 14).frame(height: 38)
            .background(Capsule().fill(WarnaHp.tombol))
            .accessibilityLabel(petunjuk)
    }
}
