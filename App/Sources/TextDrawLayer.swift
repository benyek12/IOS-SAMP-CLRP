import SwiftUI

/// Menggambar textdraw server di kanvas virtual SA-MP 640x448, diskalakan ke layar.
struct TextDrawLayer: View {
    @EnvironmentObject var session: SampSession

    var body: some View {
        GeometryReader { geo in
            let sx = geo.size.width / 640
            let sy = geo.size.height / 448
            let selecting = session.tdSelectColor != nil
            ZStack(alignment: .topLeading) {
                ForEach(session.textDraws.keys.sorted(), id: \.self) { id in
                    if let td = session.textDraws[id] {
                        TextDrawView(td: td, sx: sx, sy: sy,
                                     highlight: selecting && td.selectable ? session.tdSelectColor : nil) {
                            if selecting && td.selectable { session.clickTextDraw(td.tdId) }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(session.tdSelectColor != nil)
    }
}

struct TextDrawView: View {
    let td: SampTextDraw
    let sx: CGFloat
    let sy: CGFloat
    var highlight: UInt32?
    var tap: () -> Void

    private var align: Int { (td.flags >> 1) & 0x7 }
    private var hasBox: Bool { td.flags & 1 != 0 }
    private var fontSize: CGFloat { max(4, CGFloat(td.letterY) * 11.5 * sy) }

    private var font: Font {
        switch td.style {
        case 0: return BenyekFont.display(fontSize)
        case 2: return BenyekFont.display(fontSize)
        case 3: return BenyekFont.condensedItalic(fontSize * 1.1)
        default: return BenyekFont.condensed(fontSize)
        }
    }

    var body: some View {
        Group {
            if td.style == 4 { sprite } else if td.style == 5 { modelBox } else { textBox }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
    }

    /// Kotak gambar (gaya 4): TextDrawTextSize = lebar & tinggi.
    private var sprite: some View {
        let w = CGFloat(td.textX) * sx, h = CGFloat(td.textY) * sy
        let solid = td.text.lowercased().hasSuffix(":white") || td.text.lowercased().contains("white")
        return Rectangle()
            .fill(Color(rgba: highlight ?? td.letterColor).opacity(solid ? 1 : 0.55))
            .frame(width: abs(w), height: abs(h))
            .position(x: CGFloat(td.x) * sx + w / 2, y: CGFloat(td.y) * sy + h / 2)
    }

    /// Pratinjau model (gaya 5): engine 3D belum ada, tampil sebagai kotak dengan ikon.
    private var modelBox: some View {
        let w = CGFloat(td.textX) * sx, h = CGFloat(td.textY) * sy
        return ZStack {
            Rectangle().fill(Color(rgba: td.backColor))
            Image(systemName: "cube.fill").foregroundColor(Color(rgba: td.letterColor)).font(.system(size: min(abs(w), abs(h)) * 0.4))
            if let highlight { Rectangle().stroke(Color(rgba: highlight), lineWidth: 2) }
        }
        .frame(width: abs(w), height: abs(h))
        .position(x: CGFloat(td.x) * sx + w / 2, y: CGFloat(td.y) * sy + h / 2)
    }

    private var textBox: some View {
        let lines = max(1, td.text.components(separatedBy: "~n~").count)
        let lineH = fontSize * 1.18
        let textH = CGFloat(lines) * lineH
        let x = CGFloat(td.x) * sx
        let y = CGFloat(td.y) * sy
        // Lebar kotak menurut perataan SA-MP.
        var left: CGFloat, width: CGFloat
        switch align {
        case 2: width = max(fontSize * 2, CGFloat(td.textY) * sx); left = x - width / 2
        case 3: left = CGFloat(td.textX) * sx; width = max(fontSize, x - left)
        default: left = x; width = max(fontSize, CGFloat(td.textX) * sx - x)
        }
        if width > 640 * sx { width = 640 * sx - left }
        let color = Color(rgba: highlight ?? td.letterColor)
        let text = Text(SampText.tilde(td.text, base: color)).font(font)
        let shadowOn = td.outline > 0 || td.shadow > 0
        let frameAlign: Alignment = align == 2 ? .top : (align == 3 ? .topTrailing : .topLeading)
        return ZStack(alignment: frameAlign) {
            if hasBox { Rectangle().fill(Color(rgba: td.boxColor)).frame(width: width, height: textH + 4 * sy) }
            text
                .multilineTextAlignment(align == 2 ? .center : (align == 3 ? .trailing : .leading))
                .lineLimit(nil)
                .fixedSize(horizontal: !hasBox, vertical: true)
                .frame(width: hasBox ? width : nil, alignment: frameAlign)
                .shadow(color: shadowOn ? Color(rgba: td.backColor) : .clear, radius: td.outline > 0 ? 0.8 : 0,
                        x: td.outline > 0 ? 0 : CGFloat(td.shadow), y: td.outline > 0 ? 0 : CGFloat(td.shadow))
        }
        .frame(width: (hasBox || align == 2 || align == 3) ? width : nil, alignment: frameAlign)
        .position(x: left + width / 2, y: y + textH / 2)
    }
}
