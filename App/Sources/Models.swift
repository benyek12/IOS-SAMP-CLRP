import Foundation
import SwiftUI

struct ServerEntry: Codable, Hashable, Identifiable {
    var host: String
    var port: Int
    var name: String = ""
    var official: Bool = false

    var id: String { key }
    var key: String { "\(host):\(port)" }
    var title: String { name.isEmpty ? key : name }

    /// Server bawaan aplikasi (sama dengan OFFICIAL_SERVERS di client Android).
    static let cityLights = ServerEntry(host: "31.58.143.45", port: 7777, name: "CITY LIGHTS ROLEPLAY", official: true)

    /// Terima "host:port" atau "host" (port default 7777).
    static func parse(_ input: String) -> ServerEntry? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if let idx = text.lastIndex(of: ":"), idx != text.startIndex {
            let host = String(text[..<idx])
            guard let port = Int(text[text.index(after: idx)...]), (1...65535).contains(port), !host.isEmpty else { return nil }
            return ServerEntry(host: host, port: port)
        }
        return ServerEntry(host: text, port: 7777)
    }
}

/// Pengaturan pemain, disimpan di UserDefaults.
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var nickname: String { didSet { d.set(nickname, forKey: "nickname") } }
    @Published var favorites: [ServerEntry] { didSet { save(favorites, "favorites") } }
    @Published var lastServerKey: String { didSet { d.set(lastServerKey, forKey: "last_server") } }
    /// 0 otomatis (coba HP dulu, ulang sebagai PC kalau server menolak), 1 selalu PC, 2 mati.
    @Published var pcMode: Int { didSet { d.set(pcMode, forKey: "pc_mode") } }
    @Published var dlModels: Bool { didSet { d.set(dlModels, forKey: "dl_models") } }
    @Published var chatLines: Int { didSet { d.set(chatLines, forKey: "chat_lines") } }
    @Published var chatFontSize: Double { didSet { d.set(chatFontSize, forKey: "chat_font") } }
    @Published var hudScale: Double { didSet { d.set(hudScale, forKey: "hud_scale") } }
    @Published var buttonOpacity: Double { didSet { d.set(buttonOpacity, forKey: "button_opacity") } }
    @Published var showKeyButtons: Bool { didSet { d.set(showKeyButtons, forKey: "key_buttons") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var showTimestamps: Bool { didSet { d.set(showTimestamps, forKey: "timestamps") } }
    @Published var chatHighlight: Bool { didSet { d.set(chatHighlight, forKey: "chat_highlight") } }
    @Published var showRadar: Bool { didSet { d.set(showRadar, forKey: "show_radar") } }
    @Published var world3D: Bool { didSet { d.set(world3D, forKey: "world_3d") } }
    @Published var animRingan: Bool { didSet { d.set(animRingan, forKey: Komik.kunciRingan) } }
    @Published var serverSound: Bool { didSet { d.set(serverSound, forKey: "server_sound") } }
    @Published var showSpeedo: Bool { didSet { d.set(showSpeedo, forKey: "show_speedo") } }
    /// HP CLRP gaya baru menggantikan HP textdraw server.
    @Published var hpClrp: Bool { didSet { d.set(hpClrp, forKey: "hp_clrp") } }
    /// Server terakhir yang dipakai walau tidak disimpan sebagai favorit (dari daftar internet).
    @Published private(set) var recent: ServerEntry? { didSet { save(recent, "recent_server") } }

    init() {
        nickname = d.string(forKey: "nickname") ?? ""
        favorites = AppSettings.load("favorites") ?? []
        lastServerKey = d.string(forKey: "last_server") ?? ServerEntry.cityLights.key
        // versi lama hanya punya "Selalu PC" (nyala/mati)
        pcMode = d.object(forKey: "pc_mode") as? Int ?? (d.bool(forKey: "pc_identity") ? 1 : 0)
        dlModels = d.object(forKey: "dl_models") as? Bool ?? true
        chatLines = d.object(forKey: "chat_lines") as? Int ?? 10
        chatFontSize = d.object(forKey: "chat_font") as? Double ?? 13
        hudScale = d.object(forKey: "hud_scale") as? Double ?? 1.0
        buttonOpacity = d.object(forKey: "button_opacity") as? Double ?? 0.85
        showKeyButtons = d.object(forKey: "key_buttons") as? Bool ?? true
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        showTimestamps = d.bool(forKey: "timestamps")
        chatHighlight = d.object(forKey: "chat_highlight") as? Bool ?? true
        showRadar = d.object(forKey: "show_radar") as? Bool ?? true
        world3D = d.object(forKey: "world_3d") as? Bool ?? true
        animRingan = d.bool(forKey: Komik.kunciRingan)
        serverSound = d.object(forKey: "server_sound") as? Bool ?? true
        showSpeedo = d.object(forKey: "show_speedo") as? Bool ?? true
        hpClrp = d.object(forKey: "hp_clrp") as? Bool ?? true
        recent = AppSettings.load("recent_server")
    }

    var allServers: [ServerEntry] {
        [ServerEntry.cityLights] + favorites.filter { $0.key != ServerEntry.cityLights.key }
    }

    var selectedServer: ServerEntry {
        if let s = allServers.first(where: { $0.key == lastServerKey }) { return s }
        if let r = recent, r.key == lastServerKey { return r }
        return ServerEntry.cityLights
    }

    /// Jadikan server ini tujuan tombol MAIN.
    func pilih(_ s: ServerEntry) {
        recent = s
        lastServerKey = s.key
    }

    static let aturanNama = "3 sampai 24 huruf atau angka, boleh _ [ ] ( ) . @ $ ="

    /// Cara menyambung menurut pengaturan sekarang.
    var connectOptions: ConnectOptions { ConnectOptions(pcMode: pcMode, dlModels: dlModels) }

    /// Nama SA-MP: 3-24 karakter, huruf/angka/[]()$@._=
    var nicknameValid: Bool { AppSettings.isValidNickname(nickname) }

    static func isValidNickname(_ name: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789[]()$@._=")
        return (3...24).contains(name.count) && name.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    func addFavorite(_ s: ServerEntry) {
        guard s.key != ServerEntry.cityLights.key else { return }
        if let i = favorites.firstIndex(where: { $0.key == s.key }) {
            if !s.name.isEmpty { favorites[i].name = s.name }
            return
        }
        favorites.append(s)
    }

    func removeFavorite(_ s: ServerEntry) {
        favorites.removeAll { $0.key == s.key }
        if lastServerKey == s.key { lastServerKey = ServerEntry.cityLights.key }
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

struct ConnectOptions: Equatable {
    var pcMode = 0
    var dlModels = true
}

/// Info server dari query UDP SA-MP.
struct ServerLive: Equatable {
    /// "host:port" yang menjawab.
    var key = ""
    var ok: Bool
    var ping: Int
    var players: Int
    var maxPlayers: Int
    var hostname: String
    var gamemode: String
    var language: String
    var passworded: Bool
}

enum ServerQuery {
    static func query(_ s: ServerEntry, timeoutMs: Int = 2500) async -> ServerLive {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let i = SampBridge.queryHost(s.host, port: s.port, timeoutMs: timeoutMs)
                cont.resume(returning: ServerLive(key: s.key, ok: i.ok, ping: i.pingMs, players: i.players, maxPlayers: i.maxPlayers,
                                                  hostname: i.hostname, gamemode: i.gamemode, language: i.language,
                                                  passworded: i.passworded))
            }
        }
    }
}
