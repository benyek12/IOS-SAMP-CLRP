import Foundation
import SwiftUI

/// Data dunia 3D yang sudah dibuka (dipakai bersama oleh tampilan 3D). Tidak diubah lagi setelah dimuat.
final class WorldData {
    let index: WorldIndex
    let img: ImgArchive
    let tex: TexDB
    let cols: ColLibrary
    init(index: WorldIndex, img: ImgArchive, tex: TexDB, cols: ColLibrary) {
        self.index = index; self.img = img; self.tex = tex; self.cols = cols
    }
}

/// Mengunduh dan memuat file kota dari paket game resmi (gta.zip yang sama dengan client Android).
/// Hanya model, tekstur, dan letak gedung yang diambil, sekitar 244 MB unduhan.
@MainActor
final class WorldStore: ObservableObject {
    static let shared = WorldStore()

    enum State: Equatable {
        case unknown
        case missing(download: Int64, disk: Int64)
        case downloading(Double, String)
        case loading
        case ready
        case failed(String)
    }

    @Published var state: State = .unknown
    private(set) var data: WorldData?
    private var job: Task<Void, Never>?

    static let bigFiles = ["texdb/gta3.img", "texdb/gta3/gta3.dxt.dat"]
    static let smallFiles = ["texdb/gta3/gta3.dxt.toc", "texdb/gta3/gta3.txt", "data/gta.dat"]

    var isReady: Bool { state == .ready }
    var busy: Bool {
        switch state { case .downloading, .loading: return true; default: return false }
    }

    /// Dipanggil saat app dibuka atau halaman pengaturan dibuka: muat kalau file sudah lengkap di HP,
    /// kalau belum hitung ukuran unduhan.
    func refresh() {
        guard !busy, data == nil else { return }
        let files = GameFiles.shared
        if let list = Self.localMapList(), Self.bigFiles.allSatisfy({ files.installedLocally($0) != nil }),
           (Self.smallFiles + list).allSatisfy({ files.installedLocally($0) != nil }) {
            load()
            return
        }
        Task {
            do {
                let p = try await GameFiles.shared.pending(Self.bigFiles + Self.smallFiles)
                if !self.busy && self.data == nil { self.state = .missing(download: p.download, disk: p.disk) }
            } catch {
                if !self.busy && self.data == nil { self.state = .failed(error.localizedDescription) }
            }
        }
    }

    func download() {
        guard !busy else { return }
        state = .downloading(0, "Menyiapkan unduhan…")
        job = Task {
            do {
                let files = GameFiles.shared
                var sizes: [Int64] = []
                for path in Self.bigFiles { sizes.append(try await files.pending([path]).download) }
                let total = max(1, sizes.reduce(0, +))
                var done: Int64 = 0
                for (i, path) in Self.bigFiles.enumerated() {
                    let label = i == 0 ? "Model kota" : "Tekstur kota"
                    let base = done
                    _ = try await files.install(path) { got in
                        Task { @MainActor in self.report(label, base + got, total) }
                    }
                    done += sizes[i]
                }
                state = .downloading(0.99, "Daftar letak gedung…")
                for p in Self.smallFiles { _ = try await files.data(p) }
                let list = Self.mapList(try await files.data("data/gta.dat"))
                for p in list { _ = try? await files.data(p) }
                load()
            } catch is CancellationError {
                refreshAfterStop()
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private var lastReport = Date.distantPast
    private func report(_ label: String, _ got: Int64, _ total: Int64) {
        guard case .downloading = state, Date().timeIntervalSince(lastReport) > 0.25 else { return }
        lastReport = Date()
        state = .downloading(min(Double(got) / Double(total), 0.99), "\(label) · \(Self.mb(got)) / \(Self.mb(total))")
    }

    func cancel() {
        job?.cancel()
        job = nil
    }

    func remove() {
        cancel()
        data = nil
        let list = Self.localMapList() ?? []
        Task {
            await GameFiles.shared.remove(Self.bigFiles + Self.smallFiles + list)
            self.state = .unknown
            self.refresh()
        }
    }

    private func refreshAfterStop() {
        state = .unknown
        refresh()
    }

    private func load() {
        state = .loading
        Task.detached(priority: .userInitiated) {
            let result = Self.open()
            await MainActor.run {
                switch result {
                case .success(let d): self.data = d; self.state = .ready
                case .failure(let e): self.state = .failed(e.message)
                }
            }
        }
    }

    struct LoadError: Error { let message: String }

    nonisolated private static func open() -> Result<WorldData, LoadError> {
        let files = GameFiles.shared
        guard let imgURL = files.installedLocally("texdb/gta3.img"), let img = ImgArchive(imgURL) else {
            return .failure(LoadError(message: "File model kota tidak bisa dibuka"))
        }
        guard let datURL = files.installedLocally("texdb/gta3/gta3.dxt.dat"),
              let tocURL = files.installedLocally("texdb/gta3/gta3.dxt.toc"),
              let txtURL = files.installedLocally("texdb/gta3/gta3.txt"),
              let toc = try? Data(contentsOf: tocURL), let txt = try? Data(contentsOf: txtURL),
              let tex = TexDB(txt: txt, toc: toc, dat: datURL) else {
            return .failure(LoadError(message: "File tekstur kota tidak bisa dibuka"))
        }
        guard let list = localMapList() else { return .failure(LoadError(message: "Daftar peta (gta.dat) tidak ada")) }
        let index = WorldIndex()
        for p in list where p.lowercased().hasSuffix(".ide") {
            if let u = files.installedLocally(p), let d = try? Data(contentsOf: u) { index.addIDE(String(decoding: d, as: UTF8.self)) }
        }
        var parents: [String: (first: Int, count: Int)] = [:]
        for p in list where p.lowercased().hasSuffix(".ipl") {
            guard let u = files.installedLocally(p), let d = try? Data(contentsOf: u) else { continue }
            let r = index.addIPL(String(decoding: d, as: UTF8.self))
            let base = (p as NSString).lastPathComponent.lowercased().replacingOccurrences(of: ".ipl", with: "")
            parents[base] = r
        }
        // IPL biner di dalam IMG: <induk>_stream<N>.ipl
        for name in img.items.keys.sorted() where name.hasSuffix(".ipl") {
            guard let d = img.read(name) else { continue }
            var parent: (first: Int, count: Int)?
            if let r = name.range(of: "_stream") { parent = parents[String(name[..<r.lowerBound])] }
            index.addBinaryIPL(d, parentFirst: parent?.first, parentCount: parent?.count ?? 0)
        }
        index.finish()
        if index.instances.isEmpty { return .failure(LoadError(message: "Letak gedung tidak terbaca")) }
        return .success(WorldData(index: index, img: img, tex: tex, cols: ColLibrary(img: img)))
    }

    /// IDE dan IPL yang disebut di gta.dat, ditulis sebagai jalur di paket (data/maps/...).
    nonisolated static func mapList(_ gtaDat: Data) -> [String] {
        var out: [String] = []
        for raw in String(decoding: gtaDat, as: UTF8.self).split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] == "IDE" || parts[0] == "IPL" else { continue }
            out.append(parts[1].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/"))
        }
        return out
    }

    nonisolated static func localMapList() -> [String]? {
        guard let u = GameFiles.shared.installedLocally("data/gta.dat"), let d = try? Data(contentsOf: u) else { return nil }
        return mapList(d)
    }

    nonisolated static func mb(_ v: Int64) -> String { String(format: "%.0f MB", Double(v) / 1_048_576) }
}
