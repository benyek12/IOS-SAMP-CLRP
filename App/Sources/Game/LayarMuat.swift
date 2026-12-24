import SwiftUI

/// Layar loading: lowrider menyusuri kota dari senja ke malam mengikuti persen, karakter tim bergantian di
/// panel kanan, status sambungan, dan tips. Saat gagal: alasan, saran, dan tombol sambung lagi.
struct LayarMuat: View {
    @EnvironmentObject var session: SampSession
    var nick: String
    /// Alasan putus dari sesi, nil = masih memuat.
    var gagal: String?
    var kembali: () -> Void
    var sambungLagi: () -> Void

    @State private var maju: Double = 0.03
    @State private var tip = 0
    private let detak = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    private let ganti = Timer.publish(every: 6.5, on: .main, in: .common).autoconnect()

    private static let tips = [
        "Ketuk area chat untuk mengetik pesan atau perintah server. Usap chat untuk membaca pesan lama.",
        "Geser layar untuk memutar kamera, cubit untuk mendekat atau menjauh.",
        "Tekan >> di bawah radar untuk tombol SA-MP seperti TAB, ALT, H, Y, dan N.",
        "Saat mengetik, pakai ▲ ▼ untuk memanggil lagi pesan atau perintah yang pernah dikirim.",
        "Ukuran tulisan, jumlah baris chat, dan ukuran tombol bisa diatur dari menu jeda, lalu Pengaturan.",
        "Tombol G untuk naik mobil sebagai penumpang. Ikuti aturan roleplay server ya!",
    ]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let s = min(1.3, max(0.6, h / 540))
            ZStack(alignment: .topLeading) {
                PemandanganMuat(maju: maju, berhenti: gagal != nil)
                kepala(s, w).padding(.leading, w * 0.03 + 8).padding(.top, 12 * s)
                if let gagal {
                    kartuGagal(gagal, s)
                        .frame(width: max(320, w * 0.5))
                        .masuk(-1)
                        .padding(.leading, w * 0.05)
                        .frame(width: w, height: h, alignment: .leading)
                        .offset(y: 34 * s)
                } else {
                    bawah(s)
                        .frame(width: w * 0.56)
                        .padding(.leading, w * 0.03 + 8)
                        .padding(.bottom, 14 * s)
                        .frame(width: w, height: h, alignment: .bottomLeading)
                    // batal kapan saja, supaya pemain tidak terjebak menunggu server yang mati
                    Button(action: kembali) {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left")
                            Text("Batal")
                        }
                        .font(BenyekFont.condensed(17)).foregroundColor(.white)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Miring(k: 7).fill(Color(hex: 0x0B1030, alpha: 0.75)))
                        .overlay(Miring(k: 7).stroke(Komik.tinta, lineWidth: 2))
                    }
                    .buttonStyle(GayaTekan())
                    .padding(.top, 14 * s).padding(.trailing, w * 0.03 + 8)
                    .frame(width: w, alignment: .trailing)
                }
                Text("SAMP CLRP v\(AppInfo.version) · by Benyek Store")
                    .font(BenyekFont.condensed(max(9, 13 * s))).foregroundColor(.white).bayangTinta()
                    .padding(.trailing, w * 0.03).padding(.bottom, 4)
                    .frame(width: w, height: h, alignment: .bottomTrailing)
                    .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onReceive(detak) { _ in
            guard gagal == nil else { return }
            let batas = tahap == 0 ? 0.30 : (tahap == 1 ? 0.58 : 0.94)
            if maju < batas { maju = min(batas, maju + max((batas - maju) * 0.025, 0.0004)) }
        }
        .onReceive(ganti) { _ in withAnimation(.easeInOut(duration: 0.25)) { tip = (tip + 1) % Self.tips.count } }
        .onChange(of: gagal == nil) { mulaiLagi in if mulaiLagi { maju = 0.03 } }
    }

    /// 0 menyambung, 1 masuk ke server, 2 memuat dunia.
    private var tahap: Int {
        switch session.phase {
        case .joined, .spawned: return 2
        default: return session.status.hasPrefix("Tersambung") ? 1 : 0
        }
    }

    private var judulTahap: String {
        switch tahap {
        case 0: return "MENYAMBUNG KE SERVER"
        case 1: return nick.isEmpty ? "MASUK KE SERVER" : "MASUK SEBAGAI \(nick.uppercased())"
        default: return "MEMUAT DUNIA"
        }
    }

    private func kepala(_ s: CGFloat, _ w: CGFloat) -> some View {
        HStack(spacing: 14 * s) {
            Image("clrp_logo").resizable().scaledToFit().frame(height: 118 * s).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6 * s) {
                ChipJudul((session.serverName.isEmpty ? session.server.title : session.serverName).uppercased(), ukuran: 27 * s, baris: 1)
                Text(gagal == nil && !nick.isEmpty ? "\(session.server.key)   ·   Masuk sebagai \(nick)" : session.server.key)
                    .font(BenyekFont.condensed(max(11, 17 * s))).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7).bayangTinta()
            }
            .frame(maxWidth: w * 0.36, alignment: .leading)
        }
    }

    private func bawah(_ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3 * s) {
                    Text(judulTahap).font(BenyekFont.condensedItalic(32 * s)).foregroundColor(.white)
                        .lineLimit(1).minimumScaleFactor(0.6).bayangTinta()
                    Text(session.status.isEmpty ? "Menyiapkan game…" : session.status)
                        .font(.system(size: max(10, 14.5 * s))).foregroundColor(Color(hex: 0xE8ECFA)).lineLimit(1).bayangTinta(2)
                }
                Spacer(minLength: 8)
                Text("\(Int(maju * 100))%").font(BenyekFont.condensedItalic(70 * s)).foregroundColor(Komik.emas)
                    .bayangTinta().monospacedDigit()
            }
            BatangMaju(nilai: maju, tinggi: 14 * s)
                .padding(3)
                .background(Miring(k: 8).fill(Komik.tinta))
                .padding(.top, 4 * s)
            (Text("Tips: ").foregroundColor(Komik.emas).bold() + Text(Self.tips[tip]).foregroundColor(.white))
                .font(.system(size: max(10, 14.5 * s)))
                .lineLimit(2).bayangTinta(2)
                .frame(maxWidth: .infinity, minHeight: 38 * s, alignment: .topLeading)
                .padding(.top, 8 * s)
                .id(tip)
                .transition(.opacity)
        }
    }

    private func kartuGagal(_ alasan: String, _ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 26, weight: .semibold)).foregroundColor(Color(hex: 0xFF8FA6))
                Text(Alasan.judul(alasan)).font(BenyekFont.condensedItalic(24)).foregroundColor(.white)
                    .lineLimit(2).minimumScaleFactor(0.7)
            }
            Text(Alasan.saran(alasan)).font(.system(size: 14)).foregroundColor(Color(hex: 0xE2E7F8))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                TombolGame(judul: "Kembali", ikon: nil, warna: .gelap, tinggi: 46, action: kembali)
                TombolGame(judul: "Sambung lagi", ikon: nil, warna: .emas, tinggi: 46, action: sambungLagi)
            }
            .padding(.top, 6)
        }
        .padding(.leading, 24).padding(.trailing, 22).padding(.vertical, 18)
        .panelGame()
    }
}

/// Alasan putus dari server/jaringan dengan bahasa yang bisa ditindaklanjuti pemain.
enum Alasan {
    static func judul(_ teks: String) -> String {
        let t = teks.lowercased()
        if t.contains("memutus sambungan") { return "Server menutup sambunganmu" }
        if t.contains("penuh") { return "Server sedang penuh" }
        if t.contains("ditolak server") { return "Server menolak sambungan" }
        if t.contains("tidak merespons") || t.contains("timeout") { return "Server tidak merespons" }
        if t.contains("tidak menjawab") { return "Server tidak menjawab" }
        return teks.prefix(1).uppercased() + teks.dropFirst()
    }

    static func saran(_ teks: String) -> String {
        let t = teks.lowercased()
        if t.contains("nama sudah dipakai") { return "Ganti nama di aplikasi, lalu coba sambung lagi." }
        if t.contains("nama tidak valid") { return "Nama hanya boleh \(AppSettings.aturanNama). Ganti nama di aplikasi." }
        if t.contains("versi") { return "Perbarui aplikasi SAMP CLRP, lalu coba lagi." }
        if t.contains("banned") || t.contains("diblokir") { return "Hubungi admin server kalau menurutmu ini keliru." }
        if t.contains("password") { return "Server ini memakai kata sandi atau kata sandinya salah." }
        if t.contains("penuh") { return "Slot server penuh. Tunggu sebentar, lalu coba sambung lagi." }
        if t.contains("memutus sambungan") {
            return "Kalau tadi kamu keluar atau game-mu tertutup, akunmu mungkin masih dianggap online di server. Tunggu sekitar 1 menit, lalu sambung lagi."
        }
        if t.contains("tidak menjawab") { return "Server mungkin sedang mati. Periksa koneksi internetmu, lalu sambung lagi." }
        if t.contains("terputus") || t.contains("timeout") || t.contains("tidak merespons") { return "Periksa koneksi internet, lalu sambung lagi." }
        if t.contains("ditolak") { return "Tunggu sebentar, lalu coba sambung lagi. Kalau terus gagal, hubungi admin server." }
        if t.contains("alamat") { return "Periksa alamat IP dan port server di aplikasi." }
        return "Kembali ke aplikasi, lalu coba sambung lagi."
    }
}

/// Pemandangan bergerak di belakang layar loading.
struct PemandanganMuat: View {
    var maju: Double
    var berhenti: Bool
    @State private var mulai = Date()

    private static let tim = ["tim_zayn", "tim_madam", "tim_neptuna", "tim_ice"]
    private static let nama = ["ZAYN", "MADAM", "NEPTUNA", "ICE"]

    var body: some View {
        let diam = berhenti || Komik.ringan
        TimelineView(.animation(minimumInterval: 1 / 30, paused: diam)) { tl in
            let t = diam ? 0.9 : tl.date.timeIntervalSince(mulai)
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    Canvas { c, sz in Self.kota(&c, sz, t, maju) }
                    mobil(g.size, t)
                    panelTokoh(g.size, t, diam)
                    if berhenti {
                        Komik.tinta.opacity(0.63)
                    } else {
                        LinearGradient(colors: [Komik.tinta.opacity(0), Komik.tinta.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                            .frame(width: g.size.width * 0.66, height: g.size.height * 0.45)
                            .offset(y: g.size.height * 0.55)
                    }
                }
            }
        }
        .background(Komik.tinta)
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: langit, kota, jalan

    private static func kota(_ c: inout GraphicsContext, _ sz: CGSize, _ t: Double, _ m: Double) {
        let w = sz.width, h = sz.height
        let layar = Path(CGRect(origin: .zero, size: sz))
        let atas = CGPoint.zero, dasar = CGPoint(x: 0, y: h)
        c.fill(layar, with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0xFF8A5C), location: 0), .init(color: Color(hex: 0xFFC65A), location: 0.62)]),
                                            startPoint: atas, endPoint: dasar))
        c.drawLayer { l in
            l.opacity = m
            l.fill(layar, with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0x070A2C), location: 0), .init(color: Color(hex: 0x3A1A78), location: 0.58),
                                                                .init(color: Color(hex: 0xC0357F), location: 0.8)]), startPoint: atas, endPoint: dasar))
            for i in 0..<46 {
                let r = h * (0.0022 + 0.0016 * CGFloat(i % 3))
                let p = CGPoint(x: CGFloat((i * 67 + 13) % 101) / 101 * w * 0.72, y: CGFloat((i * 43 + 7) % 97) / 97 * h * 0.5)
                l.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                       with: .color(Color(hex: i % 3 == 0 ? 0xFFE9A8 : 0xFFFFFF).opacity(0.55 + 0.45 * sin(t * 2 + Double(i)))))
            }
        }
        // matahari turun jadi bulan
        let pusat = CGPoint(x: w * 0.36, y: h * (0.28 + CGFloat(m) * 0.46))
        let R = h * 0.24
        c.fill(Path(ellipseIn: CGRect(x: pusat.x - R, y: pusat.y - R, width: R * 2, height: R * 2)),
               with: .radialGradient(Gradient(colors: [Color(hex: 0xFFE08A, alpha: 0.53), Color(hex: 0xFFE08A, alpha: 0)]), center: pusat, startRadius: 0, endRadius: R))
        c.fill(Path(ellipseIn: CGRect(x: pusat.x - R / 2, y: pusat.y - R / 2, width: R, height: R)), with: .color(Color(hex: 0xFFF1B0)))

        gedung(&c, lebar: w * 0.6, tinggi: h * 0.40, bawah: h * 0.73, sampai: w * 0.8, fase: t / 26, warna: Color(hex: 0x7B3F7D), lampu: false)
        gedung(&c, lebar: w * 0.75, tinggi: h * 0.34, bawah: h * 0.74, sampai: w * 0.8, fase: t / 13, warna: Color(hex: 0x2A1746), lampu: true)
        palem(&c, lebar: w * 0.5, tinggi: h * 0.62, bawah: h * 0.78, sampai: w * 0.8, fase: t / 3.6)

        c.fill(Path(CGRect(x: 0, y: h * 0.73, width: w, height: h * 0.27)),
               with: .linearGradient(Gradient(colors: [Color(hex: 0x3A2D4C), Color(hex: 0x191428)]), startPoint: CGPoint(x: 0, y: h * 0.73), endPoint: dasar))
        let langkah = w * 0.16
        var x = -langkah + CGFloat((t * 4.4).truncatingRemainder(dividingBy: 1)) * langkah
        var garis = Path()
        while x < w * 0.8 { garis.addRect(CGRect(x: x, y: h * 0.853, width: w * 0.09, height: h * 0.016)); x += langkah }
        c.fill(garis, with: .color(Komik.emas))
    }

    private static func gedung(_ c: inout GraphicsContext, lebar: CGFloat, tinggi: CGFloat, bawah: CGFloat, sampai: CGFloat, fase: Double,
                               warna: Color, lampu: Bool) {
        let s = lebar / 600
        var badan = Path(), jendela = Path()
        var x: CGFloat = 0
        var i = 0
        while x < 600 {
            let bw = 26 + CGFloat((i * 37) % 30)
            let bh = tinggi * (0.35 + CGFloat((i * 53) % 60) / 100)
            badan.addRect(CGRect(x: x * s, y: bawah - bh, width: bw * s, height: bh))
            if lampu {
                var y = bawah - bh + 7 * s
                var r = 0
                while y < bawah - 6 * s {
                    var k: CGFloat = 5
                    while k < bw - 6 {
                        if (i * 3 + r * 11 + Int(k)) % 5 < 2 { jendela.addRect(CGRect(x: (x + k) * s, y: y, width: 4 * s, height: 5 * s)) }
                        k += 8
                    }
                    y += 11 * s; r += 1
                }
            }
            x += bw + (lampu ? 3 : 0)
            i += 1
        }
        ulangi(&c, lebar: lebar, sampai: sampai, fase: fase) { l in
            l.fill(badan, with: .color(warna))
            if lampu { l.fill(jendela, with: .color(Color(hex: 0xFFD97A))) }
        }
    }

    private static func palem(_ c: inout GraphicsContext, lebar: CGFloat, tinggi: CGFloat, bawah: CGFloat, sampai: CGFloat, fase: Double) {
        let kx = lebar / 400, ky = tinggi / 200, y0 = bawah - tinggi
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * kx, y: y0 + y * ky) }
        var batang = Path(), daun = Path(), tiang = Path()
        batang.move(to: q(92, 200)); batang.addQuadCurve(to: q(96, 48), control: q(88, 120))
        for a in 0..<9 {
            let g = 3.14159 * (1.04 + Double(a) * 0.115)
            let ganjil = a % 2 == 1
            daun.move(to: q(96, 48))
            daun.addQuadCurve(to: q(96 + CGFloat(cos(g)) * (ganjil ? 58 : 44), 70 + CGFloat(sin(g)) * (ganjil ? 46 : 58)),
                              control: q(96 + CGFloat(cos(g)) * 30, 40 + CGFloat(sin(g)) * 30))
        }
        tiang.move(to: q(300, 200)); tiang.addLine(to: q(300, 70)); tiang.addLine(to: q(322, 70))
        let lampu = Path(ellipseIn: CGRect(x: 316 * kx, y: y0 + 74 * ky - 6 * kx, width: 12 * kx, height: 12 * kx))
        let hitam = GraphicsContext.Shading.color(Color(hex: 0x140B1E))
        ulangi(&c, lebar: lebar, sampai: sampai, fase: fase) { l in
            l.stroke(batang, with: hitam, style: StrokeStyle(lineWidth: 7 * kx, lineCap: .round))
            l.stroke(daun, with: hitam, style: StrokeStyle(lineWidth: 6 * kx, lineCap: .round))
            l.stroke(tiang, with: hitam, style: StrokeStyle(lineWidth: 4 * kx, lineCap: .round))
            l.fill(lampu, with: .color(Color(hex: 0xFFE9A0)))
        }
    }

    /// Lapisan yang berulang ke samping (mobil melaju ke kiri, jadi pemandangan bergeser ke kanan).
    private static func ulangi(_ c: inout GraphicsContext, lebar: CGFloat, sampai: CGFloat, fase: Double, _ gambar: (inout GraphicsContext) -> Void) {
        var x = -lebar + CGFloat(fase.truncatingRemainder(dividingBy: 1)) * lebar
        while x < sampai {
            var l = c
            l.translateBy(x: x, y: 0)
            gambar(&l)
            x += lebar
        }
    }

    // MARK: mobil & tokoh

    private func mobil(_ g: CGSize, _ t: Double) -> some View {
        let lebar = g.width * 0.42
        let u = t.truncatingRemainder(dividingBy: 2.8) / 2.8
        func gelombang(_ a: Double, _ z: Double) -> Double { u < a || u > z ? 0 : sin((u - a) / (z - a) * .pi) }
        // hidrolik: depan terangkat dua kali, lalu badan memantul
        let angkat = 5 * gelombang(0, 0.16) + 5 * gelombang(0.17, 0.32)
        let pantul = gelombang(0.46, 0.55) + gelombang(0.56, 0.65) + gelombang(0.66, 0.74)
        return ZStack(alignment: .bottom) {
            Ellipse().fill(Color.black.opacity(0.53)).frame(width: lebar * 0.92, height: lebar * 0.07)
            Image("k_mobil").resizable().scaledToFit()
                .frame(width: lebar)
                .rotationEffect(.degrees(angkat), anchor: UnitPoint(x: 0.84, y: 0.9))
                .offset(y: -lebar * 0.012 * pantul)
        }
        .frame(width: lebar, height: g.height * 0.905, alignment: .bottom)
        .offset(x: g.width * 0.12)
    }

    private func panelTokoh(_ g: CGSize, _ t: Double, _ diam: Bool) -> some View {
        let w = g.width, h = g.height
        let x0 = w * 0.61, lebar = w - x0
        let giliran = Int(t / 3.2)
        let i = giliran % Self.tim.count
        let u = diam ? 1 : min(1, (t - Double(giliran) * 3.2) / 0.45)
        let e = CGFloat(1 - pow(1 - u, 3))
        let tinggi = h * 1.18, lebarTokoh = tinggi * 740 / 770
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Sinar()
                Tokoh(Self.tim[i], lebar: lebarTokoh)
                    .offset(x: lebar * 0.56 - lebarTokoh / 2 + (1 - e) * lebar * 0.7, y: h * 0.05 + (diam ? 0 : CGFloat(sin(t * 1.4)) * h * 0.004))
                pita(Self.nama[i], h)
                    .frame(width: lebar, height: h * 0.96, alignment: .bottomTrailing)
            }
            .frame(width: lebar, height: h, alignment: .topLeading)
            .clipShape(Poligon(0.24, 0, 1, 0, 1, 1, 0, 1))
            Path { p in
                p.move(to: CGPoint(x: lebar * 0.24, y: -4))
                p.addLine(to: CGPoint(x: 0, y: h + 4))
            }
            .stroke(Komik.tinta, lineWidth: w * 0.011)
        }
        .frame(width: lebar, height: h, alignment: .topLeading)
        .offset(x: x0)
    }

    private func pita(_ nama: String, _ h: CGFloat) -> some View {
        Text(nama + "\u{2009}").font(BenyekFont.condensedItalic(h * 0.125)).foregroundStyle(Komik.teksEmas)
            .lineLimit(1)
            .padding(.leading, h * 0.075).padding(.trailing, h * 0.08)
            .frame(height: h * 0.16)
            .background(Poligon(0.1, 0, 1, 0, 1, 1, 0, 1).fill(Komik.tinta))
    }
}
