import SwiftUI

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    var play: () -> Void
    @State private var live: ServerLive?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                hero
                if let u = updates.available { UpdateBanner(info: u) }
                serverCard
                NeonButton(title: "MAIN SEKARANG", systemImage: "play.fill", action: play)
                infoCard
                footer
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .task { await refresh() }
        .refreshable { await refresh(); await updates.check() }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Image("HomeHero").resizable().scaledToFill()
                .frame(height: 210).clipped()
                .overlay(LinearGradient(colors: [.clear, Neon.night.opacity(0.95)], startPoint: .top, endPoint: .bottom))
            HStack(alignment: .bottom, spacing: 12) {
                Image("CityLightsLogo").resizable().scaledToFit().frame(width: 96)
                    .neonGlow(radius: 14, strength: 0.8)
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "Selamat datang")
                    Text(settings.nickname.isEmpty ? "Warga Kota" : settings.nickname.replacingOccurrences(of: "_", with: " "))
                        .font(BenyekFont.display(24)).foregroundColor(Neon.text).lineLimit(1)
                    Text("SAMP CLRP · BY BENYEK SAMP").font(BenyekFont.condensed(13)).foregroundColor(Neon.textDim)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Neon.edge, lineWidth: 1.5))
        .neonGlow(radius: 24, strength: 0.7)
    }

    private var serverCard: some View {
        let s = settings.selectedServer
        return NeonCard {
            HStack {
                Image("ClrpRound").resizable().scaledToFit().frame(width: 46, height: 46).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(live?.hostname.isEmpty == false ? live!.hostname : s.title)
                        .font(BenyekFont.condensed(19)).foregroundColor(Neon.text).lineLimit(1)
                    Text(s.key).font(.system(size: 12, design: .monospaced)).foregroundColor(Neon.textDim)
                }
                Spacer()
                statusDot
            }
            HStack(spacing: 10) {
                StatPill(icon: "person.2.fill", text: live.map { "\($0.players)/\($0.maxPlayers)" } ?? "-")
                StatPill(icon: "wifi", text: live.map { $0.ok ? "\($0.ping) ms" : "-" } ?? "-")
                StatPill(icon: "gamecontroller.fill", text: live?.gamemode.isEmpty == false ? live!.gamemode : "SA-MP")
            }
        }
    }

    private var statusDot: some View {
        let online = live?.ok == true
        return HStack(spacing: 6) {
            if loading { ProgressView().tint(Neon.cyan).scaleEffect(0.7) }
            Circle().fill(online ? Neon.green : Neon.red).frame(width: 9, height: 9)
                .shadow(color: online ? Neon.green : Neon.red, radius: 5)
            Text(live == nil ? "..." : (online ? "ONLINE" : "OFFLINE"))
                .font(BenyekFont.condensed(13)).foregroundColor(online ? Neon.green : Neon.red)
        }
    }

    private var infoCard: some View {
        NeonCard(glow: 0.4) {
            Eyebrow(text: "Versi iOS")
            Text("Chat, dialog, textdraw, papan skor, pilih karakter, dan tombol aksi server sudah jalan. Dunia 3D GTA belum ada di iOS, jadi permainan tampil dalam mode layar server.")
                .font(.system(size: 13)).foregroundColor(Neon.textDim)
        }
    }

    private var footer: some View {
        VStack(spacing: 2) {
            Text("SAMP CLRP").font(BenyekFont.condensedItalic(18)).foregroundColor(Neon.text)
            Text("BY BENYEK SAMP · v\(AppInfo.version)").font(BenyekFont.displaySemi(11)).tracking(2).foregroundColor(Neon.textDim)
        }
        .padding(.top, 6)
    }

    private func refresh() async {
        loading = true
        live = await ServerQuery.query(settings.selectedServer)
        loading = false
    }
}

struct StatPill: View {
    var icon: String
    var text: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundColor(Neon.cyan)
            Text(text).font(BenyekFont.condensed(14)).foregroundColor(Neon.text).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(Neon.inner))
        .overlay(Capsule().stroke(Neon.line, lineWidth: 1))
    }
}

struct UpdateBanner: View {
    var info: UpdateInfo
    @Environment(\.openURL) private var openURL
    var body: some View {
        NeonCard(glow: 1) {
            HStack {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 26)).foregroundColor(Neon.magenta)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Update \(info.versionName) tersedia").font(BenyekFont.condensed(19)).foregroundColor(Neon.text)
                    if !info.notes.isEmpty {
                        Text(info.notes).font(.system(size: 12)).foregroundColor(Neon.textDim).lineLimit(3)
                    }
                }
            }
            NeonButton(title: "LIHAT UPDATE", systemImage: "safari") {
                openURL(info.url ?? AppInfo.announceURL)
            }
        }
    }
}
