import SwiftUI

/// Pengaturan. Dipakai sebagai halaman di aplikasi dan sebagai lembar dari menu jeda (`diGame`).
struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    @EnvironmentObject var session: SampSession
    var bukaTim: (() -> Void)?
    var diGame = false
    @Environment(\.openURL) private var openURL
    @State private var bugOpen = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                KepalaKomik(judul: "Pengaturan", ket: "Biar pas di HP kamu", karakter: "tim_kiddo", latar: "k_r_kiddo",
                            tinggi: 190, sampaiAtas: !diGame)
                VStack(alignment: .leading, spacing: 16) {
                    // nama dan cara menyambung baru berlaku di sambungan berikutnya, jadi tidak ditampilkan saat main
                    if !diGame { profil }
                    dunia
                    kontrol
                    chat
                    if !diGame { koneksi }
                    sistem
                    if !diGame { bantuan; tentang }
                    BrandFooter()
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
                .frame(maxWidth: 680)
            }
        }
        .ignoresSafeArea(edges: diGame ? [] : .top)
        .sheet(isPresented: $bugOpen) { BugReportSheet().environmentObject(settings).environmentObject(session) }
    }

    private var profil: some View {
        NeonSection(icon: "person.fill", title: "Profil", subtitle: "Nama karaktermu di server") {
            NeonTextField(placeholder: "Nama_Karakter", text: $settings.nickname, salah: !settings.nickname.isEmpty && !settings.nicknameValid)
            if !settings.nickname.isEmpty && !settings.nicknameValid {
                Text(AppSettings.aturanNama).font(.system(size: 12)).foregroundColor(Neon.red)
            }
        }
    }

    private var dunia: some View { World3DSection(ringkas: diGame) }

    private var kontrol: some View {
        NeonSection(icon: "gamecontroller.fill", title: "Kontrol & HUD", subtitle: "Tombol dan tampilan di layar game") {
            NeonToggleRow(title: "Tombol SA-MP", subtitle: "TAB, ALT, F, H, Y, N, G, C, 2 di bawah radar", isOn: $settings.showKeyButtons)
            NeonToggleRow(title: "Radar", subtitle: "Peta kecil di kiri atas, ketuk untuk peta penuh", isOn: $settings.showRadar)
            NeonToggleRow(title: "Spidometer", subtitle: "Tidak tampil kalau server punya spidometer sendiri", isOn: $settings.showSpeedo)
            NeonToggleRow(title: "HP gaya baru", subtitle: "HP CLRP dengan chat per nama dan kontak. Kalau dimatikan, HP dari server tampil seperti biasa", isOn: Binding(
                get: { settings.hpClrp },
                set: { settings.hpClrp = $0; if $0 { session.hp.tdBerubah() } else { session.hp.bersihkan() } }))
            geser("Ukuran tombol & HUD", value: $settings.hudScale, range: 0.7...1.4)
            geser("Kejelasan tombol", value: $settings.buttonOpacity, range: 0.3...1)
            NeonToggleRow(title: "Getar", subtitle: "Getar halus saat tombol ditekan", isOn: $settings.haptics)
        }
    }

    private var chat: some View {
        NeonSection(icon: "bubble.left.and.bubble.right.fill", title: "Chat", subtitle: "Ketuk chat di game untuk mengetik") {
            ChipRow(icon: "textformat.size", label: "Ukuran tulisan", options: [11, 13, 15, 18],
                    selected: Int(settings.chatFontSize)) { settings.chatFontSize = Double($0) }
            ChipRow(icon: "list.number", label: "Baris chat", options: [6, 8, 10, 15],
                    selected: settings.chatLines) { settings.chatLines = $0 }
            NeonToggleRow(title: "Jam di chat", subtitle: "[jam:menit:detik] di depan pesan", isOn: $settings.showTimestamps)
            NeonToggleRow(title: "Sorot nama sendiri", subtitle: "Pesan yang menyebut namamu diberi warna", isOn: $settings.chatHighlight)
        }
    }

    private var koneksi: some View {
        NeonSection(icon: "wifi", title: "Koneksi", subtitle: "Cara masuk server") {
            Text("Masuk server khusus PC").font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
            NeonChips(options: ["Otomatis", "Selalu PC", "Mati"], selected: settings.pcMode) { settings.pcMode = $0 }
            Text(["Masuk sebagai HP. Kalau server menolak pemain HP, dicoba lagi sebagai PC.",
                  "Selalu masuk sebagai client PC. Server khusus HP mungkin menganggapmu pemain PC.",
                  "Selalu masuk sebagai client HP."][min(2, max(0, settings.pcMode))])
                .font(.system(size: 12)).foregroundColor(Neon.textDim)
            NeonToggleRow(title: "Model custom 0.3.DL", subtitle: "Unduh objek dan skin custom dari server saat masuk", isOn: $settings.dlModels)
        }
    }

    private var sistem: some View {
        NeonSection(icon: "speaker.wave.2.fill", title: "Suara & gerakan", subtitle: "Matikan kalau HP terasa berat") {
            NeonToggleRow(title: "Radio & suara server", subtitle: "Lagu yang diputar server untuk pemain", isOn: Binding(
                get: { settings.serverSound },
                set: { settings.serverSound = $0; if !$0 { AliranSuara.shared.berhenti() } }))
            NeonToggleRow(title: "Animasi ringan", subtitle: "Matikan gerakan latar dan transisi", isOn: $settings.animRingan)
        }
    }

    private var bantuan: some View {
        NeonSection(icon: "questionmark", title: "Bantuan", subtitle: "Lapor masalah & kenalan dengan tim") {
            HStack(spacing: 10) {
                ActionTile(icon: "ladybug.fill", title: "Lapor bug", sub: "Langsung ke admin") { bugOpen = true }
                if let bukaTim {
                    ActionTile(icon: "person.3.fill", title: "Tim kami", sub: "Orang di balik CLRP", action: bukaTim)
                }
            }
        }
    }

    private var tentang: some View {
        NeonSection(icon: "info", title: "Tentang", subtitle: "Versi & update") {
            Text("SAMP CLRP iOS v\(AppInfo.version) (\(AppInfo.build))").font(BenyekFont.condensed(18)).foregroundColor(Neon.text)
            if let u = updates.available {
                Text("Versi \(u.versionName) sudah tersedia.").font(.system(size: 13, weight: .semibold)).foregroundColor(Komik.emas)
            } else if updates.checked {
                Text(updates.lastError.map { "Cek update gagal: \($0)" } ?? "Ini versi terbaru.")
                    .font(.system(size: 13)).foregroundColor(Neon.textDim)
            }
            HStack(spacing: 10) {
                NeonOutlineButton(title: "Cek update", systemImage: "arrow.clockwise") { Task { await updates.check() } }
                NeonOutlineButton(title: "Halaman unduh", systemImage: "safari") { openURL(AppInfo.announceURL) }
            }
        }
    }

    private func geser(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded()))%").font(BenyekFont.condensed(18)).foregroundColor(Neon.cyan)
            }
            Slider(value: value, in: range).tint(Neon.cyan).accessibilityLabel(label)
        }
    }
}

/// Unduh dan atur dunia 3D (kota GTA dari paket game resmi).
struct World3DSection: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var store = WorldStore.shared
    /// Saat main hanya sakelarnya: menghapus atau mengunduh kota dilakukan dari luar permainan.
    var ringkas = false
    @State private var confirmDelete = false

    var body: some View {
        NeonSection(icon: "building.2.fill", title: "Dunia 3D", subtitle: "Kota San Andreas tempat kamu bermain") {
            NeonToggleRow(title: "Tampilkan kota 3D", subtitle: "Kalau dimatikan, yang tampil hanya peta, chat, dan menu server", isOn: $settings.world3D)
            if !ringkas {
                utama
                if store.isReady {
                    tambahan
                    NeonOutlineButton(title: "Hapus file kota", systemImage: "trash") { confirmDelete = true }
                }
            }
        }
        .onAppear { store.refresh() }
        .alert("Hapus file kota?", isPresented: $confirmDelete) {
            Button("Hapus", role: .destructive) { store.remove() }
            Button("Batal", role: .cancel) {}
        } message: {
            Text("Kota 3D tidak tampil sampai diunduh lagi.")
        }
    }

    @ViewBuilder private var utama: some View {
        switch store.state {
        case .unknown:
            ket("Memeriksa file kota…")
        case .missing(let dl, let disk):
            ket("Perlu unduh \(WorldStore.mb(dl)), butuh ruang \(WorldStore.mb(disk)). Biarkan aplikasi terbuka selama mengunduh; kalau terputus, lanjut dari bagian terakhir.")
            NeonButton(title: "Unduh kota", systemImage: "arrow.down.circle.fill", tinggi: 48) { store.download() }
        case .downloading(let v, let label):
            BatangMaju(nilai: v)
            ket("\(Int(v * 100))% · \(label)")
            NeonOutlineButton(title: "Jeda unduhan", systemImage: "pause.fill") { store.cancel() }
        case .loading:
            HStack(spacing: 10) { ProgressView().tint(Neon.cyan); ket("Membuka data kota…") }
        case .ready:
            Text("Kota siap dipakai.").font(.system(size: 13, weight: .semibold)).foregroundColor(Neon.green)
        case .failed(let msg):
            Text(msg).font(.system(size: 13)).foregroundColor(Neon.red)
            NeonButton(title: "Lanjutkan unduhan", systemImage: "arrow.clockwise", tinggi: 48) { store.download() }
        }
    }

    /// Interior GTA dan objek SA-MP untuk pemain yang mengunduh kota di versi lama.
    @ViewBuilder private var tambahan: some View {
        switch store.extra {
        case .missing(let dl, let disk):
            ket("Interior dan objek SA-MP (dipakai bangunan buatan server) belum ada. Perlu unduh \(WorldStore.mb(dl)), butuh ruang \(WorldStore.mb(disk)).")
            NeonButton(title: "Unduh interior", systemImage: "arrow.down.circle.fill", tinggi: 48) { store.downloadExtra() }
        case .downloading(let v, let label):
            BatangMaju(nilai: v)
            ket("\(Int(v * 100))% · \(label)")
            NeonOutlineButton(title: "Jeda unduhan", systemImage: "pause.fill") { store.cancelExtra() }
        case .failed(let msg):
            Text(msg).font(.system(size: 13)).foregroundColor(Neon.red)
            NeonOutlineButton(title: "Lanjutkan unduhan", systemImage: "arrow.clockwise") { store.downloadExtra() }
        default:
            EmptyView()
        }
    }

    private func ket(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundColor(Neon.textDim) }
}
