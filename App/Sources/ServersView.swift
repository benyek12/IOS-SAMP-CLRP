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

struct ServersView: View {
    @EnvironmentObject var settings: AppSettings
    var play: () -> Void
    @State private var mode = 0
    @State private var addText = ""
    @State private var internet: [InternetServer] = []
    @State private var internetError: String?
    @State private var loadingInternet = false
    @State private var search = ""
    @State private var live: [String: ServerLive] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NeonHero(systemImage: "server.rack", title: "Server", subtitle: "SA-MP 0.3.7, open.mp, dan 0.3.DL")
                Picker("", selection: $mode) {
                    Text("Favorit").tag(0)
                    Text("Internet").tag(1)
                }
                .pickerStyle(.segmented)
                if mode == 0 { favorites } else { internetList }
            }
            .padding(18)
        }
        .task { await refreshLive() }
    }

    private var favorites: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(settings.allServers) { s in row(s) }
            NeonCard(glow: 0.3) {
                Eyebrow(text: "Tambah server")
                NeonTextField(placeholder: "ip:port, contoh 31.58.143.45:7777", text: $addText)
                NeonOutlineButton(title: "TAMBAH KE FAVORIT", systemImage: "plus") {
                    if let s = ServerEntry.parse(addText) {
                        settings.addFavorite(s)
                        addText = ""
                        Task { await refreshLive() }
                    }
                }
            }
        }
    }

    private func row(_ s: ServerEntry) -> some View {
        let l = live[s.key]
        let selected = settings.lastServerKey == s.key
        return Button {
            settings.lastServerKey = s.key
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selected ? Neon.cyan : Neon.textDim).font(.system(size: 20))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if s.official { Image(systemName: "star.fill").foregroundColor(Neon.magenta).font(.system(size: 11)) }
                        Text(l?.hostname.isEmpty == false ? l!.hostname : s.title)
                            .font(BenyekFont.condensed(17)).foregroundColor(Neon.text).lineLimit(1)
                    }
                    Text(s.key).font(.system(size: 11, design: .monospaced)).foregroundColor(Neon.textDim)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(l.map { $0.ok ? "\($0.players)/\($0.maxPlayers)" : "offline" } ?? "...")
                        .font(BenyekFont.condensed(15)).foregroundColor(l?.ok == true ? Neon.green : Neon.textDim)
                    if let l, l.ok { Text("\(l.ping) ms").font(.system(size: 11)).foregroundColor(Neon.textDim) }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(selected ? Neon.inner : Neon.glassSoft))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(selected ? AnyShapeStyle(Neon.edge) : AnyShapeStyle(Neon.line), lineWidth: 1.2))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { settings.lastServerKey = s.key; play() } label: { Label("Main di server ini", systemImage: "play.fill") }
            if !s.official {
                Button(role: .destructive) { settings.removeFavorite(s) } label: { Label("Hapus dari favorit", systemImage: "trash") }
            }
        }
    }

    private var internetList: some View {
        VStack(alignment: .leading, spacing: 10) {
            NeonTextField(placeholder: "Cari nama server", text: $search)
            if loadingInternet { ProgressView().tint(Neon.cyan).frame(maxWidth: .infinity) }
            if let internetError {
                Text("Daftar server tidak bisa dimuat: \(internetError)").font(.footnote).foregroundColor(Neon.red)
            }
            let shown = internet.filter { search.isEmpty || $0.hostname.localizedCaseInsensitiveContains(search) || $0.id.contains(search) }
            ForEach(shown.prefix(150)) { s in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if s.passworded { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundColor(Neon.textDim) }
                            if s.omp { Text("open.mp").font(.system(size: 9, weight: .bold)).foregroundColor(Neon.cyan) }
                            Text(s.hostname.isEmpty ? s.id : s.hostname).font(BenyekFont.condensed(15)).foregroundColor(Neon.text).lineLimit(1)
                        }
                        Text("\(s.id) · \(s.gamemode)").font(.system(size: 10)).foregroundColor(Neon.textDim).lineLimit(1)
                    }
                    Spacer()
                    Text("\(s.players)/\(s.maxPlayers)").font(BenyekFont.condensed(14)).foregroundColor(Neon.green)
                    Button { settings.addFavorite(s.entry) } label: {
                        Image(systemName: settings.allServers.contains { $0.key == s.id } ? "star.fill" : "star")
                            .foregroundColor(Neon.magenta)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 14).fill(Neon.glassSoft))
                .onTapGesture { settings.addFavorite(s.entry); settings.lastServerKey = s.id }
            }
        }
        .task {
            guard internet.isEmpty else { return }
            loadingInternet = true
            do { internet = try await InternetList.load(); internetError = nil } catch { internetError = error.localizedDescription }
            loadingInternet = false
        }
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
