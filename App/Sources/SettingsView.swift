import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NeonHero(systemImage: "gearshape.fill", title: "Pengaturan", subtitle: "Nama, kontrol, dan tampilan")
                NeonCard {
                    Eyebrow(text: "Nama pemain")
                    NeonTextField(placeholder: "Nama_Karakter", text: $settings.nickname)
                    if !settings.nickname.isEmpty && !settings.nicknameValid {
                        Text("Nama harus 3 sampai 24 karakter, tanpa spasi.").font(.footnote).foregroundColor(Neon.red)
                    }
                }
                NeonCard {
                    Eyebrow(text: "Kontrol")
                    Toggle("Tampilkan tombol Y N H F ALT 2 TAB", isOn: $settings.showKeyButtons)
                    slider("Transparansi tombol", value: $settings.buttonOpacity, range: 0.3...1, format: "%.0f%%", scale: 100)
                    Toggle("Getar saat tombol ditekan", isOn: $settings.haptics)
                }
                .toggleStyle(SwitchToggleStyle(tint: Neon.magenta))
                .foregroundColor(Neon.text)
                NeonCard {
                    Eyebrow(text: "Tampilan")
                    Stepper("Baris chat: \(settings.chatLines)", value: $settings.chatLines, in: 4...20)
                    slider("Ukuran huruf chat", value: $settings.chatFontSize, range: 10...20, format: "%.0f pt", scale: 1)
                    slider("Ukuran HUD", value: $settings.hudScale, range: 0.7...1.5, format: "%.0f%%", scale: 100)
                    Toggle("Jam di setiap chat", isOn: $settings.showTimestamps)
                }
                .toggleStyle(SwitchToggleStyle(tint: Neon.magenta))
                .foregroundColor(Neon.text)
                NeonCard {
                    Eyebrow(text: "Koneksi")
                    Toggle("Masuk sebagai client PC", isOn: $settings.pcIdentity)
                    Text("Nyalakan hanya kalau server menolak client HP.").font(.footnote).foregroundColor(Neon.textDim)
                }
                .toggleStyle(SwitchToggleStyle(tint: Neon.magenta))
                .foregroundColor(Neon.text)
                NeonCard(glow: 0.4) {
                    Eyebrow(text: "Tentang")
                    Text("SAMP CLRP v\(AppInfo.version) (build \(AppInfo.build))").font(BenyekFont.condensed(17)).foregroundColor(Neon.text)
                    Text("BY BENYEK SAMP").font(BenyekFont.displaySemi(11)).tracking(2).foregroundColor(Neon.cyan)
                    if let u = updates.available {
                        Text("Versi \(u.versionName) sudah tersedia.").foregroundColor(Neon.magenta).font(.footnote)
                    } else if updates.checked {
                        Text(updates.lastError == nil ? "Ini versi terbaru." : "Cek update gagal: \(updates.lastError!)")
                            .foregroundColor(Neon.textDim).font(.footnote)
                    }
                    NeonOutlineButton(title: "HALAMAN UPDATE", systemImage: "safari") { openURL(AppInfo.announceURL) }
                    NeonOutlineButton(title: "CEK UPDATE", systemImage: "arrow.clockwise") { Task { await updates.check() } }
                }
            }
            .padding(18)
        }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text(String(format: format, value.wrappedValue * scale)).foregroundColor(Neon.cyan)
            }
            Slider(value: value, in: range).tint(Neon.cyan)
        }
    }
}
