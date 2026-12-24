import SwiftUI

enum Tab: Int, Hashable, CaseIterable {
    case home, servers, mod, settings

    var ikon: String {
        switch self {
        case .home: return "house.fill"
        case .servers: return "server.rack"
        case .mod: return "puzzlepiece.extension.fill"
        case .settings: return "gearshape.fill"
        }
    }
    var nama: String {
        switch self {
        case .home: return "Beranda"
        case .servers: return "Server"
        case .mod: return "Mod"
        case .settings: return "Pengaturan"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var updates: UpdateChecker
    @ObservedObject private var world = WorldStore.shared
    @State private var tab: Tab = .home
    @State private var sapu = 0
    @State private var splash = true
    @State private var showGame = false
    @State private var askNick = false
    @State private var lanjutMain = false
    @State private var askCity = false
    @State private var showTeam = false
    /// Papan ketik terbuka: bilah tab minggir supaya kolom yang diisi tidak tertutup.
    @State private var mengetik = false

    var body: some View {
        ZStack {
            if showGame {
                GameView(close: tutupGame)
                    .transition(.identity)
            } else {
                launcher
            }
            if splash { PembukaKomik { splash = false }.zIndex(5) }
        }
        .background(Komik.tinta.ignoresSafeArea())
        .sheet(isPresented: $askNick, onDismiss: {
            // lanjut setelah lembar benar-benar tertutup: iOS menolak peringatan yang muncul selagi lembar menutup
            if lanjutMain { lanjutMain = false; play() }
        }) {
            NicknameSheet(onDone: { lanjutMain = true; askNick = false }).environmentObject(settings)
        }
        .alert(judulKota, isPresented: $askCity) {
            switch world.state {
            case .missing, .failed:
                Button("Unduh dulu") { world.download(); pindah(.home) }
                Button("Main tanpa kota") { mulai() }
                Button("Batal", role: .cancel) {}
            default:
                Button("Tunggu", role: .cancel) {}
                Button("Main tanpa kota") { mulai() }
            }
        } message: { Text(pesanKota) }
        .task {
            world.refresh()
            await updates.check()
        }
    }

    private var launcher: some View {
        GeometryReader { g in
            ZStack {
                PageBackground()
                VStack(spacing: 0) {
                    Group {
                        switch tab {
                        case .home: HomeView(play: play, bukaServer: { pindah(.servers) }, bukaTim: { showTeam = true })
                        case .servers: ServersView(play: play)
                        case .mod: ModView()
                        case .settings: SettingsView(bukaTim: { showTeam = true })
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !mengetik { BottomNav(tab: tab, pilih: pindah) }
                }
                // jam dan baterai tetap terbaca saat isi halaman digulir ke bawahnya
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: Komik.tinta.opacity(0.94), location: 0),
                                           .init(color: Komik.tinta.opacity(0.7), location: 0.65),
                                           .init(color: Komik.tinta.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: g.safeAreaInsets.top + 10)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                Sapuan(kunci: sapu)
                if showTeam { TeamView { showTeam = false; sapu += 1 }.zIndex(2) }
                Ledakan(aktif: !splash)
            }
            .environment(\.safeTop, g.safeAreaInsets.top)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in mengetik = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in mengetik = false }
    }

    private func pindah(_ t: Tab) {
        guard t != tab else { return }
        sapu += 1
        tab = t
    }

    // MARK: mulai main

    /// Dari tombol MAIN: pastikan nama benar, lalu tawarkan unduh kota kalau belum ada.
    private func play() {
        guard settings.nicknameValid else { askNick = true; return }
        if settings.world3D {
            switch world.state {
            case .missing, .failed, .downloading: askCity = true; return
            default: break
            }
        }
        mulai()
    }

    private func mulai() {
        MapAssets.shared.load()
        world.refresh()
        session.maxChat = 200
        session.connect(server: settings.selectedServer, nickname: settings.nickname, options: settings.connectOptions)
        showTeam = false
        showGame = true
    }

    private func tutupGame() {
        showGame = false
        ArahLayar.pakai(ArahLayar.launcher)
    }

    private var judulKota: String {
        if case .downloading = world.state { return "Kota masih diunduh" }
        return "Kota 3D belum diunduh"
    }

    private var pesanKota: String {
        switch world.state {
        case .missing(let dl, _): return "Tanpa file kota kamu hanya melihat chat dan menu server, belum bisa jalan-jalan. Unduhannya \(WorldStore.mb(dl)), sekali saja."
        case .downloading(let v, _): return "Sudah \(Int(v * 100))%. Kalau main sekarang, kota belum tampil sampai unduhan selesai."
        case .failed(let m): return m
        default: return "File kota sudah siap."
        }
    }
}

/// Navigasi bawah: empat tab, garis cyan meluncur ke tab yang dipilih.
struct BottomNav: View {
    var tab: Tab
    var pilih: (Tab) -> Void

    var body: some View {
        GeometryReader { g in
            let lebar = g.size.width / CGFloat(Tab.allCases.count)
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 0) {
                    ForEach(Tab.allCases, id: \.self) { t in item(t).frame(width: lebar) }
                }
                Rectangle().fill(Neon.cyan)
                    .frame(width: lebar * 0.72, height: 4)
                    .offset(x: lebar * CGFloat(tab.rawValue) + lebar * 0.14, y: -4)
                    .animation(.spring(response: 0.34, dampingFraction: 0.72), value: tab)
            }
            .frame(height: g.size.height, alignment: .bottom)
        }
        .frame(height: 68)
        .background(
            VStack(spacing: 0) {
                Komik.garis.frame(height: 2)
                Komik.tinta
            }
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func item(_ t: Tab) -> some View {
        let on = tab == t
        return Button { pilih(t) } label: {
            VStack(spacing: 4) {
                Image(systemName: t.ikon).font(.system(size: 21, weight: .bold))
                    .scaleEffect(on ? 1.18 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.55), value: on)
                    .frame(height: 26)
                Text(t.nama).font(BenyekFont.condensed(16)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(on ? Neon.cyan : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

struct NicknameSheet: View {
    @EnvironmentObject var settings: AppSettings
    var onDone: () -> Void
    @State private var name = ""

    var body: some View {
        LembarKomik(judul: "Siapa namamu?", ket: "Nama karaktermu di server", karakter: "tim_zayn", latar: "k_latar") {
            NeonTextField(placeholder: "Nama_Karakter", text: $name, salah: !name.isEmpty && !valid)
            Text(AppSettings.aturanNama)
                .font(.system(size: 13)).foregroundColor(!name.isEmpty && !valid ? Neon.red : Neon.textDim)
            NeonButton(title: "Simpan dan main", enabled: valid) {
                settings.nickname = name
                onDone()
            }
        }
        .onAppear { name = settings.nickname }
    }

    private var valid: Bool { AppSettings.isValidNickname(name) }
}
