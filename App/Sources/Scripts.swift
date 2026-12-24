import SwiftUI
import UniformTypeIdentifiers

struct ScriptFile: Identifiable, Hashable {
    var id: String { (enabled ? "on/" : "off/") + name }
    let name: String
    let enabled: Bool
    let size: Int64
}

struct ScriptButtonItem: Identifiable, Hashable {
    let id: String
    let label: String
}

/// Skrip Lua pemain: disimpan di Documents/scripts (terlihat di app Files),
/// skrip yang dimatikan dipindah ke scripts/nonaktif seperti di Android.
final class ScriptStore: ObservableObject {
    static let shared = ScriptStore()

    @Published private(set) var files: [ScriptFile] = []
    @Published private(set) var log: [String] = []
    @Published private(set) var buttons: [ScriptButtonItem] = []
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "lua_enabled")
            restart()
        }
    }

    let host = LuaHost()
    /// true selama pemain tersambung ke server
    private(set) var live = false

    let dir: URL
    let offDir: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("scripts", isDirectory: true)
        offDir = dir.appendingPathComponent("nonaktif", isDirectory: true)
        enabled = UserDefaults.standard.object(forKey: "lua_enabled") as? Bool ?? true
        try? FileManager.default.createDirectory(at: offDir, withIntermediateDirectories: true)
        writeExampleIfEmpty()
        host.log = { [weak self] line in self?.appendLog(line) }
        host.buttonsChanged = { [weak self] in self?.refreshButtons() }
        reload()
    }

    // MARK: berkas

    func reload() {
        func list(_ u: URL, on: Bool) -> [ScriptFile] {
            let items = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return items.filter { $0.pathExtension.lowercased() == "lua" }.map {
                let size = (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                return ScriptFile(name: $0.lastPathComponent, enabled: on, size: Int64(size))
            }
        }
        files = (list(dir, on: true) + list(offDir, on: false))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func url(of f: ScriptFile) -> URL {
        (f.enabled ? dir : offDir).appendingPathComponent(f.name)
    }

    /// Menyalin berkas .lua pilihan pemain. Mengembalikan pesan singkat.
    func importFiles(_ urls: [URL]) -> String {
        var added = 0, skipped = 0
        for src in urls {
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            guard src.pathExtension.lowercased() == "lua",
                  let data = try? Data(contentsOf: src), data.count <= 2_000_000 else { skipped += 1; continue }
            let name = src.lastPathComponent.replacingOccurrences(of: "/", with: "_")
            let dest = dir.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: offDir.appendingPathComponent(name))
            try? FileManager.default.removeItem(at: dest)
            if (try? data.write(to: dest)) != nil { added += 1 } else { skipped += 1 }
        }
        reload()
        restart()
        if skipped > 0 { return "\(added) skrip ditambahkan, \(skipped) dilewati (hanya berkas .lua sampai 2 MB)." }
        return "\(added) skrip ditambahkan."
    }

    func setEnabled(_ f: ScriptFile, _ on: Bool) {
        guard f.enabled != on else { return }
        let from = url(of: f)
        let to = (on ? dir : offDir).appendingPathComponent(f.name)
        try? FileManager.default.removeItem(at: to)
        try? FileManager.default.moveItem(at: from, to: to)
        reload()
        restart()
    }

    func delete(_ f: ScriptFile) {
        try? FileManager.default.removeItem(at: url(of: f))
        reload()
        restart()
    }

    private func sources() -> [[String: String]] {
        files.filter(\.enabled).compactMap { f in
            guard let data = try? Data(contentsOf: url(of: f)) else { return nil }
            let text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .windowsCP1251)
                ?? String(decoding: data, as: UTF8.self)
            return ["name": f.name, "source": text]
        }
    }

    // MARK: jalan

    /// Dipanggil sesi saat mulai tersambung.
    func begin() {
        live = true
        log.removeAll()
        reload()
        restart()
    }

    func end() {
        live = false
        host.stopAll()
        refreshButtons()
    }

    func restart() {
        guard live else { return }
        host.stopAll()
        if enabled { host.startScripts(sources()) }
        refreshButtons()
    }

    var runningCount: Int { host.runningScripts.count }

    private func refreshButtons() {
        buttons = host.buttons.map { ScriptButtonItem(id: $0.key, label: $0.label) }
    }

    private func appendLog(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date())) \(line)")
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    private func writeExampleIfEmpty() {
        let marker = dir.appendingPathComponent(".contoh")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        FileManager.default.createFile(atPath: marker.path, contents: Data())
        let example = """
        -- Contoh skrip SAMP CLRP iOS. Pindahkan dari folder nonaktif untuk mencobanya.
        script_name("contoh")
        local sampev = require("lib.samp.events")

        function main()
            repeat wait(100) until isSampAvailable()
            sampAddChatMessage("{00E5FF}Skrip contoh aktif. Ketik /halo", -1)
            sampRegisterChatCommand("halo", function(arg)
                local x, y, z = getCharCoordinates(PLAYER_PED)
                sampAddChatMessage(string.format("Posisimu: %.1f %.1f %.1f", x, y, z), 0xFFFF00)
            end)
            clrpAddButton("Halo", function() sampSendChat("Halo semua!") end)
            while true do wait(1000) end
        end

        function sampev.onServerMessage(color, text)
            -- kembalikan false untuk menyembunyikan pesan
        end
        """
        try? example.data(using: .utf8)?.write(to: offDir.appendingPathComponent("contoh.lua"))
    }
}

/// Tombol yang dibuat skrip lewat clrpAddButton.
struct ScriptButtonsView: View {
    @ObservedObject private var store = ScriptStore.shared

    var body: some View {
        if !store.buttons.isEmpty {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(store.buttons) { b in
                    Button { store.host.pressButton(b.id) } label: {
                        Text(b.label)
                            .font(BenyekFont.condensed(15))
                            .lineLimit(1)
                            .padding(.horizontal, 14).frame(height: 32)
                            .background(Miring(k: 6).fill(Color(hex: 0x0B1030, alpha: 0.75)))
                            .overlay(Miring(k: 6).stroke(Neon.cyan.opacity(0.8), lineWidth: 1.2))
                            .foregroundColor(Neon.text)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Kartu skrip Lua di tab Mod.
struct ScriptsCard: View {
    @ObservedObject private var store = ScriptStore.shared
    @State private var importing = false
    @State private var message: String?
    @State private var showLog = false
    @State private var hapus: ScriptFile?

    var body: some View {
        NeonSection(icon: "chevron.left.forwardslash.chevron.right", title: "Skrip Lua", subtitle: "Tambahan buatan sendiri di dalam game") {
            NeonToggleRow(title: "Jalankan skrip Lua", subtitle: "Skrip aktif dimuat setiap kali masuk server", isOn: $store.enabled)
            Text("Mendukung sebagian perintah MoonLoader: sampAddChatMessage, sampSendChat, sampRegisterChatCommand, sampSendDialogResponse, wait, lua_thread, getCharCoordinates, dan samp.events (onServerMessage, onShowDialog, onSendChat, onSendCommand). Skrip yang memakai imgui, memori game, atau CLEO tidak bisa jalan di iOS.")
                .font(.system(size: 12)).foregroundColor(Neon.textDim)
            Text("Berkas juga bisa ditaruh lewat app Files: Di iPhone Saya > SAMP CLRP > scripts. Di dalam game, ketik /luareload untuk memuat ulang.")
                .font(.system(size: 11)).foregroundColor(Neon.textDim)
            if store.files.isEmpty {
                Text("Belum ada skrip.").font(.system(size: 13)).foregroundColor(Neon.text)
            }
            ForEach(store.files) { f in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.system(size: 14, weight: .semibold)).foregroundColor(Neon.text).lineLimit(1)
                        Text("\(ByteCountFormatter.string(fromByteCount: f.size, countStyle: .file)) · \(f.enabled ? "aktif" : "nonaktif")")
                            .font(.system(size: 11)).foregroundColor(f.enabled ? Neon.green : Neon.textDim)
                    }
                    Spacer()
                    Toggle("Aktifkan \(f.name)", isOn: Binding(get: { f.enabled }, set: { store.setEnabled(f, $0) }))
                        .labelsHidden()
                        .toggleStyle(SwitchToggleStyle(tint: Color(hex: 0x1B8CFF)))
                    Button { hapus = f } label: {
                        Image(systemName: "trash").foregroundColor(Neon.red).frame(width: 40, height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hapus \(f.name)")
                }
            }
            if let message { Text(message).font(.system(size: 12)).foregroundColor(Neon.cyan) }
            HStack(spacing: 10) {
                NeonButton(title: "Tambah skrip", systemImage: "plus", tinggi: 46) { importing = true }
                NeonOutlineButton(title: showLog ? "Tutup log" : "Lihat log", systemImage: "doc.text") { showLog.toggle() }
            }
            if showLog {
                VStack(alignment: .leading, spacing: 2) {
                    if store.log.isEmpty {
                        Text("Log kosong. Log terisi saat skrip jalan di server.").font(.system(size: 11)).foregroundColor(Neon.textDim)
                    }
                    ForEach(Array(store.log.suffix(40).enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(size: 10, design: .monospaced)).foregroundColor(Neon.text)
                    }
                }
            }
        }
        .alert("Hapus skrip ini?", isPresented: Binding(get: { hapus != nil }, set: { if !$0 { hapus = nil } }), presenting: hapus) { f in
            Button("Hapus", role: .destructive) { store.delete(f) }
            Button("Batal", role: .cancel) {}
        } message: { f in Text(f.name) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): message = store.importFiles(urls)
            case .failure(let err): message = err.localizedDescription
            }
        }
    }
}
