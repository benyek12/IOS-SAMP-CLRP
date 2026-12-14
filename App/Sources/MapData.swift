import SwiftUI
import UIKit

/// Data peta San Andreas: gambar peta SA-MP (SAMP/samaps.txd, 4 ubin DXT1 512x512) dan nama daerah
/// (data/info.zon + data/map.zon + Text/american.gxt), semuanya diambil dari paket game resmi SAMP CLRP.
struct MapZone: Codable {
    var name: String
    var boxes: [[Float]]  // x0, y0, x1, y1
}

@MainActor
final class MapAssets: ObservableObject {
    static let shared = MapAssets()
    enum State: Equatable { case idle, loading(String), ready, failed(String) }

    @Published var state: State = .idle
    @Published var image: UIImage?
    var zones: [MapZone] = []
    var cities: [MapZone] = []

    static let world: Float = 3000

    private var cacheDir: URL {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("peta", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func load() {
        switch state { case .loading, .ready: return; default: break }
        state = .loading("Memuat peta...")
        Task { await run() }
    }

    func retry() { state = .idle; load() }

    private func run() async {
        let png = cacheDir.appendingPathComponent("samaps-v1.png")
        let zj = cacheDir.appendingPathComponent("zones-v1.json")
        if let img = UIImage(contentsOfFile: png.path),
           let d = try? Data(contentsOf: zj),
           let z = try? JSONDecoder().decode([String: [MapZone]].self, from: d) {
            image = img; zones = z["zones"] ?? []; cities = z["cities"] ?? []
            state = .ready
            return
        }
        do {
            state = .loading("Mengunduh gambar peta (±530 KB)...")
            let txd = try await GameFiles.shared.data("SAMP/samaps.txd")
            let img = try await Task.detached(priority: .userInitiated) { try MapDecode.samaps(txd) }.value
            image = img
            if let d = img.pngData() { try? d.write(to: png, options: .atomic) }
            state = .loading("Mengunduh nama daerah...")
            do {
                let gxtData = try await GameFiles.shared.data("Text/american.gxt")
                let info = try await GameFiles.shared.data("data/info.zon")
                let map = try await GameFiles.shared.data("data/map.zon")
                let result = await Task.detached(priority: .userInitiated) { () -> ([MapZone], [MapZone]) in
                    let gxt = MapDecode.gxt(gxtData)
                    return (MapDecode.zones(info, gxt), MapDecode.zones(map, gxt))
                }.value
                zones = result.0; cities = result.1
                if let d = try? JSONEncoder().encode(["zones": zones, "cities": cities]) { try? d.write(to: zj, options: .atomic) }
            } catch {
                // peta tetap bisa dipakai tanpa nama daerah
            }
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Nama daerah tempat titik berada ("Ganton, Los Santos").
    func placeName(x: Float, y: Float) -> String {
        let parts = [Self.zoneAt(zones, x, y), Self.zoneAt(cities, x, y)].compactMap { $0 }
        var seen = Set<String>()
        let uniq = parts.filter { seen.insert($0).inserted }
        return uniq.isEmpty ? "San Andreas" : uniq.joined(separator: ", ")
    }

    static func zoneAt(_ list: [MapZone], _ x: Float, _ y: Float) -> String? {
        var best: String?
        var bestArea = Float.greatestFiniteMagnitude
        for z in list {
            for b in z.boxes where b.count == 4 && x >= b[0] && x <= b[2] && y >= b[1] && y <= b[3] {
                let a = (b[2] - b[0]) * (b[3] - b[1])
                if a < bestArea { bestArea = a; best = z.name }
            }
        }
        return best
    }

    /// Koordinat dunia -> 0..1 pada gambar peta.
    static func unit(_ x: Float, _ y: Float) -> CGPoint {
        CGPoint(x: CGFloat((x + world) / (2 * world)), y: CGFloat((world - y) / (2 * world)))
    }
    static func worldOf(_ u: CGPoint) -> (Float, Float) {
        (Float(u.x) * 2 * world - world, world - Float(u.y) * 2 * world)
    }
}

enum MapDecode {
    enum Bad: LocalizedError {
        case txd
        var errorDescription: String? { "Gambar peta tidak bisa dibaca" }
    }

    /// samaps.txd -> gambar 1024x1024 (ubin 1 kiri atas, 2 kanan atas, 3 kiri bawah, 4 kanan bawah).
    static func samaps(_ d: Data) throws -> UIImage {
        let side = 1024
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        var found = 0
        var o = 28  // TXD: header 12 + struct 12 + 4
        while o + 24 <= d.count {
            let type = d.u32(o), size = Int(d.u32(o + 8))
            guard type == 0x15, o + 12 + size <= d.count else { break }
            let so = o + 24
            if so + 92 <= d.count {
                let name = String(decoding: d.subdata(in: so + 8..<so + 40).prefix { $0 != 0 }, as: UTF8.self)
                let w = Int(d.u16(so + 80)), h = Int(d.u16(so + 82))
                let len = Int(d.u32(so + 88))
                let four = d.subdata(in: so + 76..<so + 80)
                if name.hasPrefix("gtasamapbit"), let idx = Int(name.dropFirst(11)), (1...4).contains(idx),
                   w == 512, h == 512, four == Data("DXT1".utf8), so + 92 + len <= d.count, len >= w * h / 2 {
                    let ox = ((idx - 1) % 2) * 512, oy = ((idx - 1) / 2) * 512
                    dxt1(d, at: so + 92, w: w, h: h, into: &rgba, side: side, ox: ox, oy: oy)
                    found += 1
                }
            }
            o += 12 + size
        }
        guard found == 4 else { throw Bad.txd }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: cs,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                               decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw Bad.txd }
        return UIImage(cgImage: cg)
    }

    private static func dxt1(_ d: Data, at start: Int, w: Int, h: Int, into px: inout [UInt8], side: Int, ox: Int, oy: Int) {
        d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            var p = start
            var cols = [(UInt8, UInt8, UInt8)](repeating: (0, 0, 0), count: 4)
            func rgb(_ c: UInt16) -> (UInt8, UInt8, UInt8) {
                (UInt8((Int(c >> 11) & 31) * 255 / 31), UInt8((Int(c >> 5) & 63) * 255 / 63), UInt8((Int(c) & 31) * 255 / 31))
            }
            for by in stride(from: 0, to: h, by: 4) {
                for bx in stride(from: 0, to: w, by: 4) {
                    let c0 = UInt16(b[p]) | UInt16(b[p + 1]) << 8
                    let c1 = UInt16(b[p + 2]) | UInt16(b[p + 3]) << 8
                    let bits = UInt32(b[p + 4]) | UInt32(b[p + 5]) << 8 | UInt32(b[p + 6]) << 16 | UInt32(b[p + 7]) << 24
                    p += 8
                    let a = rgb(c0), z = rgb(c1)
                    cols[0] = a; cols[1] = z
                    if c0 > c1 {
                        cols[2] = (UInt8((2 * Int(a.0) + Int(z.0)) / 3), UInt8((2 * Int(a.1) + Int(z.1)) / 3), UInt8((2 * Int(a.2) + Int(z.2)) / 3))
                        cols[3] = (UInt8((Int(a.0) + 2 * Int(z.0)) / 3), UInt8((Int(a.1) + 2 * Int(z.1)) / 3), UInt8((Int(a.2) + 2 * Int(z.2)) / 3))
                    } else {
                        cols[2] = (UInt8((Int(a.0) + Int(z.0)) / 2), UInt8((Int(a.1) + Int(z.1)) / 2), UInt8((Int(a.2) + Int(z.2)) / 2))
                        cols[3] = (0, 0, 0)
                    }
                    for i in 0..<16 {
                        let c = cols[Int((bits >> (2 * UInt32(i))) & 3)]
                        let q = ((oy + by + i / 4) * side + ox + bx + i % 4) * 4
                        px[q] = c.0; px[q + 1] = c.1; px[q + 2] = c.2; px[q + 3] = 255
                    }
                }
            }
        }
    }

    /// Tabel MAIN dari american.gxt: JAMCRC kunci -> teks.
    static func gxt(_ d: Data) -> [UInt32: String] {
        guard d.count > 24, d.subdata(in: 4..<8) == Data("TABL".utf8) else { return [:] }
        let bits = Int(d.u16(2))
        let mainOff = Int(d.u32(12 + 8))
        guard mainOff + 8 < d.count, d.subdata(in: mainOff..<mainOff + 4) == Data("TKEY".utf8) else { return [:] }
        let keySize = Int(d.u32(mainOff + 4))
        let keys = mainOff + 8
        let datHead = keys + keySize
        guard datHead + 8 <= d.count, d.subdata(in: datHead..<datHead + 4) == Data("TDAT".utf8) else { return [:] }
        let dat = datHead + 8
        var out: [UInt32: String] = [:]
        for i in 0..<(keySize / 8) {
            let so = Int(d.u32(keys + i * 8)), crc = d.u32(keys + i * 8 + 4)
            var s = dat + so
            guard s >= 0, s < d.count else { continue }
            var str = ""
            if bits == 16 {
                while s + 1 < d.count { let ch = d.u16(s); if ch == 0 { break }; if let u = UnicodeScalar(ch) { str.unicodeScalars.append(u) }; s += 2 }
            } else {
                while s < d.count, d[s] != 0 { str.unicodeScalars.append(UnicodeScalar(d[s])); s += 1 }
            }
            out[crc] = str
        }
        return out
    }

    static func zones(_ d: Data, _ gxt: [UInt32: String]) -> [MapZone] {
        var groups: [(String, [[Float]])] = []
        var index: [String: Int] = [:]
        var inZone = false
        for raw in String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let t = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if t.isEmpty { continue }
            if t.lowercased() == "zone" { inZone = true; continue }
            if t.lowercased() == "end" { inZone = false; continue }
            guard inZone else { continue }
            let f = t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 10, let x1 = Float(f[2]), let y1 = Float(f[3]), let x2 = Float(f[5]), let y2 = Float(f[6]) else { continue }
            let label = f[9].uppercased()
            let box = [min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)]
            if let i = index[label] { groups[i].1.append(box) } else { index[label] = groups.count; groups.append((label, [box])) }
        }
        return groups.compactMap { label, boxes in
            guard let name = gxt[CRC32.of(label) ^ 0xFFFFFFFF] else { return nil }
            let clean = name.replacingOccurrences(of: "~[a-zA-Z]~", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            return clean.isEmpty ? nil : MapZone(name: clean, boxes: boxes)
        }
    }
}
