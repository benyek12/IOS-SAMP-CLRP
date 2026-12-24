import SwiftUI
import UIKit

/// Data peta San Andreas: gambar peta SA-MP (SAMP/samaps.txd, 4 ubin DXT1 512x512) dan nama daerah
/// (data/info.zon + data/map.zon + Text/american.gxt), semuanya diambil dari paket game resmi SAMP CLRP.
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

extension MapDecode {
    /// samaps.txd -> gambar peta.
    static func samaps(_ d: Data) throws -> UIImage {
        let side = sisiPeta
        let rgba = try samapsRGBA(d)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: cs,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                               decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw Bad.txd }
        return UIImage(cgImage: cg)
    }
}
