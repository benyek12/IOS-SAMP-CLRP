import SwiftUI
import UIKit

/// Pengurai teks SA-MP: kode warna {RRGGBB} dan ~x~ pada gametext/textdraw.
enum SampText {
    /// Ubah teks dengan {RRGGBB} jadi AttributedString berwarna.
    static func colored(_ raw: String, base: Color = Neon.text) -> AttributedString {
        var out = AttributedString()
        var current = base
        var buf = ""
        let chars = Array(raw)
        var i = 0
        func flush() {
            guard !buf.isEmpty else { return }
            var part = AttributedString(buf)
            part.foregroundColor = current
            out += part
            buf = ""
        }
        while i < chars.count {
            if chars[i] == "{", i + 7 < chars.count, chars[i + 7] == "}",
               let v = UInt32(String(chars[(i + 1)...(i + 6)]), radix: 16) {
                flush()
                current = Color(hex: v)
                i += 8
                continue
            }
            buf.append(chars[i])
            i += 1
        }
        flush()
        return out
    }

    static func stripColors(_ raw: String) -> String {
        guard raw.contains("{") else { return raw }
        return String(colored(raw).characters)
    }

    /// Warna kode ~r~ ~g~ dst. pada gametext/textdraw.
    private static let tildeColors: [Character: UInt32] = [
        "r": 0xB4191D, "g": 0x36682C, "b": 0x323C7E, "y": 0xE2C063, "p": 0xA86EFC,
        "w": 0xE1E1E1, "l": 0x000000, "s": 0xE1E1E1, "o": 0xE58A2E,
    ]

    /// Nama tombol GTA (~k~~NAMA~) menjadi tulisan tombol di layar HP ini.
    private static let tombol: [String: String] = [
        "CONVERSATION_YES": "Y", "CONVERSATION_NO": "N", "GROUP_CONTROL_BWD": "H", "GROUP_CONTROL_FWD": "G",
        "VEHICLE_ENTER_EXIT": "F", "SNEAK_ABOUT": "ALT", "PED_SPRINT": "LARI", "PED_JUMPING": "LOMPAT",
        "PED_FIREWEAPON": "TEMBAK", "PED_LOCK_TARGET": "BIDIK", "PED_DUCK": "C", "PED_ANSWER_PHONE": "TAB",
        "VEHICLE_FIREWEAPON": "TEMBAK", "VEHICLE_HORN": "KLAKSON", "VEHICLE_ACCELERATE": "GAS", "VEHICLE_BRAKE": "REM",
        "VEHICLE_HANDBRAKE": "REM TANGAN", "TOGGLE_SUBMISSIONS": "2", "VEHICLE_LOOKLEFT": "Q", "VEHICLE_LOOKRIGHT": "E",
        "GO_FORWARD": "MAJU", "GO_BACK": "MUNDUR", "GO_LEFT": "KIRI", "GO_RIGHT": "KANAN",
    ]

    /// Sepotong teks dengan satu warna (nil = warna dasar) dan tingkat terang (~h~).
    struct Potong { var teks: String; var warna: UInt32?; var terang: Int }

    /// Pecah format ~x~: ~n~ baris baru, ~h~ lebih terang, ~k~~NAMA~ nama tombol, _ spasi.
    static func potongan(_ raw: String) -> [Potong] {
        var out: [Potong] = []
        var warna: UInt32?
        var terang = 0
        var buf = ""
        func flush() {
            guard !buf.isEmpty else { return }
            out.append(Potong(teks: buf, warna: warna, terang: terang))
            buf = ""
        }
        let chars = Array(raw)
        var i = 0
        while i < chars.count {
            if chars[i] == "~", i + 2 < chars.count, chars[i + 2] == "~" {
                let code = Character(chars[i + 1].lowercased())
                switch code {
                case "n": buf.append("\n")
                case "h": flush(); terang += 1
                case "k":
                    // diikuti ~NAMA_TOMBOL~
                    if i + 3 < chars.count, chars[i + 3] == "~", let akhir = chars[(i + 4)...].firstIndex(of: "~") {
                        let nama = String(chars[(i + 4)..<akhir]).uppercased()
                        buf.append(tombol[nama] ?? nama.replacingOccurrences(of: "_", with: " "))
                        i = akhir + 1
                        continue
                    }
                case "u": buf.append("▲")
                case "d": buf.append("▼")
                case "<": buf.append("◀")
                case ">": buf.append("▶")
                case "]": buf.append("★")
                default:
                    if let v = tildeColors[code] { flush(); warna = v; terang = 0 }
                }
                i += 3
                continue
            }
            buf.append(chars[i] == "_" ? " " : chars[i])
            i += 1
        }
        flush()
        return out
    }

    /// Teks polos tanpa kode ~x~ dan {RRGGBB}.
    static func stripTilde(_ raw: String) -> String { stripColors(potongan(raw).map(\.teks).joined()) }

    static func tilde(_ raw: String, base: Color) -> AttributedString {
        var out = AttributedString()
        for p in potongan(raw) {
            var part = AttributedString(p.teks)
            let c = p.warna.map { Color(hex: $0) } ?? base
            part.foregroundColor = p.terang > 0 ? c.brighten(p.terang) : c
            out += part
        }
        return out
    }
}

extension UIColor {
    /// Warna SA-MP RGBA (0xRRGGBBAA).
    convenience init(rgba: UInt32) {
        self.init(red: CGFloat((rgba >> 24) & 0xFF) / 255, green: CGFloat((rgba >> 16) & 0xFF) / 255,
                  blue: CGFloat((rgba >> 8) & 0xFF) / 255, alpha: CGFloat(rgba & 0xFF) / 255)
    }

    func terang(_ steps: Int) -> UIColor {
        guard steps > 0 else { return self }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let f = min(1, CGFloat(steps) * 0.25)
        return UIColor(red: r + (1 - r) * f, green: g + (1 - g) * f, blue: b + (1 - b) * f, alpha: a)
    }
}

extension Color {
    func brighten(_ steps: Int) -> Color { Color(UIColor(self).terang(steps)) }
}
