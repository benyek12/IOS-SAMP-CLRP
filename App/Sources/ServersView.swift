import SwiftUI

struct InternetServer: Identifiable, Hashable {
    var host: String
    var port: Int
    var hostname: String
    var gamemode: String
    var language: String
    var players: Int
    var maxPlayers: Int
    var passworded: Bool
    var omp: Bool
    var id: String { "\(host):\(port)" }
    var entry: ServerEntry { ServerEntry(host: host, port: port, name: hostname) }
}

/// Daftar server internet dari open.mp (sama dengan ServerList.kt di Android).
enum InternetList {
    static let url = URL(string: "https://api.open.mp/servers")!

    static func load() async throws -> [InternetServer] {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        var out: [InternetServer] = []
        for e in arr {
            let c = (e["core"] as? [String: Any]) ?? e
            let addr = (c["ip"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard let idx = addr.lastIndex(of: ":"), idx != addr.startIndex,
                  let port = Int(addr[addr.index(after: idx)...]), (1...65535).contains(port) else { continue }
            out.append(InternetServer(host: String(addr[..<idx]), port: port,
                                      hostname: (c["hn"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                                      gamemode: c["gm"] as? String ?? "", language: c["la"] as? String ?? "",
                                      players: max(0, c["pc"] as? Int ?? 0), maxPlayers: max(0, c["pm"] as? Int ?? 0),
                                      passworded: c["pa"] as? Bool ?? false, omp: c["omp"] as? Bool ?? false))
        }
        return out.sorted { $0.players != $1.players ? $0.players > $1.players : $0.hostname.lowercased() < $1.hostname.lowercased() }
    }
}

/// Daftar server komik: Madam di kepala halaman, tab Resmi / Internet / Favorit, dan lembar detail.
struct ServersView: View {
    @EnvironmentObject var settings: AppSettings
    var play: () -> Void
    @State private var mode = 0
    @State private var internet: [InternetServer] = []
    @State private var internetError: String?
    @State private var loadingInternet = false
    @State private var search = ""
    @State private var adaPemain = true
    @State private var live: [String: ServerLive] = [:]
    @State private var detail: ServerEntry?
    @State private var tambah = false
    @State private var mainkan = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                KepalaKomik(judul: "Server", ket: "Madam jaga semua yang masuk kota", karakter: "tim_madam", latar: "k_r_madam", ukuran: 48)
                    .padding(.horizontal, -16)
                HStack(spacing: 8) {
                    NeonChips(options: ["Resmi", "Internet", "Favorit"], selected: mode, tinggi: 46) { mode = $0 }
                    TombolKecil(label: "", ikon: "arrow.clockwise") { Task { await segarkan() } }
                        .accessibilityLabel("Muat ulang daftar")
                }
                switch mode {
                case 0: resmi
                case 1: daftarInternet
                default: favorit
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .ignoresSafeArea(edges: .top)
        .task(id: mode) {
            if mode == 1 { if internet.isEmpty { await muatInternet() } } else { await refreshLive() }
        }
        .sheet(item: $detail, onDismiss: { if mainkan { mainkan = false; play() } }) { s in
            ServerDetailSheet(server: s, awal: live[s.key]) { settings.pilih(s); mainkan = true; detail = nil }
                .environmentObject(settings)
        }
        .sheet(isPresented: $tambah, onDismiss: { Task { await refreshLive() } }) { AddServerSheet().environmentObject(settings) }
    }

    // MARK: isi tab

    private var resmi: some View {
        baris(ServerEntry.cityLights)
    }

    @ViewBuilder private var favorit: some View {
        let list = settings.favorites.filter { $0.key != ServerEntry.cityLights.key }
        if list.isEmpty {
            Text("Belum ada favorit. Tambahkan alamat server, atau buka tab Internet lalu ketuk bintang di detail server.")
                .font(.system(size: 14)).foregroundColor(Neon.textDim).padding(.vertical, 8)
        }
        ForEach(list) { baris($0) }
        NeonOutlineButton(title: "Tambah server", systemImage: "plus") { tambah = true }
    }

    @ViewBuilder private var daftarInternet: some View {
        NeonTextField(placeholder: "Cari nama atau alamat server", text: $search)
        let shown = tersaring
        HStack(spacing: 10) {
            Button { adaPemain.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: adaPemain ? "checkmark.square.fill" : "square").font(.system(size: 15, weight: .bold))
                    Text("Hanya yang ada pemain").font(BenyekFont.condensed(17))
                }
                .foregroundColor(adaPemain ? Neon.cyan : Neon.textDim)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            if !internet.isEmpty { Text("\(shown.count) server").font(.system(size: 13)).foregroundColor(Neon.textDim) }
        }
        if loadingInternet { ProgressView().tint(Neon.cyan).frame(maxWidth: .infinity).padding(.vertical, 20) }
        if let internetError {
            Text("Daftar server tidak bisa dimuat: \(internetError)").font(.system(size: 13)).foregroundColor(Neon.red)
            NeonOutlineButton(title: "Coba lagi", systemImage: "arrow.clockwise") { Task { await muatInternet() } }
        }
        if !loadingInternet && internetError == nil && shown.isEmpty && !internet.isEmpty {
            Text("Tidak ada server yang cocok.").font(.system(size: 14)).foregroundColor(Neon.textDim)
        }
        ForEach(shown.prefix(300)) { s in
            BarisServer(server: s.entry, judul: s.hostname.isEmpty ? s.id : s.hostname,
                        ket: "\(s.id) · \(s.gamemode)", kanan: "\(s.players)/\(s.maxPlayers)", ping: nil,
                        gembok: s.passworded, dipilih: settings.lastServerKey == s.id) { detail = s.entry }
        }
    }

    private var tersaring: [InternetServer] {
        internet.filter { s in
            (!adaPemain || s.players > 0) &&
            (search.isEmpty || s.hostname.localizedCaseInsensitiveContains(search) || s.id.contains(search))
        }
    }

    private func baris(_ s: ServerEntry) -> some View {
        let l = live[s.key]
        let nama = s.official ? s.title : ((l?.hostname.isEmpty == false ? l?.hostname : nil) ?? s.title)
        let ket: String
        if let l, l.ok { ket = l.gamemode.isEmpty ? s.key : "\(s.key) · \(l.gamemode)" } else { ket = s.key }
        let status = l == nil ? "Menghubungi server…" : (l?.ok == true ? nil : "Offline")
        return BarisServer(server: s, judul: nama, ket: ket, kanan: (l?.ok == true) ? "\(l?.players ?? 0)/\(l?.maxPlayers ?? 0)" : nil,
                           ping: (l?.ok == true) ? l?.ping : nil, status: status, gembok: l?.passworded == true,
                           dipilih: settings.lastServerKey == s.key) { detail = s }
    }

    // MARK: data

    private func segarkan() async {
        if mode == 1 { await muatInternet() } else { live = [:]; await refreshLive() }
    }

    private func muatInternet() async {
        guard !loadingInternet else { return }
        loadingInternet = true
        do { internet = try await InternetList.load(); internetError = nil } catch {
            if !Task.isCancelled { internetError = WorldStore.pesan(error) }
        }
        loadingInternet = false
    }

    private func refreshLive() async {
        await withTaskGroup(of: (String, ServerLive).self) { group in
            for s in settings.allServers {
                group.addTask { (s.key, await ServerQuery.query(s)) }
            }
            for await (k, v) in group { live[k] = v }
        }
    }
}

/// Satu baris server. Server resmi berlatar oranye bergaris emas; yang dipilih bergaris cyan.
struct BarisServer: View {
    var server: ServerEntry
    var judul: String
    var ket: String
    var kanan: String?
    var ping: Int?
    var status: String? = nil
    var gembok = false
    var dipilih: Bool
    var aksi: () -> Void

    var body: some View {
        Button(action: aksi) {
            HStack(spacing: 12) {
                if server.official {
                    Image("ClrpRound").resizable().scaledToFit().frame(width: 46, height: 46)
                } else {
                    Image(systemName: gembok ? "lock.fill" : "gamecontroller.fill").font(.system(size: 17, weight: .bold)).foregroundColor(Neon.cyan)
                        .frame(width: 42, height: 42).background(Sudut(r: 12).fill(Neon.inner))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(judul).font(BenyekFont.condensed(20)).foregroundColor(Neon.text).lineLimit(server.official ? 1 : 2).minimumScaleFactor(0.8)
                    Text(ket).font(.system(size: 12)).foregroundColor(Neon.textDim).lineLimit(1)
                    if let status { Text(status).font(.system(size: 12)).foregroundColor(status == "Offline" ? Neon.red : Neon.textDim) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    if let kanan { Text(kanan).font(BenyekFont.condensed(19)).foregroundColor(Komik.emas) }
                    if let ping { Text("\(ping) ms").font(.system(size: 12)).foregroundColor(ping < 120 ? Neon.green : Neon.textDim) }
                }
            }
            .padding(14)
            .frame(minHeight: 72)
            .background(Sudut(r: 16).fill(latar))
            .overlay(Sudut(r: 16).stroke(dipilih ? Neon.cyan : (server.official ? Komik.emas : Neon.edgeSoft), lineWidth: dipilih || server.official ? 2 : 1.2))
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
    }

    private var latar: LinearGradient {
        server.official
            ? LinearGradient(stops: [.init(color: Komik.navy, location: 0.4), .init(color: Color(hex: 0x5B2B16), location: 1)], startPoint: .leading, endPoint: .trailing)
            : LinearGradient(colors: [Komik.navy, Komik.navy], startPoint: .leading, endPoint: .trailing)
    }
}

/// Detail satu server: status, isi, nickname, tombol masuk, favorit.
struct ServerDetailSheet: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    var server: ServerEntry
    var awal: ServerLive?
    var masuk: () -> Void
    @State private var live: ServerLive?

    var body: some View {
        let l = live ?? awal
        let favorit = settings.favorites.contains { $0.key == server.key }
        LembarKomik(judul: server.official ? "City Lights" : "Detail server", ket: "Cek dulu sebelum masuk", karakter: "tim_madam", latar: "k_r_madam") {
            Text((l?.hostname.isEmpty == false ? l?.hostname : nil) ?? server.title)
                .font(BenyekFont.condensed(24)).foregroundColor(Neon.text)
            HStack(spacing: 8) {
                Circle().fill(l == nil ? Neon.textDim : (l?.ok == true ? Neon.green : Neon.red)).frame(width: 10, height: 10)
                Text(l == nil ? "Menghubungi server…" : (l?.ok == true ? "Online" : "Offline atau tidak menjawab"))
                    .font(BenyekFont.condensed(18)).foregroundColor(Neon.text)
                if l?.passworded == true { Label("Berpassword", systemImage: "lock.fill").font(.system(size: 12)).foregroundColor(Komik.emas) }
            }
            NeonCard(radius: 14, padding: 14, garis: Neon.edgeSoft) {
                isi("Alamat", server.key)
                if let l, l.ok {
                    isi("Pemain", "\(l.players)/\(l.maxPlayers)")
                    isi("Ping", "\(l.ping) ms")
                    if !l.gamemode.isEmpty { isi("Mode", l.gamemode) }
                    if !l.language.isEmpty { isi("Bahasa", l.language) }
                }
            }
            Eyebrow(text: "Nama karakter")
            NeonTextField(placeholder: "Nama_Karakter", text: $settings.nickname, salah: !settings.nickname.isEmpty && !settings.nicknameValid)
            if !settings.nicknameValid { Text(AppSettings.aturanNama).font(.system(size: 13)).foregroundColor(Neon.textDim) }
            NeonButton(title: "Masuk", systemImage: "play.fill", enabled: settings.nicknameValid, tinggi: 60, action: masuk)
            if !server.official {
                if favorit {
                    NeonOutlineButton(title: "Hapus dari favorit", systemImage: "star.slash") { settings.removeFavorite(server); dismiss() }
                } else {
                    NeonOutlineButton(title: "Simpan ke favorit", systemImage: "star") {
                        var s = server
                        if s.name.isEmpty, let h = l?.hostname { s.name = h }
                        settings.addFavorite(s)
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                let r = await ServerQuery.query(server)
                if Task.isCancelled { return }
                if r.ok || live?.ok != true { live = r }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            }
        }
    }

    private func isi(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(.system(size: 13)).foregroundColor(Neon.textDim).frame(width: 74, alignment: .leading)
            Text(v).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

struct AddServerSheet: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var alamat = ""
    @State private var nama = ""

    var body: some View {
        let s = ServerEntry.parse(alamat)
        LembarKomik(judul: "Tambah server", ket: "Simpan alamat server lain", karakter: "tim_madam", latar: "k_r_madam") {
            Eyebrow(text: "Alamat")
            NeonTextField(placeholder: "contoh 31.58.143.45:7777", text: $alamat, salah: !alamat.isEmpty && s == nil)
            Eyebrow(text: "Nama (boleh kosong)")
            NeonTextField(placeholder: "Nama server", text: $nama)
            NeonButton(title: "Simpan", enabled: s != nil) {
                guard var s else { return }
                s.name = nama.trimmingCharacters(in: .whitespaces)
                settings.addFavorite(s)
                dismiss()
            }
        }
    }
}
