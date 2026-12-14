import SwiftUI

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    @EnvironmentObject var session: SampSession
    var play: () -> Void
    @StateObject private var announce = AnnouncementStore()
    @State private var live: ServerLive?
    @State private var loading = false
    @State private var showCoffee = false
    @State private var showBug = false
    @State private var showTeam = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                VStack(spacing: 16) {
                    if let u = updates.available { UpdateBanner(info: u) }
                    AnnouncementBar(items: announce.items)
                    serverCard
                    MemoriesCard()
                    HStack(spacing: 12) {
                        PromoCard(icon: "cup.and.saucer.fill", title: "Traktir Beli Kopi",
                                  bodyText: "Dukung server tetap hidup. Seikhlasnya lewat QRIS.",
                                  button: "Traktir", art: "ArtCoffee") { showCoffee = true }
                        PromoCard(icon: "ladybug.fill", title: "Lapor Bug",
                                  bodyText: "Ketemu error? Kirim ke admin langsung dari sini.",
                                  button: "Lapor", art: "ArtBug") { showBug = true }
                    }
                    TeamTeaser { showTeam = true }
                    iosNote
                    BrandFooter().padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, -70)
                .padding(.bottom, 24)
            }
        }
        .ignoresSafeArea(edges: .top)
        .task { await refresh() }
        .refreshable { await refresh(); await updates.check() }
        .sheet(isPresented: $showCoffee) { DonationSheet() }
        .sheet(isPresented: $showBug) { BugReportSheet().environmentObject(settings).environmentObject(session) }
        .fullScreenCover(isPresented: $showTeam) { TeamView() }
    }

    /// Hero 360pt dengan foto kota yang memudar ke latar, logo kiri atas, tombol website kanan atas.
    private var hero: some View {
        ZStack(alignment: .top) {
            Image("HomeHero").resizable().scaledToFill()
                .frame(height: 360).frame(maxWidth: .infinity).clipped()
                .overlay(LinearGradient(stops: [
                    .init(color: Neon.night.opacity(0.35), location: 0),
                    .init(color: .clear, location: 0.3),
                    .init(color: Neon.night.opacity(0.85), location: 0.78),
                    .init(color: Neon.night, location: 1),
                ], startPoint: .top, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image("CityLightsLogo").resizable().scaledToFit().frame(width: 92)
                        .neonGlow(radius: 14, strength: 0.7)
                    Spacer()
                    Button { openURL(CommunityLinks.website) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                            Text("WEBSITE").font(BenyekFont.condensed(14)).tracking(1)
                        }
                        .foregroundColor(Neon.text)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(Capsule().fill(Neon.glassSoft))
                        .overlay(Capsule().stroke(Neon.edgeSoft, lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("SELAMAT DATANG").font(BenyekFont.condensed(15)).tracking(3).foregroundColor(Neon.cyan)
                Text(settings.nickname.isEmpty ? "Pemain baru" : settings.nickname.replacingOccurrences(of: "_", with: " "))
                    .font(BenyekFont.display(30)).foregroundColor(Neon.text).lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: Neon.cyan.opacity(0.5), radius: 10)
            }
            .padding(.horizontal, 18)
            .padding(.top, 58)
            .padding(.bottom, 82)
            .frame(height: 360)
        }
    }

    /// Kartu server bertumpuk seperti Android: dua lapis kartu di belakang + foto skyline.
    private var serverCard: some View {
        let s = settings.selectedServer
        let online = live?.ok == true
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 22).fill(Neon.purple.opacity(0.25))
                .padding(.horizontal, 22).offset(y: -12)
            RoundedRectangle(cornerRadius: 22).fill(Neon.blue.opacity(0.30))
                .padding(.horizontal, 11).offset(y: -6)
            ZStack(alignment: .bottomLeading) {
                Image("CardSkyline").resizable().scaledToFill()
                    .frame(height: 250).frame(maxWidth: .infinity).clipped()
                    .overlay(LinearGradient(colors: [Neon.night.opacity(0.15), Neon.night.opacity(0.92)], startPoint: .top, endPoint: .bottom))
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        if loading { ProgressView().tint(Neon.cyan).scaleEffect(0.7) }
                        Circle().fill(live == nil ? Neon.textDim : (online ? Neon.green : Neon.red)).frame(width: 8, height: 8)
                            .shadow(color: online ? Neon.green : .clear, radius: 5)
                        Text(statusText(online)).font(BenyekFont.condensed(14)).tracking(1)
                            .foregroundColor(online ? Neon.green : Neon.textDim)
                    }
                    .onTapGesture { Task { await refresh() } }
                    Text(live?.hostname.isEmpty == false ? live!.hostname : s.title)
                        .font(BenyekFont.display(26)).foregroundColor(Neon.text).lineLimit(2).minimumScaleFactor(0.6)
                    HStack(alignment: .bottom, spacing: 20) {
                        stat(live.map { "\($0.players)/\($0.maxPlayers)" } ?? "-", "Pemain online")
                        stat(live.map { $0.ok ? "\($0.ping) ms" : "-" } ?? "-", "Ping")
                        Spacer()
                        Button(action: play) {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                Text("PLAY").font(BenyekFont.condensed(19)).tracking(1)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 20).frame(height: 44)
                            .background(Capsule().fill(Neon.buttonFill))
                            .overlay(Capsule().stroke(Neon.magenta.opacity(0.8), lineWidth: 1.2))
                            .neonGlow(radius: 22, strength: 0.8)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("\(s.key) · mod server diperiksa otomatis")
                        .font(.system(size: 11, design: .monospaced)).foregroundColor(Neon.textDim)
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Neon.edge, lineWidth: 1.5))
            .neonGlow(radius: 22, strength: 0.8)
        }
        .padding(.top, 12)
    }

    private func statusText(_ online: Bool) -> String {
        if loading && live == nil { return "Memeriksa server..." }
        if live == nil { return "Ketuk untuk cek" }
        let official = settings.selectedServer.key == ServerEntry.cityLights.key
        return online ? (official ? "Server Resmi · Online" : "Online") : "Offline · ketuk untuk cek"
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(BenyekFont.display(22)).foregroundColor(Neon.text)
            Text(label).font(.system(size: 11)).foregroundColor(Neon.textDim)
        }
    }

    private var iosNote: some View {
        NeonCard(glow: 0.3, padding: 14) {
            Eyebrow(text: "Versi iOS · Beta")
            Text("Chat, dialog, textdraw, papan skor, pilih karakter, dan tombol aksi server sudah jalan. Dunia 3D GTA belum ada di iOS, jadi permainan tampil dalam mode layar server.")
                .font(.system(size: 12)).foregroundColor(Neon.textDim)
        }
    }

    private func refresh() async {
        loading = true
        async let a: Void = announce.refresh()
        live = await ServerQuery.query(settings.selectedServer)
        _ = await a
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
                openURL(AppInfo.announceURL)
            }
        }
    }
}
