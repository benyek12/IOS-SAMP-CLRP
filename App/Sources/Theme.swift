import SwiftUI

/// Warna client, sama dengan client Android (ui/theme/Neon.kt). Bentuk & gerakan komik ada di Komik.swift.
enum Neon {
    static let night = Color(hex: 0x050816)
    static let night2 = Color(hex: 0x0B1030)
    static let glass = Color(hex: 0x0B1230, alpha: 0.95)
    static let glassSoft = Color(hex: 0x0B1230, alpha: 0.72)
    static let inner = Color(hex: 0x16204D)
    static let cyan = Color(hex: 0x00E5FF)
    static let blue = Color(hex: 0x2F7BFF)
    static let purple = Color(hex: 0x7B2FFF)
    static let magenta = Color(hex: 0xFF2BD6)
    static let text = Color(hex: 0xF4F6FF)
    static let textDim = Color(hex: 0xA9B3D6)
    static let line = Color(hex: 0x26336E)
    static let green = Color(hex: 0x39E58C)
    static let red = Color(hex: 0xFF4F7A)

    static let edge = Color(hex: 0x2F6BFF)
    static let edgeSoft = Color(hex: 0x26336E)
    /// Garis isian: cyan ke ungu.
    static let edgeField = LinearGradient(colors: [cyan, purple], startPoint: .leading, endPoint: .trailing)
    static let page = LinearGradient(colors: [Color(hex: 0x070B1F), night, night], startPoint: .top, endPoint: .bottom)
}

enum BenyekFont {
    static func condensed(_ size: CGFloat) -> Font { .custom("BarlowCondensed-Bold", size: size) }
    static func condensedItalic(_ size: CGFloat) -> Font { .custom("BarlowCondensed-ExtraBoldItalic", size: size) }
    static func display(_ size: CGFloat) -> Font { .custom("ChakraPetch-Bold", size: size) }
    static func displaySemi(_ size: CGFloat) -> Font { .custom("ChakraPetch-SemiBold", size: size) }
    static func logo(_ size: CGFloat) -> Font { .custom("FredokaLight-Bold", size: size) }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    /// Warna SA-MP RGBA (0xRRGGBBAA).
    init(rgba: UInt32) {
        self.init(.sRGB,
                  red: Double((rgba >> 24) & 0xFF) / 255,
                  green: Double((rgba >> 16) & 0xFF) / 255,
                  blue: Double((rgba >> 8) & 0xFF) / 255,
                  opacity: Double(rgba & 0xFF) / 255)
    }
}

/// Latar halaman: biru malam dengan titik cetak komik.
struct PageBackground: View {
    var body: some View {
        ZStack {
            Neon.page
            TitikCetak()
        }
        .ignoresSafeArea()
    }
}

/// Kartu komik: biru gelap, sudut terpotong, garis biru.
struct NeonCard<Content: View>: View {
    var radius: CGFloat = 20
    var padding: CGFloat = 16
    var background: Color = Neon.glass
    var garis: Color = Neon.edge
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Sudut(r: radius).fill(background))
            .overlay(Sudut(r: radius).stroke(garis, lineWidth: 1.5))
    }
}

/// Tombol utama kuning (MAIN, Update, Kirim).
struct NeonButton: View {
    var title: String
    var systemImage: String? = nil
    var enabled: Bool = true
    var jenis: JenisTombol = .utama
    var tinggi: CGFloat = 54
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: huruf * 0.72, weight: .heavy)) }
                Text(title.uppercased()).font(BenyekFont.condensedItalic(huruf)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundColor(warna)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: tinggi)
        }
        .buttonStyle(GayaTombolKomik(jenis: jenis, aktif: enabled))
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    private var huruf: CGFloat { tinggi >= 60 ? 32 : (tinggi >= 52 ? 24 : 20) }
    private var warna: Color {
        if !enabled { return Neon.textDim }
        return jenis == .utama ? Komik.tinta : .white
    }
}

/// Tombol kedua: biru gelap.
struct NeonOutlineButton: View {
    var title: String
    var systemImage: String? = nil
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 14, weight: .bold)) }
                Text(title).font(BenyekFont.condensed(18)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundColor(enabled ? .white : Neon.textDim)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
        }
        .buttonStyle(GayaTombolKomik(jenis: .kedua, aktif: enabled))
        .disabled(!enabled)
    }
}

/// Tombol kuning pendek yang lebarnya ikut tulisan (Unduh, Atur).
struct TombolPendek: View {
    var title: String
    var jenis: JenisTombol = .utama
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title.uppercased()).font(BenyekFont.condensedItalic(19)).lineLimit(1)
                .foregroundColor(jenis == .utama ? Komik.tinta : .white)
                .padding(.horizontal, 18).frame(height: 40)
        }
        .buttonStyle(GayaTombolKomik(jenis: jenis, kilau: false))
        .accessibilityLabel(title)
    }
}

/// Isian tulisan bergaris cyan-ungu.
struct NeonTextField: View {
    var placeholder: String
    @Binding var text: String
    var secure = false
    var salah = false

    var body: some View {
        Group {
            if secure { SecureField("", text: $text, prompt: petunjuk) } else { TextField("", text: $text, prompt: petunjuk) }
        }
        .textInputAutocapitalization(.never)
        .disableAutocorrection(true)
        .font(.system(size: 17))
        .foregroundColor(Neon.text)
        .tint(Neon.cyan)
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(Sudut(r: 14).fill(Color(hex: 0x070A20, alpha: 0.85)))
        .overlay(Sudut(r: 14).stroke(garis, lineWidth: 1.6))
        .accessibilityLabel(placeholder)
    }

    private var petunjuk: Text { Text(placeholder).foregroundColor(Neon.textDim.opacity(0.8)) }
    private var garis: AnyShapeStyle {
        if salah { return AnyShapeStyle(Neon.red) }
        return text.isEmpty ? AnyShapeStyle(Neon.edgeSoft) : AnyShapeStyle(Neon.edgeField)
    }
}

/// Label kecil cyan di atas isian.
struct Eyebrow: View {
    var text: String
    var body: some View {
        Text(text).font(BenyekFont.condensed(18)).foregroundColor(Neon.cyan)
    }
}

/// Kotak ikon kuning miring.
struct IconTile: View {
    var icon: String
    var ukuran: CGFloat = 38
    var body: some View {
        Image(systemName: icon).font(.system(size: ukuran * 0.45, weight: .bold)).foregroundColor(Komik.tinta)
            .frame(width: ukuran, height: ukuran)
            .background(Miring(k: 6).fill(Komik.emasFill))
            .overlay(Miring(k: 6).stroke(Komik.tinta, lineWidth: 1.5))
    }
}

/// Garis pemisah cyan ke ungu yang memudar.
struct GarisPemisah: View {
    var body: some View {
        LinearGradient(colors: [Neon.cyan.opacity(0.9), Neon.purple.opacity(0.7), Neon.purple.opacity(0)], startPoint: .leading, endPoint: .trailing)
            .frame(height: 1)
    }
}

/// Kartu bagian: ikon kuning, judul, sub judul, isi.
struct NeonSection<Content: View>: View {
    var icon: String
    var title: String
    var subtitle: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        NeonCard(padding: 14, garis: Neon.edgeSoft) {
            HStack(spacing: 12) {
                IconTile(icon: icon)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(BenyekFont.condensedItalic(24)).foregroundColor(Neon.text)
                    Text(subtitle).font(.system(size: 12)).foregroundColor(Neon.textDim)
                }
            }
            GarisPemisah()
            content()
        }
    }
}

/// Sakelar biru.
struct SakelarKomik: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: 12) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Capsule().fill(configuration.isOn ? Color(hex: 0x1B8CFF) : Color(hex: 0x33407C))
                    .frame(width: 50, height: 28)
                    .overlay(Circle().fill(Color.white).padding(3).offset(x: configuration.isOn ? 11 : -11))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "Nyala" : "Mati")
    }
}

struct NeonToggleRow: View {
    var title: String
    var subtitle: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
                if !subtitle.isEmpty { Text(subtitle).font(.system(size: 12)).foregroundColor(Neon.textDim) }
            }
            .multilineTextAlignment(.leading)
        }
        .toggleStyle(SakelarKomik())
    }
}

/// Deretan pilihan miring; yang dipilih cyan. Dipakai untuk tab halaman dan pilihan pengaturan.
struct NeonChips: View {
    var options: [String]
    var selected: Int
    var tinggi: CGFloat = 42
    var onPick: (Int) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(options.indices, id: \.self) { i in
                Button { onPick(i) } label: {
                    Text(options[i]).font(BenyekFont.condensed(18)).lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundColor(i == selected ? Color(hex: 0x03182A) : Neon.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: tinggi)
                        .background(Miring(k: 10).fill(i == selected ? Neon.cyan : Neon.inner))
                        .contentShape(Rectangle())
                }
                .buttonStyle(GayaTekan())
                .accessibilityAddTraits(i == selected ? [.isSelected] : [])
            }
        }
    }
}

struct ChipRow: View {
    var icon: String
    var label: String
    var options: [Int]
    var selected: Int
    var onPick: (Int) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundColor(Neon.cyan)
                Text(label).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
            }
            NeonChips(options: options.map(String.init), selected: options.firstIndex(of: selected) ?? -1) { onPick(options[$0]) }
        }
    }
}

struct ActionTile: View {
    var icon: String
    var title: String
    var sub: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundColor(Komik.emas)
                Text(title).font(BenyekFont.condensed(19)).foregroundColor(Neon.text)
                Text(sub).font(.system(size: 12)).foregroundColor(Neon.textDim).lineLimit(2).multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(Sudut(r: 14).fill(Neon.inner))
            .overlay(Sudut(r: 14).stroke(Neon.edgeSoft, lineWidth: 1.2))
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
    }
}

/// Batang kemajuan oranye ke kuning.
struct BatangMaju: View {
    var nilai: Double
    var tinggi: CGFloat = 12
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Miring(k: 6).fill(Neon.inner)
                Miring(k: 6)
                    .fill(LinearGradient(colors: [Komik.oranye, Color(hex: 0xFFD84D)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(tinggi, g.size.width * CGFloat(max(0, min(1, nilai)))))
            }
        }
        .frame(height: tinggi)
        .accessibilityElement()
        .accessibilityLabel("Kemajuan")
        .accessibilityValue("\(Int(nilai * 100)) persen")
    }
}

/// Lembar (sheet) bergaya komik: kepala bergambar, isi, bisa digulir.
struct LembarKomik<Content: View>: View {
    var judul: String
    var ket: String
    var karakter: String
    var latar: String? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PageBackground()
            ScrollView {
                VStack(spacing: 0) {
                    KepalaKomik(judul: judul, ket: ket, karakter: karakter, latar: latar, tinggi: 170, ukuran: 38, sampaiAtas: false)
                    VStack(alignment: .leading, spacing: 14, content: content)
                        .padding(.horizontal, 18)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                        .frame(maxWidth: 640)
                }
            }
            TombolTutup { dismiss() }.padding(12)
        }
    }
}
