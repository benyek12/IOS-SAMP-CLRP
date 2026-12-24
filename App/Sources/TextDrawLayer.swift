import SwiftUI
import UIKit

/// Textdraw server di kanvas SA-MP 640x448 yang direntangkan ke seluruh layar.
/// Digambar satu kanvas UIKit: letak, urutan, dan area ketuknya sama dengan client PC, dan hanya bagian
/// yang berubah (mis. angka speedometer) yang digambar ulang.
struct TextDrawLayer: UIViewRepresentable {
    var items: [Int: TextDrawItem]
    /// Warna sorot saat server meminta pemain memilih (SelectTextDraw), nil = tidak bisa diketuk.
    var pilih: UInt32?
    var ketuk: (Int) -> Void

    func makeUIView(context: Context) -> KanvasTextDraw {
        let v = KanvasTextDraw()
        SpriteStore.shared.berubah = { [weak v] in v?.setNeedsDisplay() }
        return v
    }

    func updateUIView(_ v: KanvasTextDraw, context: Context) {
        v.ketuk = ketuk
        v.pasang(items)
        v.sorot = pilih
        v.isUserInteractionEnabled = pilih != nil
    }

    static func dismantleUIView(_ v: KanvasTextDraw, coordinator: ()) {
        SpriteStore.shared.berubah = nil
    }
}

final class KanvasTextDraw: UIView {
    var ketuk: ((Int) -> Void)?
    var sorot: UInt32?

    /// Hasil tata letak satu textdraw (titik layar).
    private struct Letak {
        var item: TextDrawItem
        var isi: CGRect          // teks / gambar
        var kotak: CGRect?       // kotak latar
        var sentuh: CGRect
        var kotor: CGRect        // daerah yang perlu digambar ulang kalau berubah
        var teks: NSAttributedString?
        var garis: NSAttributedString?   // garis tepi / bayangan (satu warna)
        var regang: CGFloat = 1
        var geser: CGPoint = .zero       // bayangan
    }

    private var items: [Int: TextDrawItem] = [:]
    private var letak: [Int: Letak] = [:]
    private var urut: [Int] = []
    private var ukuran = CGSize.zero
    private var ditekan: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        contentScaleFactor = min(2, UIScreen.main.scale)
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    func pasang(_ baru: [Int: TextDrawItem]) {
        guard baru != items else { return }
        var kotor = CGRect.null
        for (id, lama) in items where baru[id] != lama {
            if let l = letak[id] { kotor = kotor.union(l.kotor) }
            letak[id] = nil
        }
        if Set(baru.keys) != Set(items.keys) { urut = baru.keys.sorted() }
        items = baru
        guard ukuran.width > 0 else { return }
        for (id, t) in baru where letak[id] == nil {
            let l = susun(t)
            letak[id] = l
            kotor = kotor.union(l.kotor)
        }
        if !kotor.isNull { setNeedsDisplay(kotor.insetBy(dx: -2, dy: -2)) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != ukuran else { return }
        ukuran = bounds.size
        letak = items.mapValues { susun($0) }
        setNeedsDisplay()
    }

    // MARK: tata letak

    private var sx: CGFloat { ukuran.width / 640 }
    private var sy: CGFloat { ukuran.height / 448 }

    /// Huruf pengganti untuk 4 gaya huruf GTA, dan lebar rata-rata huruf aslinya (satuan GTA).
    private static func huruf(_ style: Int) -> (nama: String, lebar: CGFloat) {
        switch style {
        case 0: return ("ChakraPetch-Bold", 22)
        case 2: return ("ChakraPetch-Bold", 20)
        case 3: return ("BarlowCondensed-ExtraBoldItalic", 20)
        default: return ("BarlowCondensed-Bold", 19)
        }
    }

    private static var rasio: [String: (tinggi: CGFloat, lebar: CGFloat)] = [:]
    /// Tinggi huruf besar dan lebar rata-rata per huruf untuk ukuran 1 titik.
    private static func ukur(_ nama: String) -> (tinggi: CGFloat, lebar: CGFloat) {
        if let r = rasio[nama] { return r }
        let f = UIFont(name: nama, size: 100) ?? .boldSystemFont(ofSize: 100)
        let contoh = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        let w = (contoh as NSString).size(withAttributes: [.font: f]).width / CGFloat(contoh.count)
        let r = (max(0.4, f.capHeight / 100), max(0.2, w / 100))
        rasio[nama] = r
        return r
    }

    /// Gaya 2 GTA hanya punya huruf besar. Kode ~x~ dibiarkan.
    private static func besarkan(_ s: String) -> String { s.uppercased() }

    private func susun(_ t: TextDrawItem) -> Letak {
        let x = CGFloat(t.x) * sx, y = CGFloat(t.y) * sy
        if t.style == 4 || t.style == 5 {
            let w = CGFloat(t.textX) * sx, h = CGFloat(t.textY) * sy
            let r = CGRect(x: x, y: y, width: w, height: h).standardized
            return Letak(item: t, isi: r, kotak: nil, sentuh: r, kotor: r)
        }
        // bit perataan SA-MP: 2 kiri, 4 kanan, 8 tengah. rata: 1 kiri, 2 tengah, 3 kanan
        let rata = t.flags & 4 != 0 ? 3 : (t.flags & 8 != 0 ? 2 : 1)
        let lh = max(3, 9 * CGFloat(t.letterY) * sy)
        let (nama, lebarHuruf) = Self.huruf(t.style)
        let r = Self.ukur(nama)
        let besar = max(3, 7.3 * CGFloat(t.letterY) * sy / r.tinggi)
        let font = UIFont(name: nama, size: besar) ?? .boldSystemFont(ofSize: besar)
        let regang = min(3, max(0.35, lebarHuruf * CGFloat(t.letterX) * sx / (r.lebar * besar)))

        let par = NSMutableParagraphStyle()
        par.alignment = rata == 2 ? .center : (rata == 3 ? .right : .left)
        par.minimumLineHeight = lh
        par.maximumLineHeight = lh
        par.lineBreakMode = .byWordWrapping

        let dasar = UIColor(rgba: t.letterColor)
        let potongan = SampText.potongan(t.style == 2 ? Self.besarkan(t.text) : t.text)
        let teks = NSMutableAttributedString()
        for p in potongan {
            // warna ~x~ memakai tembus pandang warna huruf
            let c = p.warna.map { UIColor(rgba: $0 << 8 | (t.letterColor & 0xFF)) } ?? dasar
            teks.append(NSAttributedString(string: p.teks, attributes: [.font: font, .paragraphStyle: par, .foregroundColor: c.terang(p.terang)]))
        }

        // lebar baris: rata kiri sampai textX, rata tengah selebar textY, rata kanan mulai textX
        let bebas = 1280 * sx
        var batas: CGFloat
        switch rata {
        case 2: batas = t.textY > 0 ? CGFloat(t.textY) * sx : bebas
        case 3: batas = t.textX < t.x ? CGFloat(t.x - t.textX) * sx : bebas
        default: batas = t.textX > t.x ? CGFloat(t.textX - t.x) * sx : bebas
        }
        let kotakLebar = batas
        // GTA tidak pernah memotong di tengah kata
        let polos = potongan.map(\.teks).joined()
        let terpanjang = polos.split(whereSeparator: { $0 == " " || $0 == "\n" })
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        batas = max(batas, terpanjang * regang + 2)
        let muat = teks.boundingRect(with: CGSize(width: batas / regang, height: 10_000),
                                     options: [.usesLineFragmentOrigin], context: nil)
        let baris = max(1, (muat.height / lh).rounded())
        let tinggi = baris * lh

        let kiri: CGFloat
        switch rata {
        case 2: kiri = x - batas / 2
        case 3: kiri = x - batas
        default: kiri = x
        }
        // garis dasar huruf GTA ada di sekitar 7,8/9 tinggi baris
        let turun = lh * 0.87 - (lh + font.descender)
        let isi = CGRect(x: kiri, y: y + turun, width: batas, height: tinggi + lh)

        var kotak: CGRect?
        if t.flags & 1 != 0 {
            let px = 3 * min(sx, sy)
            switch rata {
            case 2: kotak = CGRect(x: x - kotakLebar / 2 - px, y: y - px, width: kotakLebar + px * 2, height: tinggi + px * 2)
            case 3: kotak = CGRect(x: x - kotakLebar - px, y: y - px, width: kotakLebar + px * 2, height: tinggi + px * 2)
            default: kotak = CGRect(x: x - px, y: y - px, width: kotakLebar + px * 2, height: tinggi + px * 2)
            }
        }

        // daerah ketuk seperti SA-MP: rata tengah memakai textX sebagai tinggi dan textY sebagai lebar
        var sentuh: CGRect
        switch rata {
        case 2: sentuh = CGRect(x: x - CGFloat(t.textY) * sx / 2, y: y, width: CGFloat(t.textY) * sx, height: CGFloat(t.textX) * sy)
        case 3: sentuh = CGRect(x: CGFloat(t.textX) * sx, y: y, width: x - CGFloat(t.textX) * sx, height: CGFloat(t.textY) * sy)
        default: sentuh = CGRect(x: x, y: y, width: CGFloat(t.textX) * sx - x, height: CGFloat(t.textY) * sy)
        }
        let lebarTeks = min(batas, muat.width * regang)
        let kiriTeks = rata == 2 ? x - lebarTeks / 2 : (rata == 3 ? x - lebarTeks : x)
        let teksnya = CGRect(x: kiriTeks, y: y, width: lebarTeks, height: tinggi)
        let terlihat = kotak.map { $0.union(teksnya) } ?? teksnya
        if sentuh.width <= 1 || sentuh.height <= 1 || sentuh.width > ukuran.width * 1.5 || sentuh.height > ukuran.height * 1.5 {
            sentuh = terlihat
        } else {
            sentuh = sentuh.union(terlihat)
        }

        var garis: NSAttributedString?
        var geser = CGPoint.zero
        if t.backColor & 0xFF != 0, t.outline > 0 || t.shadow > 0 {
            let g = NSMutableAttributedString(string: polos, attributes: [.font: font, .paragraphStyle: par,
                                                                          .foregroundColor: UIColor(rgba: t.backColor)])
            if t.outline > 0 {
                let tebal = min(3, CGFloat(t.outline)) * 0.9
                g.addAttributes([.strokeWidth: tebal * 2 / besar * 100, .strokeColor: UIColor(rgba: t.backColor)],
                                range: NSRange(location: 0, length: g.length))
            } else {
                let d = min(4, CGFloat(t.shadow)) * 0.8
                geser = CGPoint(x: d, y: d)
            }
            garis = g
        }

        var kotor = teksnya.insetBy(dx: -8, dy: -lh)
        if let kotak { kotor = kotor.union(kotak) }
        return Letak(item: t, isi: isi, kotak: kotak, sentuh: sentuh, kotor: kotor, teks: teks, garis: garis, regang: regang, geser: geser)
    }

    // MARK: gambar

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        for id in urut {
            guard let l = letak[id], l.kotor.intersects(rect) else { continue }
            let t = l.item
            let warna = ditekan == id ? (sorot ?? t.letterColor) : t.letterColor
            if t.style == 4 { gambarSprite(l, warna); continue }
            if t.style == 5 { gambarModel(l, disorot: ditekan == id); continue }
            if let k = l.kotak, t.boxColor & 0xFF != 0 {
                UIColor(rgba: t.boxColor).setFill()
                UIRectFillUsingBlendMode(k, .normal)
            }
            if let g = l.garis { tulis(g, l, ctx, l.geser) }
            if ditekan == id, let teks = l.teks {
                let s = NSMutableAttributedString(attributedString: teks)
                s.addAttribute(.foregroundColor, value: UIColor(rgba: warna), range: NSRange(location: 0, length: s.length))
                tulis(s, l, ctx, .zero)
            } else if let teks = l.teks, t.letterColor & 0xFF != 0 {
                tulis(teks, l, ctx, .zero)
            }
        }
    }

    /// Tulis teks yang diregangkan mendatar.
    private func tulis(_ s: NSAttributedString, _ l: Letak, _ ctx: CGContext, _ geser: CGPoint) {
        ctx.saveGState()
        ctx.translateBy(x: l.isi.minX + geser.x, y: l.isi.minY + geser.y)
        ctx.scaleBy(x: l.regang, y: 1)
        s.draw(with: CGRect(x: 0, y: 0, width: l.isi.width / l.regang, height: l.isi.height),
               options: [.usesLineFragmentOrigin], context: nil)
        ctx.restoreGState()
    }

    private func gambarSprite(_ l: Letak, _ warna: UInt32) {
        let alfa = CGFloat(warna & 0xFF) / 255
        guard alfa > 0 else { return }
        let nama = l.item.text
        if SpriteStore.polos(nama) {
            UIColor(rgba: warna).setFill()
            UIRectFillUsingBlendMode(l.isi, .normal)
            return
        }
        switch SpriteStore.shared.gambar(nama, warna: warna) {
        case .ada(let g):
            g.draw(in: l.isi, blendMode: .normal, alpha: alfa)
        case .belum: break
        case .tidakAda:
            // gambar tidak ada di paket HP: lingkaran untuk sprite bulat yang umum, kotak tipis untuk lainnya
            let kecil = nama.lowercased()
            UIColor(rgba: warna).withAlphaComponent(alfa * 0.8).setFill()
            if kecil.contains("chit") || kecil.contains("ball") || kecil.contains("circle") {
                UIBezierPath(ovalIn: l.isi).fill()
            } else {
                UIColor(rgba: warna).withAlphaComponent(alfa * 0.25).setFill()
                UIRectFillUsingBlendMode(l.isi, .normal)
            }
        }
    }

    /// Pratinjau model (gaya 5): latar dan ikon menurut jenis modelnya.
    private func gambarModel(_ l: Letak, disorot: Bool) {
        let t = l.item
        if t.backColor & 0xFF != 0 {
            UIColor(rgba: t.backColor).setFill()
            UIRectFillUsingBlendMode(l.isi, .normal)
        }
        let ikon: String
        switch t.model {
        case 0...311: ikon = "person.fill"
        case 331...371: ikon = "scope"
        case 400...611: ikon = "car.fill"
        case 1000...1193: ikon = "wrench.and.screwdriver.fill"
        default: ikon = "cube.fill"
        }
        let sisi = min(l.isi.width, l.isi.height) * 0.6
        if sisi > 4, t.letterColor & 0xFF != 0,
           let g = UIImage(systemName: ikon)?.withTintColor(UIColor(rgba: t.letterColor), renderingMode: .alwaysOriginal) {
            let k = min(sisi / max(1, g.size.width), sisi / max(1, g.size.height))
            let w = g.size.width * k, h = g.size.height * k
            g.draw(in: CGRect(x: l.isi.midX - w / 2, y: l.isi.midY - h / 2, width: w, height: h))
        }
        if disorot, let sorot {
            UIColor(rgba: sorot | 0xFF).setStroke()
            let p = UIBezierPath(rect: l.isi.insetBy(dx: 1, dy: 1))
            p.lineWidth = 2
            p.stroke()
        }
    }

    // MARK: ketuk

    /// Textdraw yang kena jari: yang tepat di bawah jari dulu (paling atas), lalu yang terdekat.
    private func cari(_ p: CGPoint) -> Int? {
        for id in urut.reversed() {
            if let l = letak[id], l.item.selectable, l.sentuh.contains(p) { return id }
        }
        var terbaik: (id: Int, jarak: CGFloat)?
        for id in urut {
            guard let l = letak[id], l.item.selectable else { continue }
            let dx = max(l.sentuh.minX - p.x, 0, p.x - l.sentuh.maxX)
            let dy = max(l.sentuh.minY - p.y, 0, p.y - l.sentuh.maxY)
            let d = hypot(dx, dy)
            if d < 22, d < (terbaik?.jarak ?? .infinity) { terbaik = (id, d) }
        }
        return terbaik?.id
    }

    private func tekan(_ id: Int?) {
        guard ditekan != id else { return }
        for i in [ditekan, id] { if let i, let l = letak[i] { setNeedsDisplay(l.kotor.insetBy(dx: -3, dy: -3)) } }
        ditekan = id
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = touches.first { tekan(cari(t.location(in: self))) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = touches.first { tekan(cari(t.location(in: self))) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let id = ditekan
        tekan(nil)
        if let id { ketuk?(id) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { tekan(nil) }
}
