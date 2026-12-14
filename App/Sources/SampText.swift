import SwiftUI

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
        String(colored(raw).characters)
    }

    /// Warna kode ~r~ ~g~ dst. pada gametext/textdraw.
    private static let tildeColors: [Character: UInt32] = [
        "r": 0xB4191D, "g": 0x36682C, "b": 0x323C7E, "y": 0xE2C063, "p": 0xA86EFC,
        "w": 0xE1E1E1, "l": 0x000000, "s": 0xE1E1E1, "o": 0xE58A2E, "h": 0xFFFFFF,
    ]

    /// Ubah format ~x~ jadi AttributedString. ~n~ jadi baris baru, ~h~ mencerahkan warna.
    static func tilde(_ raw: String, base: Color) -> AttributedString {
        var out = AttributedString()
        var current = base
        var bright = 0
        var buf = ""
        func flush() {
            guard !buf.isEmpty else { return }
            var part = AttributedString(buf)
            part.foregroundColor = bright > 0 ? current.brighten(bright) : current
            out += part
            buf = ""
        }
        let chars = Array(raw)
        var i = 0
        while i < chars.count {
            if chars[i] == "~", i + 2 < chars.count, chars[i + 2] == "~" {
                let code = Character(chars[i + 1].lowercased())
                flush()
                switch code {
                case "n": buf = "\n"; flush()
                case "h": bright += 1
                case "k", "u", "d", "<", ">", "]": break
                default:
                    if let v = tildeColors[code] { current = Color(hex: v); bright = 0 }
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
}

extension Color {
    func brighten(_ steps: Int) -> Color {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let f = CGFloat(steps) * 0.25
        return Color(red: min(1, r + (1 - r) * f), green: min(1, g + (1 - g) * f), blue: min(1, b + (1 - b) * f), opacity: a)
    }
}
