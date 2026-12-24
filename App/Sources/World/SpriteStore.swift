import Foundation
import UIKit

/// Gambar untuk textdraw bergaya sprite ("LD_BEAT:chit") dan gambar dari model custom server ("mdl-2001:nama").
/// Sumbernya database tekstur kecil di paket game (3 MB), diunduh sekali setelah kota siap.
final class SpriteStore {
    static let shared = SpriteStore()
    static let berkas = ["texdb/txd/txd.dxt.dat", "texdb/txd/txd.dxt.toc", "texdb/txd/txd.txt"]

    enum Hasil { case ada(UIImage), belum, tidakAda }

    private let antrean = DispatchQueue(label: "sprite", qos: .userInitiated)
    private var db: TexDB?            // hanya di `antrean`
    private var custom: [UInt32: [String: TexImage]] = [:]
    // hanya di thread utama
    private var jadi: [String: UIImage] = [:]
    private var gagal: Set<String> = []
    private var jalan: Set<String> = []
    /// Dipanggil di thread utama setelah ada gambar baru.
    var berubah: (() -> Void)?

    /// Warna polos tidak perlu gambar.
    static func polos(_ teks: String) -> Bool { teks.lowercased().hasSuffix(":white") }

    /// Gambar yang sudah dikalikan warna huruf textdraw. Dipanggil di thread utama.
    func gambar(_ teks: String, warna: UInt32) -> Hasil {
        let kunci = teks.lowercased() + String(format: "|%06X", warna >> 8)
        if let g = jadi[kunci] { return .ada(g) }
        if gagal.contains(kunci) { return .tidakAda }
        guard jalan.insert(kunci).inserted else { return .belum }
        antrean.async { [weak self] in
            guard let self else { return }
            let g = self.muat(teks).flatMap { Self.lukis($0, warna) }
            DispatchQueue.main.async {
                self.jalan.remove(kunci)
                if let g {
                    if self.jadi.count > 200 { self.jadi.removeAll() }
                    self.jadi[kunci] = g
                } else { self.gagal.insert(kunci) }
                self.berubah?()
            }
        }
        return .belum
    }

    /// Unduh database sprite kalau belum ada, lalu coba lagi gambar yang tadi belum ketemu.
    func siapkan() {
        Task {
            for p in Self.berkas where GameFiles.shared.installedLocally(p) == nil {
                guard (try? await GameFiles.shared.data(p)) != nil else { return }
            }
            await MainActor.run { self.cobaLagi() }
        }
    }

    /// Berkas baru datang (database sprite atau model custom): yang gagal boleh dicoba lagi.
    func cobaLagi() {
        guard !gagal.isEmpty else { return }
        gagal.removeAll()
        berubah?()
    }

    private func muat(_ teks: String) -> TexImage? {
        let bagian = teks.lowercased().split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let nama = bagian.last, !nama.isEmpty else { return nil }
        let txd = bagian.count == 2 ? bagian[0] : ""
        if txd.hasPrefix("mdl-"), let n = Int(txd.dropFirst(4)) {
            var dff: UInt32 = 0, crc: UInt32 = 0
            var dasar = 0
            guard SampBridge.dlFiles(forModel: -n, dff: &dff, txd: &crc, base: &dasar), crc != 0 else { return nil }
            if custom[crc] == nil, let d = DLStore.shared.data(crc, kind: 2) {
                if custom.count > 12 { custom.removeAll() }
                custom[crc] = PCTxd.read(d)
            }
            return custom[crc]?[nama]
        }
        if db == nil {
            let f = GameFiles.shared
            if let dat = f.installedLocally(Self.berkas[0]), let toc = f.installedLocally(Self.berkas[1]),
               let txt = f.installedLocally(Self.berkas[2]),
               let a = try? Data(contentsOf: txt), let b = try? Data(contentsOf: toc) { db = TexDB(txt: a, toc: b, dat: dat) }
        }
        guard let db, let k = db.resolve(nama, txd: txd) else { return nil }
        return db.load(k)
    }

    private static func lukis(_ t: TexImage, _ warna: UInt32) -> UIImage? {
        let (w, h, asli) = TexDecode.rgba(t, level: 0)
        guard w > 0, h > 0, asli.count >= w * h * 4 else { return nil }
        var px = asli
        let r = UInt32((warna >> 24) & 0xFF), g = UInt32((warna >> 16) & 0xFF), b = UInt32((warna >> 8) & 0xFF)
        if r & g & b != 255 {
            var i = 0
            while i < w * h * 4 {
                px[i] = UInt8(UInt32(px[i]) * r / 255)
                px[i + 1] = UInt8(UInt32(px[i + 1]) * g / 255)
                px[i + 2] = UInt8(UInt32(px[i + 2]) * b / 255)
                i += 4
            }
        }
        guard let sumber = CGDataProvider(data: Data(px) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                               provider: sumber, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
