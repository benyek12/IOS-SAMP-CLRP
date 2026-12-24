import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// Tema "komik hidup" SAMP CLRP, sama dengan client Android (ui/theme/Komik.kt): panel miring bergaris
// tinta, tombol kuning, karakter tim CLRP yang bergerak, sinar komik berputar, dan titik cetak di latar.

enum Komik {
    static let tinta = Color(hex: 0x050816)
    static let navy = Color(hex: 0x0B1230)
    static let garis = Color(hex: 0x2F6BFF)
    static let garisRedup = Color(hex: 0x26336E)
    static let emas = Color(hex: 0xFFC93D)
    static let oranye = Color(hex: 0xFF9A2E)
    static let merah = Color(hex: 0xD5121E)
    static let biruGelap = Color(hex: 0x16204D)
    static let emasFill = LinearGradient(colors: [Color(hex: 0xFFD84D), Color(hex: 0xFF9A2E)], startPoint: .top, endPoint: .bottom)
    static let teksEmas = LinearGradient(stops: [.init(color: Color(hex: 0xFFDF58), location: 0.2),
                                                 .init(color: Color(hex: 0xFF9A2E), location: 0.85)],
                                         startPoint: .top, endPoint: .bottom)
    static let kunciRingan = "anim_ringan"

    /// Mode animasi ringan: gerakan berulang dan transisi dimatikan (juga mengikuti "Kurangi Gerakan" iOS).
    static var ringan: Bool {
        UserDefaults.standard.bool(forKey: kunciRingan) || UIAccessibility.isReduceMotionEnabled
    }
}

/// Anggota tim CLRP: gambar potongan, nama, jabatan.
struct Anggota: Identifiable {
    var gambar: String
    var nama: String
    var jabatan: String
    var id: String { gambar }

    static let semua: [Anggota] = [
        Anggota(gambar: "tim_zayn", nama: "Zayn", jabatan: "Founder & Developer IC/DC"),
        Anggota(gambar: "tim_madam", nama: "Madam", jabatan: "Head Administrator"),
        Anggota(gambar: "tim_arin", nama: "Arin", jabatan: "Financial Administrator"),
        Anggota(gambar: "tim_kiddo", nama: "Kiddo", jabatan: "Developer DC & Administrator"),
        Anggota(gambar: "tim_imut", nama: "Lord Imut", jabatan: "Administrator"),
        Anggota(gambar: "tim_ice", nama: "Ice", jabatan: "Administrator"),
        Anggota(gambar: "tim_neptuna", nama: "Neptuna", jabatan: "Administrator"),
        Anggota(gambar: "tim_vean", nama: "Vean", jabatan: "Administrator"),
        Anggota(gambar: "tim_midoravi", nama: "Midoravi", jabatan: "Administrator"),
        Anggota(gambar: "tim_kayi", nama: "Kayi", jabatan: "Administrator"),
        Anggota(gambar: "tim_zeon", nama: "Zeon", jabatan: "Administrator"),
    ]
}

// MARK: bentuk

/// Kotak bersudut potong (kiri atas & kanan bawah), pengganti sudut bulat.
struct Sudut: Shape {
    var r: CGFloat = 16
    func path(in s: CGRect) -> Path {
        let c = min(r * 0.55, s.width / 3, s.height / 3)
        var p = Path()
        p.move(to: CGPoint(x: s.minX + c, y: s.minY))
        p.addLine(to: CGPoint(x: s.maxX, y: s.minY))
        p.addLine(to: CGPoint(x: s.maxX, y: s.maxY - c))
        p.addLine(to: CGPoint(x: s.maxX - c, y: s.maxY))
        p.addLine(to: CGPoint(x: s.minX, y: s.maxY))
        p.addLine(to: CGPoint(x: s.minX, y: s.minY + c))
        p.closeSubpath()
        return p
    }
}

/// Jajar genjang (tombol, tab).
struct Miring: Shape {
    var k: CGFloat = 12
    func path(in s: CGRect) -> Path {
        let x = min(k, s.height * 0.3, s.width * 0.12)
        var p = Path()
        p.move(to: CGPoint(x: s.minX + x, y: s.minY))
        p.addLine(to: CGPoint(x: s.maxX, y: s.minY))
        p.addLine(to: CGPoint(x: s.maxX - x, y: s.maxY))
        p.addLine(to: CGPoint(x: s.minX, y: s.maxY))
        p.closeSubpath()
        return p
    }
}

/// Segi banyak dari titik pecahan 0..1 (x, y, x, y, ...).
struct Poligon: Shape {
    var titik: [CGFloat]
    init(_ titik: CGFloat...) { self.titik = titik }

    func path(in s: CGRect) -> Path {
        var p = Path()
        var i = 0
        while i + 1 < titik.count {
            let q = CGPoint(x: s.minX + titik[i] * s.width, y: s.minY + titik[i + 1] * s.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            i += 2
        }
        p.closeSubpath()
        return p
    }

    static let kepala = Poligon(0, 0, 1, 0, 1, 0.88, 0, 1)
    static let kiri = Poligon(0, 0.04, 1, 0, 0.94, 1, 0, 1)
    static let kanan = Poligon(0.06, 0, 1, 0.04, 1, 1, 0, 1)
}

// MARK: gerakan

/// Masuk dari samping (arah -1 kiri, 1 kanan), berurutan menurut `urutan`.
private struct Masuk: ViewModifier {
    var arah: CGFloat
    var urutan: Int
    @State private var ada = Komik.ringan

    func body(content: Content) -> some View {
        content
            .offset(x: ada ? 0 : arah * UIScreen.main.bounds.width * 1.1)
            .onAppear {
                guard !ada else { return }
                withAnimation(.timingCurve(0.2, 1.2, 0.4, 1, duration: 0.43).delay(Double(urutan) * 0.055)) { ada = true }
            }
    }
}

/// Judul menghantam layar: besar lalu pas, sedikit miring.
private struct Hantam: ViewModifier {
    var tunda: Double
    var miring: Double
    @State private var ada = Komik.ringan

    func body(content: Content) -> some View {
        content
            .scaleEffect(ada ? 1 : 1.9, anchor: UnitPoint(x: 0.3, y: 0.5))
            .rotationEffect(.degrees(ada ? miring : miring - 4), anchor: UnitPoint(x: 0.3, y: 0.5))
            .opacity(ada ? 1 : 0)
            .onAppear {
                guard !ada else { return }
                withAnimation(.timingCurve(0.2, 1.4, 0.4, 1, duration: 0.46).delay(tunda)) { ada = true }
            }
    }
}

/// Karakter bernapas pelan.
private struct Napas: ViewModifier {
    var detik: Double
    @State private var naik = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(naik ? 1.012 : 1, anchor: .bottom)
            .offset(y: naik ? -3 : 0)
            .onAppear {
                guard !Komik.ringan else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: detik).repeatForever(autoreverses: true)) { naik = true }
                }
            }
    }
}

extension View {
    func masuk(_ arah: CGFloat, _ urutan: Int = 0) -> some View { modifier(Masuk(arah: arah, urutan: urutan)) }
    func hantam(_ tunda: Double = 0, miring: Double = -3) -> some View { modifier(Hantam(tunda: tunda, miring: miring)) }
    func napas(_ detik: Double = 2.3) -> some View { modifier(Napas(detik: detik)) }
}

/// 24 berkas sinar dari tengah.
private struct BerkasSinar: Shape {
    func path(in s: CGRect) -> Path {
        let c = CGPoint(x: s.midX, y: s.midY)
        let r = max(s.width, s.height) / 2
        var p = Path()
        for i in 0..<24 {
            let a = Double(i) / 24 * 2 * .pi
            let b = (Double(i) + 0.5) / 24 * 2 * .pi
            p.move(to: c)
            p.addLine(to: CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r))
            p.addLine(to: CGPoint(x: c.x + CGFloat(cos(b)) * r, y: c.y + CGFloat(sin(b)) * r))
            p.closeSubpath()
        }
        return p
    }
}

/// Sinar komik oranye yang berputar pelan di latar.
struct Sinar: View {
    var terang = Color(hex: 0xFFC65A)
    var dasar = Color(hex: 0xFF9F3F)
    var pusatY: CGFloat = 0.55
    @State private var putar = false

    var body: some View {
        GeometryReader { g in
            let sisi = (g.size.width + g.size.height) * 2
            BerkasSinar()
                .fill(terang)
                .frame(width: sisi, height: sisi)
                .rotationEffect(.degrees(putar ? 360 : 0))
                .position(x: g.size.width / 2, y: g.size.height * pusatY)
        }
        .background(dasar)
        .clipped()
        .allowsHitTesting(false)
        .onAppear {
            guard !Komik.ringan else { return }
            DispatchQueue.main.async {
                withAnimation(.linear(duration: 90).repeatForever(autoreverses: false)) { putar = true }
            }
        }
    }
}

/// Titik cetak komik biru di pojok kiri atas & kanan bawah.
struct TitikCetak: View {
    var warna = Color(hex: 0x1B3BB0)
    var body: some View {
        Canvas { ctx, size in
            let jarak: CGFloat = 9
            let d = size.width * 0.75
            guard d > 0 else { return }
            var kelompok = [Path(), Path(), Path(), Path()]
            var y = jarak / 2
            while y < size.height {
                var x = jarak / 2
                while x < size.width {
                    let t = min((x + y * 0.7) / d, (size.width - x + (size.height - y) * 0.7) / d)
                    if t < 1 {
                        let i = max(0, min(3, Int(t * 4)))
                        kelompok[i].addRect(CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2))
                    }
                    x += jarak
                }
                y += jarak
            }
            for (i, p) in kelompok.enumerated() {
                ctx.fill(p, with: .color(warna.opacity(0.30 - Double(i) * 0.07)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Karakter tim selebar `lebar`. Dipasang dari kiri atas; wadah yang memotong.
struct Tokoh: View {
    var gambar: String
    var lebar: CGFloat
    init(_ gambar: String, lebar: CGFloat) { self.gambar = gambar; self.lebar = lebar }
    var body: some View {
        Image(gambar).resizable().frame(width: lebar, height: lebar * 770 / 740).allowsHitTesting(false)
    }
}

// MARK: tulisan & kepala halaman

/// Judul kuning-oranye bergaris tinta.
struct TeksEmas: View {
    var teks: String
    var ukuran: CGFloat
    var baris = 1
    var rata: TextAlignment = .leading

    init(_ teks: String, _ ukuran: CGFloat, baris: Int = 1, rata: TextAlignment = .leading) {
        self.teks = teks; self.ukuran = ukuran; self.baris = baris; self.rata = rata
    }

    private static let tepi: [CGPoint] = (0..<12).map { i in
        let a = Double(i) / 12 * 2 * .pi
        return CGPoint(x: cos(a), y: sin(a))
    }

    var body: some View {
        let tebal = max(1.4, min(2.6, ukuran * 0.06))
        ZStack {
            ForEach(Self.tepi.indices, id: \.self) { i in
                huruf.foregroundColor(Komik.tinta)
                    .offset(x: 1.5 + Self.tepi[i].x * tebal, y: 2 + Self.tepi[i].y * tebal)
            }
            huruf.foregroundStyle(Komik.teksEmas)
        }
        .padding(.horizontal, 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(teks)
        .accessibilityAddTraits(.isHeader)
    }

    // spasi di ujung: huruf miring terakhir jangan terpotong
    private var huruf: some View {
        Text(teks.uppercased() + "\u{2009}")
            .font(BenyekFont.condensedItalic(ukuran))
            .lineLimit(baris)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(rata)
    }
}

/// Tinggi area status (poni/jam) di atas layar, supaya gambar kepala halaman bisa sampai ke tepi atas.
private struct SafeTopKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    var safeTop: CGFloat {
        get { self[SafeTopKey.self] }
        set { self[SafeTopKey.self] = newValue }
    }
}

/// Kepala halaman bergambar: latar poster (atau sinar berputar), karakter tim di kanan, judul emas.
struct KepalaKomik: View {
    var judul: String
    var ket: String
    var karakter: String
    var latar: String? = nil
    var tinggi: CGFloat = 200
    var ukuran: CGFloat = 42
    /// Halaman penuh: gambar ikut menutupi area jam di atas. Matikan di lembar/dialog.
    var sampaiAtas = true
    @Environment(\.safeTop) private var safeTop

    var body: some View {
        let atas = sampaiAtas ? safeTop : 0
        GeometryReader { g in
            let lebarTokoh = tinggi * 1.45
            ZStack(alignment: .topLeading) {
                if let latar {
                    Image(latar).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height, alignment: .top)
                        .clipped()
                        .colorMultiply(Color(hex: 0xB4B4C4))
                        .allowsHitTesting(false)
                } else {
                    Sinar()
                }
                LinearGradient(stops: [.init(color: Komik.tinta.opacity(0.92), location: 0),
                                       .init(color: Komik.tinta.opacity(0.6), location: 0.45),
                                       .init(color: Komik.tinta.opacity(0), location: 0.72)],
                               startPoint: .leading, endPoint: .trailing)
                Tokoh(karakter, lebar: lebarTokoh)
                    .napas()
                    .masuk(1)
                    .offset(x: g.size.width - lebarTokoh + tinggi * 0.2, y: atas * 0.75 + 12)
                VStack(alignment: .leading, spacing: 6) {
                    TeksEmas(judul, ukuran, baris: 2).hantam(0.12)
                    Text(ket).font(BenyekFont.condensed(17)).foregroundColor(.white)
                        .lineLimit(2).padding(.leading, 3)
                        .shadow(color: Komik.tinta, radius: 2)
                }
                .frame(width: min(230, g.size.width * 0.62), alignment: .leading)
                .padding(.leading, 14)
                .padding(.bottom, 34)
                .frame(width: g.size.width, height: g.size.height, alignment: .bottomLeading)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .frame(height: tinggi + atas)
        .background(Komik.navy)
        .clipShape(Poligon.kepala)
    }
}

// MARK: tombol

enum JenisTombol { case utama, kedua, bahaya }

/// Isi & bentuk tombol komik: kuning (utama) dengan kilau menyapu, merah (bahaya), atau biru gelap.
struct GayaTombolKomik: ButtonStyle {
    var jenis: JenisTombol = .utama
    var aktif = true
    var kilau = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                ZStack {
                    isi
                    if kilau && aktif && jenis == .utama { Kilau() }
                }
                .clipShape(Miring())
            )
            .overlay(Miring().stroke(jenis == .kedua && aktif ? Komik.garisRedup : Komik.tinta, lineWidth: 2))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }

    @ViewBuilder private var isi: some View {
        if !aktif {
            Color(hex: 0x1B2449)
        } else {
            switch jenis {
            case .utama: Komik.emasFill
            case .bahaya: Komik.merah
            case .kedua: Komik.biruGelap
            }
        }
    }
}

/// Kilau putih yang menyapu tombol kuning.
private struct Kilau: View {
    @State private var jalan = false
    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.6), .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.34, height: g.size.height)
                .offset(x: g.size.width * (jalan ? 2.4 : -0.6))
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !Komik.ringan else { return }
            DispatchQueue.main.async {
                withAnimation(.linear(duration: 3.6).repeatForever(autoreverses: false)) { jalan = true }
            }
        }
    }
}

/// Mengecil sedikit saat ditekan (untuk panel dan kartu).
struct GayaTekan: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

/// Tombol kecil bergaris biru (Kembali, Tim CLRP).
struct TombolKecil: View {
    var label: String
    var ikon: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let ikon { Image(systemName: ikon).font(.system(size: 15, weight: .bold)) }
                if !label.isEmpty { Text(label).font(BenyekFont.condensed(17)).lineLimit(1) }
            }
            .foregroundColor(.white)
            .padding(.horizontal, label.isEmpty ? 0 : 14)
            .frame(minWidth: 44)
            .frame(height: 44)
            .background(Sudut(r: 18).fill(Komik.tinta))
            .overlay(Sudut(r: 18).stroke(Komik.garis, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
    }
}

// MARK: layar pembuka & sapuan pindah halaman

private struct BukaTirai: Shape {
    var t: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in s: CGRect) -> Path {
        let x = t * s.width * 1.3
        var p = Path()
        if t <= 0 { p.addRect(s); return p }
        p.move(to: CGPoint(x: x, y: 0))
        p.addLine(to: CGPoint(x: max(x, s.width), y: 0))
        p.addLine(to: CGPoint(x: max(x, s.width), y: s.height))
        p.addLine(to: CGPoint(x: x - s.width * 0.3, y: s.height))
        p.closeSubpath()
        return p
    }
}

/// Layar pembuka: tiga panel komik meluncur masuk, logo menghantam, lalu tersapu ke kanan.
struct PembukaKomik: View {
    var selesai: () -> Void
    @State private var tutup: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            // layar lebar (landscape / iPad): karakter jangan lebih besar dari panelnya
            let lebar = min(w * 1.4, h * 0.62)
            ZStack(alignment: .topLeading) {
                Komik.tinta
                panel(Poligon(0, 0, 1, 0, 1, 0.26, 0, 0.34), "tim_kayi", w, h, lebar, atas: 0.02).masuk(-1, 0)
                panel(Poligon(0, 0.35, 1, 0.27, 1, 0.60, 0, 0.68), nil, w, h, lebar, atas: 0).masuk(1, 4)
                panel(Poligon(0, 0.69, 1, 0.61, 1, 1, 0, 1), "tim_madam", w, h, lebar, atas: 0.63).masuk(-1, 8)
                Image("clrp_logo").resizable().scaledToFit()
                    .frame(width: min(w * 0.72, h * 0.36))
                    .hantam(Komik.ringan ? 0 : 0.85, miring: 0)
                    .frame(width: w, height: h)
                    .accessibilityLabel("CityLights Roleplay")
            }
            .frame(width: w, height: h)
        }
        .clipShape(BukaTirai(t: tutup))
        .contentShape(Rectangle())
        .ignoresSafeArea()
        .task {
            let ringan = Komik.ringan
            try? await Task.sleep(nanoseconds: ringan ? 700_000_000 : 1_700_000_000)
            let d = ringan ? 0.12 : 0.46
            withAnimation(.timingCurve(0.7, 0, 0.3, 1, duration: d)) { tutup = 1 }
            try? await Task.sleep(nanoseconds: UInt64(d * 1_000_000_000))
            selesai()
        }
    }

    private func panel(_ bentuk: Poligon, _ gambar: String?, _ w: CGFloat, _ h: CGFloat, _ lebar: CGFloat, atas: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Sinar()
            if let gambar {
                Tokoh(gambar, lebar: lebar).offset(x: (w - lebar) / 2, y: h * atas)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipShape(bentuk)
    }
}

private struct Pita: Shape {
    var t: CGFloat
    var mundur: CGFloat
    var lebar: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in s: CGRect) -> Path {
        let w = s.width, h = s.height, k = w * 0.28
        let x = -k + t * w * 1.9 - w * mundur
        let l = w * lebar
        var p = Path()
        p.move(to: CGPoint(x: x + k, y: 0))
        p.addLine(to: CGPoint(x: x + k + l, y: 0))
        p.addLine(to: CGPoint(x: x + l, y: h))
        p.addLine(to: CGPoint(x: x, y: h))
        p.closeSubpath()
        return p
    }
}

/// Dua pita gelap & oranye yang menyapu layar setiap `kunci` berubah.
struct Sapuan: View {
    var kunci: Int
    @State private var t: CGFloat = 1
    @State private var tampil = false
    @State private var nomor = 0

    var body: some View {
        ZStack {
            if tampil {
                Pita(t: t, mundur: 0.35, lebar: 1.3).fill(Komik.tinta)
                Pita(t: t, mundur: 0.75, lebar: 0.36).fill(Komik.oranye)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: kunci) { _ in
            guard !Komik.ringan else { return }
            nomor += 1
            let ini = nomor
            var tanpa = Transaction(); tanpa.disablesAnimations = true
            withTransaction(tanpa) { t = 0; tampil = true }
            DispatchQueue.main.async {
                withAnimation(.timingCurve(0.3, 0, 0.3, 1, duration: 0.48)) { t = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) { if ini == nomor { tampil = false } }
        }
    }
}

// MARK: bintang ledakan di setiap sentuhan

/// Mendengar sentuhan pertama di jendela tanpa mengambilnya dari tombol dan gulungan.
private final class PengenalSentuh: UIGestureRecognizer {
    var onDown: ((CGPoint) -> Void)?
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first, let v = view { onDown?(t.location(in: v)) }
        state = .failed
    }
}

private struct PendengarSentuh: UIViewRepresentable {
    var onDown: (CGPoint) -> Void

    final class Coordinator {
        var pengenal: PengenalSentuh?
        weak var jendela: UIWindow?
    }

    final class Penanda: UIView {
        var onWindow: ((UIWindow?) -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); onWindow?(window) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Penanda {
        let v = Penanda()
        v.isUserInteractionEnabled = false
        let c = context.coordinator
        v.onWindow = { w in
            if let lama = c.pengenal { c.jendela?.removeGestureRecognizer(lama) }
            c.pengenal = nil
            c.jendela = w
            guard let w else { return }
            let r = PengenalSentuh()
            r.cancelsTouchesInView = false
            r.delaysTouchesBegan = false
            r.delaysTouchesEnded = false
            r.onDown = onDown
            w.addGestureRecognizer(r)
            c.pengenal = r
        }
        return v
    }

    func updateUIView(_ v: Penanda, context: Context) { context.coordinator.pengenal?.onDown = onDown }
}

private struct BintangKomik: Shape {
    var t: CGFloat
    var kecil: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in s: CGRect) -> Path {
        let r = 30 * (0.25 + t)
        var p = Path()
        for i in 0..<22 {
            let luar: CGFloat = i % 4 == 0 ? r : r * 0.82
            let rr = (i % 2 == 0 ? luar : r * 0.5) * kecil
            let a = Double(i) / 22 * 2 * .pi + Double(t) * 0.4
            let q = CGPoint(x: s.midX + CGFloat(cos(a)) * rr, y: s.midY + CGFloat(sin(a)) * rr)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

private struct SatuLedakan: View {
    @State private var t: CGFloat = 0
    var body: some View {
        ZStack {
            BintangKomik(t: t, kecil: 1).fill(Komik.emas)
            BintangKomik(t: t, kecil: 0.55).fill(Color.white)
        }
        .frame(width: 80, height: 80)
        .opacity(Double(min(1, 1.5 - t * 1.5)))
        .onAppear { withAnimation(.easeOut(duration: 0.36)) { t = 1 } }
    }
}

/// Dipasang sekali di akar aplikasi, di atas semua halaman.
struct Ledakan: View {
    var aktif: Bool
    private struct Titik: Identifiable { let id: Int; let di: CGPoint }
    @State private var daftar: [Titik] = []
    @State private var nomor = 0

    var body: some View {
        ZStack {
            PendengarSentuh { p in
                guard aktif, !Komik.ringan, daftar.count < 4 else { return }
                nomor += 1
                let id = nomor
                daftar.append(Titik(id: id, di: p))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { daftar.removeAll { $0.id == id } }
            }
            ForEach(daftar) { SatuLedakan().position($0.di) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
