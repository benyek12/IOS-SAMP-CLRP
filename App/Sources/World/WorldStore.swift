import Foundation
import SwiftUI
import UIKit

/// Menahan layar supaya tidak mati sendiri selama ada yang membutuhkannya (unduhan kota, sedang main).
/// Kalau HP terkunci, iOS menghentikan aplikasi dan unduhan ikut berhenti.
@MainActor
enum LayarNyala {
    private static var alasan: Set<String> = []
    static func minta(_ a: String) { alasan.insert(a); terapkan() }
    static func lepas(_ a: String) { alasan.remove(a); terapkan() }
    private static func terapkan() { UIApplication.shared.isIdleTimerDisabled = !alasan.isEmpty }
}

/// Data dunia 3D yang sudah dibuka (dipakai bersama oleh tampilan 3D). Tidak diubah lagi setelah dimuat.
final class WorldData {
    let index: WorldIndex
    let img: ImgArchive
    let tex: TexSet
    let cols: ColLibrary
    init(index: WorldIndex, img: ImgArchive, tex: TexSet, cols: ColLibrary) {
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
    /// Tambahan: interior GTA dan objek SA-MP (dipakai server untuk mapping). Boleh belum ada.
    @Published var extra: State = .unknown
    private(set) var data: WorldData?
    private var job: Task<Void, Never>?
    private var extraJob: Task<Void, Never>?

    static let bigFiles = ["texdb/gta3.img", "texdb/gta3/gta3.dxt.dat"]
    static let smallFiles = ["texdb/gta3/gta3.dxt.toc", "texdb/gta3/gta3.txt", "data/gta.dat"]
    static let extraBig = ["texdb/gta_int.img", "texdb/gta_int/gta_int.dxt.dat", "texdb/samp.img", "texdb/samp/samp.dxt.dat", "texdb/SAMPCOL.img"]
    static let extraSmall = ["texdb/gta_int/gta_int.dxt.toc", "texdb/gta_int/gta_int.txt", "texdb/samp/samp.dxt.toc", "texdb/samp/samp.txt"]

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
                let p = try await GameFiles.shared.pending(Self.bigFiles + Self.smallFiles + Self.extraBig + Self.extraSmall)
                if !self.busy && self.data == nil { self.state = .missing(download: max(0, p.download - p.partial), disk: p.disk) }
            } catch {
                if !self.busy && self.data == nil { self.state = .failed(Self.pesan(error)) }
            }
        }
    }

    func download() {
        guard !busy else { return }
        state = .downloading(0, "Menyiapkan unduhan…")
        LayarNyala.minta("kota")
        job = Task {
            defer { LayarNyala.lepas("kota") }
            do {
                let files = GameFiles.shared
                let big = Self.bigFiles + Self.extraBig
                let sizes = try await Self.sizes(big)
                let total = max(1, sizes.reduce(0, +))
                var done: Int64 = 0
                for (i, path) in big.enumerated() {
                    let label = Self.label(path)
                    let base = done
                    _ = try await files.install(path) { got in
                        Task { @MainActor in self.report(label, base + got, total) }
                    }
                    done += sizes[i]
                }
                state = .downloading(0.99, "Daftar letak gedung…")
                for p in Self.smallFiles + Self.extraSmall { _ = try await files.data(p) }
                let list = Self.mapList(try await files.data("data/gta.dat"))
                for p in list { _ = try? await files.data(p) }
                load()
            } catch {
                if Task.isCancelled || error is CancellationError { refreshAfterStop() } else { state = .failed(Self.pesan(error)) }
            }
        }
    }

    /// Ukuran unduhan tiap file; berhenti dari awal kalau ruang di HP pasti tidak cukup.
    private static func sizes(_ paths: [String]) async throws -> [Int64] {
        let files = GameFiles.shared
        var out: [Int64] = []
        var perlu: Int64 = 0
        var terbesar: Int64 = 0
        for path in paths {
            let p = try await files.pending([path])
            out.append(p.download)
            perlu += p.disk
            terbesar = max(terbesar, p.download)
        }
        // file terkompresi disimpan sementara sampai selesai dibuka, jadi perlu ruang ekstra sebesar file terbesar
        perlu += terbesar + (100 << 20)
        if let ada = files.freeSpace(), ada < perlu, out.contains(where: { $0 > 0 }) { throw GameFiles.Failure.noSpace(perlu) }
        return out
    }

    private var lastReport = Date.distantPast
    private func report(_ label: String, _ got: Int64, _ total: Int64) {
        guard case .downloading = state, Date().timeIntervalSince(lastReport) > 0.25 else { return }
        lastReport = Date()
        state = .downloading(min(Double(got) / Double(total), 0.99), "\(label), \(Self.mb(got)) dari \(Self.mb(total))")
    }

    private var lastExtraReport = Date.distantPast
    private func reportExtra(_ label: String, _ got: Int64, _ total: Int64) {
        guard case .downloading = extra, Date().timeIntervalSince(lastExtraReport) > 0.25 else { return }
        lastExtraReport = Date()
        extra = .downloading(min(Double(got) / Double(total), 0.99), "\(label), \(Self.mb(got)) dari \(Self.mb(total))")
    }

    nonisolated static func label(_ path: String) -> String {
        switch path {
        case "texdb/gta3.img": return "Model kota"
        case "texdb/gta3/gta3.dxt.dat": return "Tekstur kota"
        case "texdb/gta_int.img": return "Model interior"
        case "texdb/gta_int/gta_int.dxt.dat": return "Tekstur interior"
        case "texdb/samp.img": return "Model objek SA-MP"
        case "texdb/samp/samp.dxt.dat": return "Tekstur objek SA-MP"
        default: return "Tabrakan objek SA-MP"
        }
    }

    /// Cek tambahan interior/objek setelah kota terbuka.
    private func checkExtra() {
        let files = GameFiles.shared
        if (Self.extraBig + Self.extraSmall).allSatisfy({ files.installedLocally($0) != nil }) { extra = .ready; return }
        Task {
            do {
                let p = try await files.pending(Self.extraBig + Self.extraSmall)
                if case .downloading = self.extra { return }
                self.extra = p.download > 0 ? .missing(download: max(0, p.download - p.partial), disk: p.disk) : .ready
            } catch {
                if case .downloading = self.extra { return }
                self.extra = .failed(Self.pesan(error))
            }
        }
    }

    /// Unduh interior dan objek SA-MP untuk pemain yang sudah punya kota dari versi lama.
    func downloadExtra() {
        if case .downloading = extra { return }
        extra = .downloading(0, "Menyiapkan unduhan…")
        LayarNyala.minta("tambahan")
        extraJob = Task {
            defer { LayarNyala.lepas("tambahan") }
            do {
                let files = GameFiles.shared
                let sizes = try await Self.sizes(Self.extraBig)
                let total = max(1, sizes.reduce(0, +))
                var done: Int64 = 0
                for (i, path) in Self.extraBig.enumerated() {
                    let label = Self.label(path)
                    let base = done
                    _ = try await files.install(path) { got in
                        Task { @MainActor in self.reportExtra(label, base + got, total) }
                    }
                    done += sizes[i]
                }
                for p in Self.extraSmall { _ = try await files.data(p) }
                extra = .ready
                // buka ulang supaya interior dan objek ikut dimuat
                data = nil
                load()
            } catch {
                if Task.isCancelled || error is CancellationError {
                    extra = .unknown
                    checkExtra()
                } else {
                    extra = .failed(Self.pesan(error))
                }
            }
        }
    }

    func cancelExtra() {
        extraJob?.cancel()
        extraJob = nil
    }

    func cancel() {
        job?.cancel()
        job = nil
        cancelExtra()
    }

    func remove() {
        cancel()
        data = nil
        extra = .unknown
        var list: [String] = Self.localMapList() ?? []
        for g in [Self.bigFiles, Self.smallFiles, Self.extraBig, Self.extraSmall, SpriteStore.berkas] { list.append(contentsOf: g) }
        let semua = list
        Task {
            await GameFiles.shared.remove(semua)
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
                case .success(let d):
                    self.data = d; self.state = .ready
                    self.checkExtra()
                    SpriteStore.shared.siapkan()
                case .failure(let e): self.state = .failed(e.message)
                }
            }
        }
    }

    struct LoadError: Error { let message: String }

    nonisolated private static func open() -> Result<WorldData, LoadError> {
        let files = GameFiles.shared
        guard let imgURL = files.installedLocally("texdb/gta3.img") else {
            return .failure(LoadError(message: "File model kota tidak bisa dibuka"))
        }
        // kota dulu, lalu interior dan objek SA-MP kalau sudah diunduh
        var imgURLs = [imgURL]
        for p in ["texdb/gta_int.img", "texdb/samp.img", "texdb/SAMPCOL.img"] {
            if let u = files.installedLocally(p) { imgURLs.append(u) }
        }
        guard let img = ImgArchive(imgURLs), img.files.count >= 1 else {
            return .failure(LoadError(message: "File model kota tidak bisa dibuka"))
        }
        guard let city = texDB(files, "gta3") else {
            return .failure(LoadError(message: "File tekstur kota tidak bisa dibuka"))
        }
        var dbs = [city]
        for n in ["gta_int", "samp"] { if let db = texDB(files, n) { dbs.append(db) } }
        let tex = TexSet(dbs)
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

    nonisolated private static func texDB(_ files: GameFiles, _ name: String) -> TexDB? {
        guard let datURL = files.installedLocally("texdb/\(name)/\(name).dxt.dat"),
              let tocURL = files.installedLocally("texdb/\(name)/\(name).dxt.toc"),
              let txtURL = files.installedLocally("texdb/\(name)/\(name).txt"),
              let toc = try? Data(contentsOf: tocURL), let txt = try? Data(contentsOf: txtURL) else { return nil }
        return TexDB(txt: txt, toc: toc, dat: datURL)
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

    /// Pesan galat yang bisa ditindaklanjuti pemain.
    nonisolated static func pesan(_ e: Error) -> String {
        guard let u = e as? URLError else { return e.localizedDescription }
        switch u.code {
        case .notConnectedToInternet, .dataNotAllowed: return "Tidak ada internet. Sambungkan dulu, lalu lanjutkan"
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
            return "Internet terputus. Bagian yang sudah diunduh tetap tersimpan, ketuk untuk lanjut"
        default: return u.localizedDescription
        }
    }

    nonisolated static func mb(_ v: Int64) -> String { String(format: "%.0f MB", Double(v) / 1_048_576) }
}
