import SwiftUI

// Komponen tampilan di dalam game, sama dengan client Android (NeonUi): panel miring bergaris tinta,
// judul cyan, tombol kuning/merah/biru, dan kotak tombol SA-MP.

/// Panel game: sisi kiri miring, sudut kanan terpotong.
struct BentukPanel: Shape {
    func path(in s: CGRect) -> Path {
        let c = min(8, s.width * 0.12, s.height * 0.2)
        let m = min(8, s.width * 0.03)
        var p = Path()
        p.move(to: CGPoint(x: s.minX + m, y: s.minY))
        p.addLine(to: CGPoint(x: s.maxX - c, y: s.minY + 2))
        p.addLine(to: CGPoint(x: s.maxX, y: s.minY + c + 2))
        p.addLine(to: CGPoint(x: s.maxX - m * 0.7, y: s.maxY - c))
        p.addLine(to: CGPoint(x: s.maxX - m * 0.7 - c, y: s.maxY))
        p.addLine(to: CGPoint(x: s.minX, y: s.maxY))
        p.closeSubpath()
        return p
    }
}

/// Garis cyan tebal di sisi kiri panel.
private struct SisiKiri: Shape {
    func path(in s: CGRect) -> Path {
        let m = min(8, s.width * 0.03)
        var p = Path()
        p.move(to: CGPoint(x: s.minX + m, y: s.minY))
        p.addLine(to: CGPoint(x: s.minX + m + 5, y: s.minY))
        p.addLine(to: CGPoint(x: s.minX + 5, y: s.maxY))
        p.addLine(to: CGPoint(x: s.minX, y: s.maxY))
        p.closeSubpath()
        return p
    }
}

private struct LatarPanel: ViewModifier {
    var pekat: Double
    var sisi: Bool
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    BentukPanel().fill(Color(hex: 0x0B1030, alpha: pekat))
                    if sisi { SisiKiri().fill(Neon.cyan) }
                    BentukPanel().stroke(LinearGradient(colors: [Neon.blue, Neon.purple], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                        .padding(1.5)
                    BentukPanel().stroke(Komik.tinta, lineWidth: 2.4)
                }
            )
    }
}

extension View {
    /// Latar panel game.
    func panelGame(pekat: Double = 0.93, sisi: Bool = true) -> some View { modifier(LatarPanel(pekat: pekat, sisi: sisi)) }
    /// Tulisan putih di atas dunia 3D tetap terbaca.
    func bayangTinta(_ r: CGFloat = 1.2) -> some View { shadow(color: Komik.tinta, radius: r, x: 0, y: 1) }
}

/// Judul di kotak cyan miring.
struct ChipJudul: View {
    var teks: AttributedString
    var ukuran: CGFloat = 20
    var baris = 2
    init(_ teks: String, ukuran: CGFloat = 20, baris: Int = 2) { self.teks = AttributedString(teks); self.ukuran = ukuran; self.baris = baris }

    var body: some View {
        Text(teks).font(BenyekFont.condensedItalic(ukuran)).foregroundColor(Komik.tinta)
            .lineLimit(baris).minimumScaleFactor(0.7)
            .padding(.leading, 14).padding(.trailing, 16).padding(.vertical, 4)
            .background(Miring(k: 8).fill(Neon.cyan))
            .overlay(Miring(k: 8).stroke(Komik.tinta, lineWidth: 2))
            .accessibilityAddTraits(.isHeader)
    }
}

enum WarnaTombol {
    case emas, merah, biru, gelap

    var isi: AnyShapeStyle {
        switch self {
        case .emas: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFFD35A), Color(hex: 0xFFAE3D)], startPoint: .top, endPoint: .bottom))
        case .merah: return AnyShapeStyle(Komik.merah)
        case .biru: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x00A9E6), Color(hex: 0x0078E0)], startPoint: .top, endPoint: .bottom))
        case .gelap: return AnyShapeStyle(Color(hex: 0x0E1438, alpha: 0.92))
        }
    }
    var huruf: Color { self == .emas ? Komik.tinta : .white }
}

/// Tombol miring di dalam game.
struct TombolGame: View {
    var judul: String
    var ikon: String?
    var warna: WarnaTombol = .gelap
    var tinggi: CGFloat = 42
    /// Tulisan rata kiri (daftar menu jeda).
    var kiri = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let ikon {
                    Image(systemName: ikon).font(.system(size: tinggi * 0.4, weight: .bold)).frame(width: kiri ? tinggi * 0.7 : nil)
                }
                Text(judul).font(BenyekFont.condensedItalic(tinggi * 0.5)).lineLimit(1).minimumScaleFactor(0.6)
                if kiri { Spacer(minLength: 0) }
            }
            .foregroundColor(warna.huruf)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: tinggi)
            .background(Miring(k: 10).fill(warna.isi))
            .overlay(Miring(k: 10).stroke(warna == .gelap ? Neon.edge.opacity(0.7) : .clear, lineWidth: 1.2).padding(2))
            .overlay(Miring(k: 10).stroke(Komik.tinta, lineWidth: 2.2))
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(judul)
    }
}

/// Kotak tombol SA-MP (Y, N, ALT, ...).
struct TombolKunci: View {
    var label: String
    var ikon: String?
    var aktif = false
    var sisi: CGFloat = 40
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let ikon { Image(systemName: ikon).font(.system(size: sisi * 0.4, weight: .bold)) } else {
                    Text(label).font(BenyekFont.condensed(sisi * 0.45)).lineLimit(1)
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, label.count > 1 && ikon == nil ? 10 : 0)
            .frame(minWidth: sisi)
            .frame(height: sisi)
            .background(Miring(k: 7).fill(aktif ? WarnaTombol.biru.isi : AnyShapeStyle(Color(hex: 0x0B1030, alpha: 0.72))))
            .overlay(Miring(k: 7).stroke(LinearGradient(colors: [Neon.cyan.opacity(0.8), Neon.purple], startPoint: .leading, endPoint: .trailing), lineWidth: 1.2).padding(1.5))
            .overlay(Miring(k: 7).stroke(Komik.tinta, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(label)
    }
}

/// Tombol bulat bergambar yang aktif selama ditahan (gas, rem, tembak, lari).
struct TombolTahan: View {
    var gambar: String
    var nama: String
    var ukuran: CGFloat = 62
    var berubah: (Bool) -> Void
    @GestureState private var ditahan = false

    var body: some View {
        Image(gambar).resizable().interpolation(.high)
            .frame(width: ukuran, height: ukuran)
            .overlay(Circle().fill(Neon.cyan.opacity(ditahan ? 0.32 : 0)))
            .scaleEffect(ditahan ? 0.93 : 1)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($ditahan) { _, s, _ in s = true })
            // GestureState kembali sendiri walau sentuhan dibatalkan sistem, jadi tombol tidak pernah macet tertekan
            .onChange(of: ditahan) { berubah($0) }
            .onDisappear { berubah(false) }
            .accessibilityElement()
            .accessibilityLabel(nama)
            .accessibilityAddTraits(.isButton)
    }
}

/// Tombol bulat bergambar sekali tekan.
struct TombolBulat: View {
    var gambar: String
    var nama: String
    var ukuran: CGFloat = 54
    var aktif = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(gambar).resizable().interpolation(.high)
                .frame(width: ukuran, height: ukuran)
                .overlay(Circle().fill(Neon.cyan.opacity(aktif ? 0.3 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(nama)
    }
}

/// Tombol silang merah di pojok panel.
struct TombolTutup: View {
    var sisi: CGFloat = 38
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: sisi * 0.4, weight: .bold)).foregroundColor(.white)
                .frame(width: sisi, height: sisi)
                .background(Miring(k: 6).fill(Komik.merah))
                .overlay(Miring(k: 6).stroke(Komik.tinta, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel("Tutup")
    }
}

/// Getaran pendek saat tombol ditekan (bisa dimatikan di Pengaturan).
enum Getar {
    static func ringan() {
        guard UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

private struct TinggiIsi: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Daerah gulir setinggi isinya, paling tinggi `maks`.
struct GulirMuat<Isi: View>: View {
    var maks: CGFloat
    @ViewBuilder var isi: () -> Isi
    @State private var tinggi: CGFloat = 0

    var body: some View {
        ScrollView(showsIndicators: tinggi > maks) {
            isi().background(GeometryReader { g in Color.clear.preference(key: TinggiIsi.self, value: g.size.height) })
        }
        .onPreferenceChange(TinggiIsi.self) { tinggi = $0 }
        .frame(height: tinggi > 0 ? min(tinggi, maks) : maks)
    }
}
