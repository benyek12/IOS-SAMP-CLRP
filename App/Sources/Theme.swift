import SwiftUI

/// Tema "CITYLIGHTS NEON SYNTHWAVE", sama dengan client Android (ui/theme/Neon.kt).
enum Neon {
    static let night = Color(hex: 0x050816)
    static let night2 = Color(hex: 0x0B1030)
    static let glass = Color(hex: 0x0B1030, alpha: 0.85)
    static let glassSoft = Color(hex: 0x0B1030, alpha: 0.60)
    static let inner = Color(hex: 0x12183F)
    static let cyan = Color(hex: 0x00E5FF)
    static let blue = Color(hex: 0x2F7BFF)
    static let purple = Color(hex: 0x7B2FFF)
    static let magenta = Color(hex: 0xFF2BD6)
    static let text = Color(hex: 0xF4F6FF)
    static let textDim = Color(hex: 0xA9B3D6)
    static let line = Color(hex: 0x2B2F6B)
    static let green = Color(hex: 0x39E58C)
    static let red = Color(hex: 0xFF4D6D)

    /// Garis neon seperti lingkaran logo: cyan -> ungu -> magenta.
    static let edge = LinearGradient(colors: [cyan, purple, magenta], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let edgeSoft = LinearGradient(colors: [cyan.opacity(0.55), purple.opacity(0.55), magenta.opacity(0.55)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Isi tombol utama (MAIN, Update, Kirim).
    static let buttonFill = LinearGradient(colors: [Color(hex: 0x12C8FF), Color(hex: 0x2F6BFF), Color(hex: 0x6A3BFF)],
                                           startPoint: .leading, endPoint: .trailing)
    /// Latar halaman: biru malam dengan semburat ungu di bawah.
    static let page = LinearGradient(colors: [night2, night, Color(hex: 0x120A33)], startPoint: .top, endPoint: .bottom)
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

/// Cahaya neon di sekeliling bentuk bersudut bulat (beberapa garis makin lebar & pudar).
struct NeonGlow: ViewModifier {
    var radius: CGFloat
    var strength: Double = 1

    func body(content: Content) -> some View {
        content.background(
            ZStack {
                ForEach(Array([(3.0, 0.30), (7.0, 0.14), (12.0, 0.06)].enumerated()), id: \.offset) { _, layer in
                    RoundedRectangle(cornerRadius: radius + layer.0 / 2)
                        .stroke(Neon.edge, lineWidth: layer.0)
                        .opacity(layer.1 * strength)
                        .padding(-layer.0 / 2 + 1)
                }
            }
        )
    }
}

extension View {
    func neonGlow(radius: CGFloat, strength: Double = 1) -> some View {
        modifier(NeonGlow(radius: radius, strength: strength))
    }
}

/// Kartu kaca neon: latar biru malam tembus pandang + garis gradien + cahaya lembut.
struct NeonCard<Content: View>: View {
    var radius: CGFloat = 20
    var glow: Double = 0.8
    var padding: CGFloat = 16
    var background: Color = Neon.glass
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius).fill(background))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Neon.edge, lineWidth: 1.5))
            .neonGlow(radius: radius, strength: glow)
    }
}

/// Tombol utama bergradien (MAIN, Update, Kirim).
struct NeonButton: View {
    var title: String
    var systemImage: String? = nil
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).font(BenyekFont.condensed(19)).tracking(1)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Capsule().fill(Neon.buttonFill))
            .overlay(Capsule().stroke(Neon.magenta.opacity(0.8), lineWidth: 1.2))
            .opacity(enabled ? 1 : 0.45)
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }
}

/// Tombol kedua (garis neon, isi gelap).
struct NeonOutlineButton: View {
    var title: String
    var systemImage: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).font(BenyekFont.condensed(17)).tracking(0.8)
            }
            .foregroundColor(Neon.text)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(Capsule().fill(Neon.inner))
            .overlay(Capsule().stroke(Neon.edgeSoft, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }
}

/// Kepala halaman: label kecil cyan + judul besar, seperti NeonHero di Android.
struct NeonHero: View {
    var systemImage: String
    var title: String
    var subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(Neon.cyan)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Neon.inner))
                .overlay(Circle().stroke(Neon.edge, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased()).font(BenyekFont.display(26)).foregroundColor(Neon.text)
                Text(subtitle).font(.system(size: 13)).foregroundColor(Neon.textDim)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Label kecil di atas judul ("SELAMAT DATANG").
struct Eyebrow: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(BenyekFont.condensed(14))
            .tracking(2.5)
            .foregroundColor(Neon.cyan)
    }
}

/// Latar halaman: gradien malam + foto kota samar.
struct PageBackground: View {
    var body: some View {
        ZStack {
            Neon.page
            Image("SplashBG")
                .resizable()
                .scaledToFill()
                .opacity(0.18)
                .blur(radius: 2)
        }
        .ignoresSafeArea()
    }
}

/// Denyut 0..1..0 untuk cahaya tombol MAIN.
struct PulseClock: View {
    var period: Double = 2.4
    var content: (Double, Double) -> AnyView  // (denyut 0..1, sudut putar)

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let phase = (t.truncatingRemainder(dividingBy: period)) / period
            let pulse = 0.5 - 0.5 * cos(phase * 2 * .pi)
            let spin = (t.truncatingRemainder(dividingBy: 6.0)) / 6.0 * 360
            content(pulse, spin)
        }
    }
}
