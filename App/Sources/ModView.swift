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
}

struct ModView: View {
    @StateObject private var sync = ContentSync()
    @State private var catalog: [CatalogEntry] = []
    @State private var catalogError: String?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NeonHero(systemImage: "puzzlepiece.extension.fill", title: "Mod", subtitle: "Berkas server dan paket mod")
                syncCard
                ScriptsCard()
                limitsCard
                Eyebrow(text: "Katalog mod CLRP")
                if loading { ProgressView().tint(Neon.cyan).frame(maxWidth: .infinity) }
                if let catalogError { Text("Katalog tidak bisa dimuat: \(catalogError)").font(.footnote).foregroundColor(Neon.red) }
                ForEach(catalog) { e in
                    NeonCard(glow: 0.25, padding: 12) {
                        HStack {
                            Text(e.name).font(BenyekFont.condensed(17)).foregroundColor(Neon.text)
                            Spacer()
                            Text(e.isGame ? "GAME" : "MOD").font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(e.isGame ? Neon.purple : Neon.blue))
                                .foregroundColor(.white)
                        }
                        if !e.description.isEmpty { Text(e.description).font(.system(size: 12)).foregroundColor(Neon.textDim) }
                        Text("v\(e.version) · \(ByteCountFormatter.string(fromByteCount: e.size, countStyle: .file))\(e.author.isEmpty ? "" : " · " + e.author)")
                            .font(.system(size: 11)).foregroundColor(Neon.textDim)
                        Text("Paket ini dibuat untuk engine Android dan belum bisa dipasang di iOS.")
                            .font(.system(size: 11)).foregroundColor(Neon.magenta.opacity(0.9))
                    }
                }
            }
            .padding(18)
        }
        .task {
            guard catalog.isEmpty else { return }
            loading = true
            do { catalog = try await ModCatalog.load(); catalogError = nil } catch { catalogError = error.localizedDescription }
            loading = false
        }
    }

    private var syncCard: some View {
        NeonCard {
            Eyebrow(text: "Berkas permainan")
            Text("Aplikasi mengunduh sendiri berkas yang dibutuhkan dan hanya mengambil yang berubah. Tidak perlu memasang berkas manual.")
                .font(.system(size: 13)).foregroundColor(Neon.textDim)
            switch sync.state {
            case .idle:
                EmptyView()
            case .checking:
                Label("Memeriksa berkas...", systemImage: "magnifyingglass").foregroundColor(Neon.text)
            case .downloading:
                ProgressView(value: Double(sync.bytesDone), total: Double(max(1, sync.bytesTotal))).tint(Neon.cyan)
                Text("Mengunduh \(sync.done)/\(sync.changed) berkas yang berubah (dari \(sync.total))")
                    .font(.system(size: 12)).foregroundColor(Neon.text)
            case .done:
                Label(sync.changed == 0 ? "Semua \(sync.total) berkas sudah terbaru" : "Selesai, \(sync.changed) berkas diperbarui",
                      systemImage: "checkmark.seal.fill").foregroundColor(Neon.green)
            case .failed(let m):
                Label(m, systemImage: "exclamationmark.triangle.fill").foregroundColor(Neon.red).font(.system(size: 13))
            }
            HStack(spacing: 10) {
                NeonButton(title: sync.state == .downloading ? "BATAL" : "PERIKSA BERKAS",
                           systemImage: sync.state == .downloading ? "xmark" : "arrow.down.circle") {
                    if sync.state == .downloading || sync.state == .checking { sync.cancel() } else { sync.start() }
                }
            }
        }
    }

    private var limitsCard: some View {
        NeonCard(glow: 0.3) {
            Eyebrow(text: "Beda dengan Android")
            Text("iOS tidak mengizinkan aplikasi memuat atau menambal kode saat berjalan. Karena itu CLEO dan MonetLoader tidak bisa dipakai di iPhone. Sebagai gantinya, skrip Lua dijalankan oleh interpreter Lua yang ikut di dalam app, dengan perintah yang meniru MoonLoader.")
                .font(.system(size: 12)).foregroundColor(Neon.textDim)
        }
    }
}
