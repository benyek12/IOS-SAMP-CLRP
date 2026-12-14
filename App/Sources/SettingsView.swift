import SwiftUI

/// Pengaturan dengan susunan yang sama seperti client Android: kepala NeonHero lalu kartu per bagian
/// (Profil, Chat, Kontrol, Koneksi, Bantuan, Tentang).
struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    @EnvironmentObject var session: SampSession
    @Environment(\.openURL) private var openURL
    @State private var bugOpen = false
    @State private var teamOpen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NeonHero(systemImage: "gearshape.fill", title: "Pengaturan",
                         subtitle: "Atur game sesuai keinginanmu. Disimpan di HP ini dan dipakai saat game dimulai.")

                NeonSection(icon: "person.fill", title: "Profil", subtitle: "Nama yang dipakai di server") {
                    NeonTextField(placeholder: "Nama_Belakang", text: $settings.nickname)
                    if !settings.nickname.isEmpty && !settings.nicknameValid {
                        Text("3–24 karakter: huruf, angka, _ [ ] ( ) . @ $ =").font(.system(size: 12)).foregroundColor(Neon.red)
                    }
                }

                NeonSection(icon: "bubble.left.and.bubble.right.fill", title: "Chat", subtitle: "Tampilan chat di layar") {
                    ChipRow(icon: "textformat.size", label: "Ukuran tulisan", options: [11, 13, 15, 18],
                            selected: Int(settings.chatFontSize)) { settings.chatFontSize = Double($0) }
                    ChipRow(icon: "list.number", label: "Baris chat", options: [6, 8, 10, 15],
                            selected: settings.chatLines) { settings.chatLines = $0 }
                    NeonToggleRow(title: "Jam di chat", subtitle: "[jam:menit:detik] di depan pesan", isOn: $settings.showTimestamps)
                    NeonToggleRow(title: "Sorot nama sendiri", subtitle: "Nick kamu diberi warna di chat supaya tidak terlewat saat ramai",
                                  isOn: $settings.chatHighlight)
                }

                NeonSection(icon: "gamecontroller.fill", title: "Kontrol", subtitle: "Tombol aksi & HUD") {
                    NeonToggleRow(title: "Tombol aksi", subtitle: "Y · N · H · F · ALT · 2 · TAB di layar game", isOn: $settings.showKeyButtons)
                    slider("Transparansi tombol", value: $settings.buttonOpacity, range: 0.3...1, format: "%.0f%%", scale: 100)
                    slider("Ukuran HUD", value: $settings.hudScale, range: 0.7...1.5, format: "%.0f%%", scale: 100)
                    NeonToggleRow(title: "Getar", subtitle: "Getar halus saat tombol ditekan", isOn: $settings.haptics)
                    NeonToggleRow(title: "Radar", subtitle: "Peta kecil di kiri bawah, ketuk untuk peta penuh", isOn: $settings.showRadar)
                }

                World3DSection()

                NeonSection(icon: "wifi", title: "Koneksi", subtitle: "Cara masuk server") {
                    Text("Masuk server khusus PC").font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
                    NeonChips(options: ["Selalu PC", "Mati"], selected: settings.pcIdentity ? 0 : 1) { settings.pcIdentity = $0 == 0 }
                    Text(settings.pcIdentity
                         ? "Selalu masuk sebagai client PC (0.3.7-R2). Server khusus HP mungkin menganggapmu pemain PC."
                         : "Masuk sebagai client HP seperti biasa. Nyalakan kalau server menolak pemain HP.")
                        .font(.system(size: 12)).foregroundColor(Neon.textDim)
                    NeonToggleRow(title: "Model custom 0.3.DL",
                                  subtitle: "Unduh objek custom dari server saat masuk. Skin custom masih tampil dengan skin dasarnya.",
                                  isOn: $settings.dlModels)
                }

                NeonSection(icon: "person.crop.circle.badge.questionmark", title: "Bantuan", subtitle: "Lapor bug & tentang aplikasi") {
                    HStack(spacing: 10) {
                        ActionTile(icon: "ladybug.fill", title: "Lapor bug", sub: "Langsung ke admin") { bugOpen = true }
                        ActionTile(icon: "person.3.fill", title: "Tim & kredit", sub: "Dibuat oleh Benyek Store") { teamOpen = true }
                    }
                }

                NeonSection(icon: "info.circle.fill", title: "Tentang", subtitle: "Versi & update") {
                    Text("SAMP CLRP iOS v\(AppInfo.version) (build \(AppInfo.build))").font(BenyekFont.condensed(17)).foregroundColor(Neon.text)
                    Text("BY BENYEK SAMP").font(BenyekFont.displaySemi(11)).tracking(2).foregroundColor(Neon.cyan)
                    if let u = updates.available {
                        Text("Versi \(u.versionName) sudah tersedia.").foregroundColor(Neon.magenta).font(.footnote)
                    } else if updates.checked {
                        Text(updates.lastError == nil ? "Ini versi terbaru." : "Cek update gagal: \(updates.lastError!)")
                            .foregroundColor(Neon.textDim).font(.footnote)
                    }
                    HStack(spacing: 10) {
                        NeonOutlineButton(title: "HALAMAN UPDATE", systemImage: "safari") { openURL(AppInfo.announceURL) }
                        NeonOutlineButton(title: "CEK UPDATE", systemImage: "arrow.clockwise") { Task { await updates.check() } }
                    }
                }
                BrandFooter()
            }
            .padding(18)
        }
        .sheet(isPresented: $bugOpen) { BugReportSheet().environmentObject(settings).environmentObject(session) }
        .fullScreenCover(isPresented: $teamOpen) { TeamView() }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
                Spacer()
                Text(String(format: format, value.wrappedValue * scale)).font(BenyekFont.condensed(16)).foregroundColor(Neon.cyan)
            }
            Slider(value: value, in: range).tint(Neon.cyan)
        }
    }
}

/// Kartu bagian bergaya Android NeonSection: ikon bulat, judul, sub judul, isi.
struct NeonSection<Content: View>: View {
    var icon: String
    var title: String
    var subtitle: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        NeonCard(glow: 0.5, padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundColor(Neon.cyan)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Neon.inner))
                    .overlay(Circle().stroke(Neon.edgeSoft, lineWidth: 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(BenyekFont.condensed(20)).foregroundColor(Neon.text)
                    Text(subtitle).font(.system(size: 12)).foregroundColor(Neon.textDim)
                }
            }
            Rectangle().fill(Neon.line).frame(height: 1)
            content()
        }
    }
}

struct NeonToggleRow: View {
    var title: String
    var subtitle: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
                Text(subtitle).font(.system(size: 12)).foregroundColor(Neon.textDim)
            }
        }
        .toggleStyle(SwitchToggleStyle(tint: Neon.magenta))
    }
}

struct NeonChips: View {
    var options: [String]
    var selected: Int
    var onPick: (Int) -> Void
    var body: some View {
        HStack(spacing: 8) {
            ForEach(options.indices, id: \.self) { i in
                Button { onPick(i) } label: {
                    Text(options[i]).font(BenyekFont.condensed(15))
                        .foregroundColor(i == selected ? .white : Neon.textDim)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Capsule().fill(i == selected ? AnyShapeStyle(Neon.buttonFill) : AnyShapeStyle(Neon.inner)))
                        .overlay(Capsule().stroke(i == selected ? AnyShapeStyle(Neon.magenta.opacity(0.7)) : AnyShapeStyle(Neon.line), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ChipRow: View {
    var icon: String
    var label: String
    var options: [Int]
    var selected: Int
    var onPick: (Int) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundColor(Neon.cyan)
                Text(label).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
            }
            NeonChips(options: options.map(String.init), selected: options.firstIndex(of: selected) ?? -1) { onPick(options[$0]) }
        }
    }
}

struct ActionTile: View {
    var icon: String
    var title: String
    var sub: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 20)).foregroundColor(Neon.magenta)
                Text(title).font(BenyekFont.condensed(17)).foregroundColor(Neon.text)
                Text(sub).font(.system(size: 11)).foregroundColor(Neon.textDim).lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Neon.inner))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edgeSoft, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}


/// Unduh dan atur dunia 3D (kota GTA dari paket game resmi).
struct World3DSection: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var store = WorldStore.shared
    @State private var confirmDelete = false

    /// Interior GTA dan objek SA-MP untuk pemain yang mengunduh kota di versi lama.
    @ViewBuilder private var extraRows: some View {
        switch store.extra {
        case .missing(let dl, let disk):
            Text("Interior dan objek SA-MP (dipakai mapping server) belum ada. Perlu unduh \(WorldStore.mb(dl)), butuh ruang \(WorldStore.mb(disk)).")
                .font(.system(size: 13)).foregroundColor(Neon.textDim)
            NeonOutlineButton(title: "UNDUH INTERIOR & OBJEK", systemImage: "arrow.down.circle.fill") { store.downloadExtra() }
        case .downloading(let v, let label):
            ProgressView(value: v).tint(Neon.magenta)
            Text(label).font(.system(size: 12)).foregroundColor(Neon.textDim)
            NeonOutlineButton(title: "BATAL", systemImage: "xmark") { store.cancelExtra() }
        case .failed(let msg):
            Text(msg).font(.system(size: 13)).foregroundColor(Neon.red)
            NeonOutlineButton(title: "COBA LAGI", systemImage: "arrow.clockwise") { store.downloadExtra() }
        default:
            EmptyView()
        }
    }

    var body: some View {
        NeonSection(icon: "building.2.fill", title: "Dunia 3D", subtitle: "Kota San Andreas di belakang layar game") {
            NeonToggleRow(title: "Tampilkan kota 3D", subtitle: "Jalan pakai joystick kiri. Geser layar untuk memutar kamera, cubit untuk zoom", isOn: $settings.world3D)
            switch store.state {
            case .unknown:
                Text("Memeriksa file kota…").font(.system(size: 13)).foregroundColor(Neon.textDim)
            case .missing(let dl, let disk):
                Text("Perlu unduh \(WorldStore.mb(dl)) dari paket game resmi (butuh ruang \(WorldStore.mb(disk))). Biarkan app tetap terbuka selama mengunduh.")
                    .font(.system(size: 13)).foregroundColor(Neon.textDim)
                NeonOutlineButton(title: "UNDUH KOTA", systemImage: "arrow.down.circle.fill") { store.download() }
            case .downloading(let v, let label):
                ProgressView(value: v).tint(Neon.magenta)
                Text(label).font(.system(size: 12)).foregroundColor(Neon.textDim)
                NeonOutlineButton(title: "BATAL", systemImage: "xmark") { store.cancel() }
            case .loading:
                ProgressView().tint(Neon.magenta)
                Text("Membuka data kota…").font(.system(size: 12)).foregroundColor(Neon.textDim)
            case .ready:
                Text("Kota siap. Tampil otomatis setelah kamu spawn di server.").font(.system(size: 13)).foregroundColor(Neon.green)
                extraRows
                NeonOutlineButton(title: "HAPUS FILE KOTA", systemImage: "trash") { confirmDelete = true }
            case .failed(let msg):
                Text(msg).font(.system(size: 13)).foregroundColor(Neon.red)
                NeonOutlineButton(title: "COBA LAGI", systemImage: "arrow.clockwise") { store.download() }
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
}
