import SwiftUI

struct CatalogEntry: Identifiable, Hashable {
    var id: String
    var name: String
    var description: String
    var author: String
    var version: Int
    var size: Int64
    var isGame: Bool
}

enum ModCatalog {
    static func load() async throws -> [CatalogEntry] {
        var req = URLRequest(url: AppInfo.modpackCatalogURL)
        req.timeoutInterval = 12
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        var out: [CatalogEntry] = []
        func add(_ arr: [[String: Any]]?, game: Bool) {
            for o in arr ?? [] {
                guard let id = o["id"] as? String else { continue }
                out.append(CatalogEntry(id: id, name: String((o["name"] as? String ?? id).prefix(80)),
                                        description: String((o["description"] as? String ?? "").prefix(300)),
                                        author: o["author"] as? String ?? "", version: o["version"] as? Int ?? 1,
                                        size: (o["size"] as? NSNumber)?.int64Value ?? 0,
                                        isGame: game || (o["type"] as? String)?.lowercased() == "game"))
            }
        }
        add(root["gameFiles"] as? [[String: Any]], game: true)
        add(root["modpacks"] as? [[String: Any]], game: false)
        return out
    }

    /// Ada paket berkas khusus iOS di server? Kalau belum ada, kartunya tidak ditampilkan.
    static func adaPaketIOS() async -> Bool {
        var req = URLRequest(url: AppInfo.iosContentURL)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 10
        guard let (_, r) = try? await URLSession.shared.data(for: req) else { return false }
        return (r as? HTTPURLResponse)?.statusCode == 200
    }
}

/// Garasi mod: file kota, skrip Lua, dan katalog mod CLRP.
struct ModView: View {
    @StateObject private var sync = ContentSync()
    @State private var tab = 0
    @State private var adaPaket = false
    @State private var catalog: [CatalogEntry] = []
    @State private var catalogError: String?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                KepalaKomik(judul: "Garasi mod", ket: "Lord Imut cek mod kamu", karakter: "tim_imut", latar: "k_r_imut", tinggi: 190)
                VStack(alignment: .leading, spacing: 16) {
                    NeonChips(options: ["Game", "Skrip", "Katalog"], selected: tab) { tab = $0 }
                    switch tab {
                    case 0:
                        World3DSection()
                        if adaPaket { syncCard }
                    case 1:
                        ScriptsCard()
                        limitsCard
                    default:
                        katalog
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
                .frame(maxWidth: 680)
            }
        }
        .ignoresSafeArea(edges: .top)
        .task {
            adaPaket = await ModCatalog.adaPaketIOS()
            await muat()
        }
    }

    private func muat() async {
        guard catalog.isEmpty, !loading else { return }
        loading = true
        do { catalog = try await ModCatalog.load(); catalogError = nil } catch {
            if !(error is CancellationError) { catalogError = WorldStore.pesan(error) }
        }
        loading = false
    }

    // MARK: katalog

    @ViewBuilder private var katalog: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundColor(Komik.emas)
            Text("Paket di bawah dibuat untuk client Android dan belum bisa dipasang di iPhone. Daftarnya tetap ditampilkan supaya kamu tahu apa yang dipakai pemain lain.")
                .font(.system(size: 13)).foregroundColor(Neon.text)
        }
        .padding(12)
        .background(Sudut(r: 12).fill(Neon.inner))
        if loading { ProgressView().tint(Neon.cyan).frame(maxWidth: .infinity).padding() }
        if let catalogError {
            Text("Katalog tidak bisa dimuat. \(catalogError)").font(.system(size: 13)).foregroundColor(Neon.red)
            NeonOutlineButton(title: "Coba lagi", systemImage: "arrow.clockwise") { Task { await muat() } }
        }
        ForEach(catalog) { e in
            HStack(spacing: 12) {
                Image(gambar(e)).resizable().scaledToFill()
                    .frame(width: 84, height: 74)
                    .clipShape(Miring(k: 10))
                    .overlay(Miring(k: 10).stroke(Komik.tinta, lineWidth: 2))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.name).font(BenyekFont.condensed(19)).foregroundColor(Neon.text).lineLimit(2)
                    if !e.description.isEmpty { Text(e.description).font(.system(size: 12)).foregroundColor(Neon.textDim).lineLimit(3) }
                    Text("v\(e.version) · \(ByteCountFormatter.string(fromByteCount: e.size, countStyle: .file))\(e.author.isEmpty ? "" : " · " + e.author)")
                        .font(.system(size: 11)).foregroundColor(Neon.textDim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Sudut(r: 14).fill(Neon.glass))
            .overlay(Sudut(r: 14).stroke(Neon.edgeSoft, lineWidth: 1.4))
        }
    }

    /// Poster kategori dari kata di nama paketnya.
    private func gambar(_ e: CatalogEntry) -> String {
        let n = (e.name + " " + e.id).lowercased()
        let kata: [(String, [String])] = [
            ("k_p_velg", ["velg", "wheel", "rim"]), ("k_p_timecyc", ["timecyc", "langit", "cuaca", "enb"]),
            ("k_p_senjata", ["senjata", "weapon", "gun"]), ("k_p_animasi", ["anim"]), ("k_p_suara", ["suara", "sound", "audio"]),
            ("k_p_aksesoris", ["aksesoris", "accessor", "topi"]), ("k_p_kendaraan", ["mobil", "motor", "kendaraan", "vehicle", "car"]),
            ("k_r_kiddo", ["skin", "ped"]),
        ]
        return kata.first { $0.1.contains { n.contains($0) } }?.0 ?? "k_p_tekstur"
    }

    // MARK: paket iOS

    private var syncCard: some View {
        NeonSection(icon: "tray.and.arrow.down.fill", title: "Berkas permainan", subtitle: "Hanya mengambil yang berubah") {
            switch sync.state {
            case .idle:
                EmptyView()
            case .checking:
                Text("Memeriksa berkas…").font(.system(size: 13)).foregroundColor(Neon.text)
            case .downloading:
                BatangMaju(nilai: Double(sync.bytesDone) / Double(max(1, sync.bytesTotal)))
                Text("\(sync.done) dari \(sync.changed) berkas").font(.system(size: 12)).foregroundColor(Neon.text)
            case .done:
                Text(sync.changed == 0 ? "Semua \(sync.total) berkas sudah terbaru" : "\(sync.changed) berkas diperbarui")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(Neon.green)
            case .failed(let m):
                Text(m).font(.system(size: 13)).foregroundColor(Neon.red)
            }
            let jalan = sync.state == .downloading || sync.state == .checking
            NeonOutlineButton(title: jalan ? "Batal" : "Periksa berkas", systemImage: jalan ? "xmark" : "arrow.down.circle") {
                if jalan { sync.cancel() } else { sync.start() }
            }
        }
    }

    private var limitsCard: some View {
        NeonSection(icon: "exclamationmark", title: "Beda dengan Android", subtitle: "Aturan dari iOS") {
            Text("iOS tidak mengizinkan aplikasi menambal kode saat berjalan, jadi CLEO dan MonetLoader tidak bisa dipakai di iPhone. Sebagai gantinya, skrip Lua dijalankan oleh penerjemah Lua di dalam aplikasi, dengan perintah yang meniru MoonLoader.")
                .font(.system(size: 13)).foregroundColor(Neon.textDim)
        }
    }
}
