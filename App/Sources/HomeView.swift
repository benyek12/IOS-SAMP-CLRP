import SwiftUI

/// Beranda komik: Zayn di kursinya di depan kota (langit ikut jam HP), nama & status server, nickname,
/// tombol main, persiapan file kota, berita, tim, kenangan, traktir kopi, dan lapor bug.
struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    @EnvironmentObject var session: SampSession
    var play: () -> Void
    var bukaServer: () -> Void
    var bukaTim: () -> Void
    @StateObject private var announce = AnnouncementStore()
    @State private var live: ServerLive?
    @State private var gagal = 0
    @State private var cekUlang = 0
    @State private var showCoffee = false
    @State private var showBug = false
    @State private var showNews = false
    @Environment(\.openURL) private var openURL
    @Environment(\.safeTop) private var safeTop
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: 0) {
                    panggung(g.size.width)
                    VStack(alignment: .leading, spacing: 14) {
                        let salah = !settings.nickname.isEmpty && !settings.nicknameValid
                        NeonTextField(placeholder: "Nama_Karakter", text: nama, salah: salah)
                        if salah { Text(AppSettings.aturanNama).font(.system(size: 13)).foregroundColor(Neon.red) }
                        NeonButton(title: "Main sekarang", tinggi: 72, action: play)
                        KartuKota()
                        if let u = updates.available { UpdateBanner(info: u) }
                        AnnouncementBar(items: announce.items) { showNews = true }
                        HStack(spacing: 10) {
                            PanelDuo(judul: "Berita", bentuk: .kiri, aksi: { showNews = true }) { _ in
                                Image("k_p_timecyc").resizable().scaledToFill().allowsHitTesting(false)
                            }
                            PanelDuo(judul: "Tim CLRP", bentuk: .kanan, aksi: bukaTim) { _ in
                                Sinar()
                                Tokoh("tim_zeon", lebar: 190).offset(x: -46, y: 8)
                                Tokoh("tim_neptuna", lebar: 190).offset(x: 36, y: 8)
                            }
                        }
                        MemoriesCard()
                        HStack(spacing: 10) {
                            PanelDuo(judul: "Traktir kopi", bentuk: .kiri, aksi: { showCoffee = true }) { w in
                                Sinar()
                                Tokoh("tim_arin", lebar: 220).offset(x: -56, y: 6)
                                Image("ArtCoffee").resizable().scaledToFit().frame(width: 74, height: 74).offset(x: w - 80, y: 26)
                            }
                            PanelDuo(judul: "Lapor bug", bentuk: .kanan, aksi: { showBug = true }) { w in
                                Color(hex: 0x4A1A86)
                                Image("ArtBug").resizable().scaledToFit().frame(width: 108, height: 108).napas(0.9).offset(x: (w - 108) / 2, y: 8)
                            }
                        }
                        BrandFooter().padding(.top, 6)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .task(id: "\(settings.lastServerKey)#\(cekUlang)#\(scenePhase == .active)") { await pantau() }
        .task {
            while !Task.isCancelled {
                await announce.refresh()
                try? await Task.sleep(nanoseconds: 120_000_000_000)
            }
        }
        .sheet(isPresented: $showCoffee) { DonationSheet() }
        .sheet(isPresented: $showBug) { BugReportSheet().environmentObject(settings).environmentObject(session) }
        .sheet(isPresented: $showNews) { NewsSheet(items: announce.items) }
    }

    /// Nama dibatasi 24 huruf dan spasi jadi garis bawah (aturan SA-MP).
    private var nama: Binding<String> {
        Binding(get: { settings.nickname },
                set: { settings.nickname = String($0.replacingOccurrences(of: " ", with: "_").prefix(24)) })
    }

    private func panggung(_ w: CGFloat) -> some View {
        let tinggi = min(w * 1.32, 568)
        // layar lebar: Zayn tidak ikut membesar melebihi panggung
        let lebarZayn = min(w, tinggi * 0.8)
        return ZStack(alignment: .topLeading) {
            PanggungKota()
                .frame(width: w, height: tinggi * 0.62)
                .offset(y: 64)
            Zayn(lebar: lebarZayn)
                .frame(width: w, height: tinggi, alignment: .bottomTrailing)
                .offset(x: lebarZayn * 0.13, y: -tinggi * 0.05)
            LinearGradient(stops: [.init(color: Komik.tinta.opacity(0), location: 0), .init(color: Komik.tinta, location: 0.6)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: w, height: tinggi * 0.42)
                .offset(y: tinggi * 0.58)
                .allowsHitTesting(false)
            HStack(spacing: 8) {
                Image("clrp_logo").resizable().scaledToFit().frame(height: 62).accessibilityLabel("CityLights Roleplay")
                Spacer()
                TombolKecil(label: "", ikon: "globe") { openURL(CommunityLinks.website) }.accessibilityLabel("Website komunitas")
                TombolKecil(label: "Tim CLRP", action: bukaTim)
            }
            .padding(.horizontal, 12).padding(.top, 8)
            NamaServer(server: settings.selectedServer, live: live) { live = nil; gagal = 0; cekUlang += 1 }
                .masuk(-1, 6)
                .padding(.bottom, 12)
                .frame(width: w, height: tinggi, alignment: .bottomLeading)
        }
        .frame(width: w, height: tinggi, alignment: .topLeading)
        .clipped()
        .padding(.top, safeTop)
    }

    /// Cek status terus selama Beranda terbuka. Paket UDP bisa hilang sesekali, jadi satu kali gagal
    /// sesudah Online belum dianggap Offline.
    private func pantau() async {
        guard scenePhase == .active else { return }
        let s = settings.selectedServer
        if let l = live, l.key != s.key { live = nil; gagal = 0 }
        while !Task.isCancelled {
            var r = await ServerQuery.query(s)
            if Task.isCancelled { return }
            r.key = s.key
            if r.ok {
                gagal = 0
                live = r
            } else {
                gagal += 1
                if live?.ok != true || gagal >= 2 { live = r }
            }
            try? await Task.sleep(nanoseconds: live?.ok == true ? 20_000_000_000 : 5_000_000_000)
        }
    }
}

/// Panel komik berdua: gambar penuh, judul di pita gelap bawah.
private struct PanelDuo<Isi: View>: View {
    var judul: String
    var bentuk: Poligon
    var aksi: () -> Void
    @ViewBuilder var isi: (CGFloat) -> Isi

    var body: some View {
        Button(action: aksi) {
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    isi(g.size.width)
                    LinearGradient(stops: [.init(color: Komik.tinta.opacity(0), location: 0), .init(color: Komik.tinta, location: 0.55)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 62)
                        .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
                    Text(judul.uppercased()).font(BenyekFont.condensedItalic(24)).foregroundColor(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.leading, 14).padding(.trailing, 10).padding(.bottom, 6)
                        .frame(width: g.size.width, height: g.size.height, alignment: .bottomLeading)
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .background(Color(hex: 0x3B1B7A))
                .clipShape(bentuk)
            }
            .frame(height: 138)
            .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(judul)
    }
}

/// Nama server (dua baris, cyan & magenta) + titik online berdenyut & jumlah pemain. Ketuk = cek ulang.
private struct NamaServer: View {
    var server: ServerEntry
    var live: ServerLive?
    var cek: () -> Void

    private var nama: String {
        if server.official { return server.title }
        if let h = live?.hostname, !h.isEmpty { return h }
        return server.title
    }

    var body: some View {
        let kata = nama.split(separator: " ").map(String.init)
        let depan = kata.dropLast().joined(separator: " ")
        let belakang = kata.last ?? ""
        Button(action: cek) {
            VStack(alignment: .leading, spacing: 0) {
                if (2...3).contains(kata.count), depan.count <= 12, belakang.count <= 12 {
                    judul(depan, 44, Color(hex: 0x19C8FF))
                    judul(belakang, 44, Neon.magenta).padding(.leading, 18).padding(.top, -6)
                } else {
                    judul(nama, 28, Color(hex: 0x19C8FF)).lineLimit(2).frame(maxWidth: 250, alignment: .leading)
                }
                HStack(spacing: 10) {
                    TitikStatus(warna: warna, denyut: live?.ok == true)
                    Text(status).font(BenyekFont.condensed(18)).foregroundColor(.white).lineLimit(1)
                }
                .padding(.top, 6)
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, 16).padding(.trailing, 38).padding(.top, 14).padding(.bottom, 12)
            .background(Komik.tinta)
            .clipShape(Poligon(0, 0.12, 0.92, 0, 1, 1, 0, 1))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ketuk untuk cek ulang server")
    }

    private func judul(_ t: String, _ ukuran: CGFloat, _ warna: Color) -> some View {
        Text(t.uppercased() + "\u{2009}").font(BenyekFont.condensedItalic(ukuran)).foregroundColor(warna)
    }

    private var warna: Color {
        guard let live else { return Neon.textDim }
        return live.ok ? Color(hex: 0x46F02C) : Neon.red
    }

    private var status: String {
        guard let live else { return "Memeriksa server…" }
        return live.ok ? "Online, \(live.players)/\(live.maxPlayers) pemain · \(live.ping) ms" : "Offline, ketuk untuk cek lagi"
    }
}

struct TitikStatus: View {
    var warna: Color
    var denyut: Bool
    @State private var besar = false
    var body: some View {
        Circle().fill(warna).frame(width: 12, height: 12)
            .background(
                Circle().fill(warna).opacity(denyut ? (besar ? 0 : 0.6) : 0).scaleEffect(besar ? 2.8 : 1)
            )
            .onAppear {
                guard !Komik.ringan else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { besar = true }
                }
            }
    }
}

/// Kota di belakang Zayn: siang / senja / malam mengikuti jam HP (ketuk untuk ganti), helikopter lewat,
/// lampu sorot & bintang saat malam.
private struct PanggungKota: View {
    /// 0 siang, 1 senja, 2 malam
    @State private var waktu: Int = {
        let j = Calendar.current.component(.hour, from: Date())
        return (6...15).contains(j) ? 0 : ((16...18).contains(j) ? 1 : 2)
    }()
    @State private var geser = false
    @State private var terbang = false
    @State private var sorot = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let lebarLatar = max(w * 1.56, h * 1.14 * 841 / 400)
            ZStack(alignment: .topLeading) {
                LinearGradient(stops: [.init(color: Color(hex: 0xF9A05C), location: 0), .init(color: Color(hex: 0x8A5A68), location: 0.62),
                                       .init(color: Color(hex: 0x3A2748), location: 1)], startPoint: .top, endPoint: .bottom)
                Image("k_latar").resizable()
                    .frame(width: lebarLatar, height: lebarLatar * 400 / 841)
                    .offset(x: -w * 0.04 + (geser ? -6 : 6), y: -h * 0.14)
                LinearGradient(colors: [Color(hex: 0x58B6F2), Color(hex: 0xFFE9C0)], startPoint: .top, endPoint: .bottom)
                    .opacity(waktu == 0 ? 0.42 : 0)
                LinearGradient(stops: [.init(color: Color(hex: 0x141C6E), location: 0), .init(color: Color(hex: 0x5A2F8F), location: 0.7),
                                       .init(color: Color(hex: 0x2A1650), location: 1)], startPoint: .top, endPoint: .bottom)
                    .blendMode(.multiply)
                    .opacity(waktu == 2 ? 0.93 : 0)
                malam(w, h).opacity(waktu == 2 ? 1 : 0)
                Image("k_heli").resizable()
                    .frame(width: w * 0.23, height: w * 0.23 * 115 / 185)
                    .rotationEffect(.degrees(-4))
                    .offset(x: terbang ? -w * 0.38 : w * 1.12, y: h * 0.12)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .clipShape(Poligon(0, 0.13, 1, 0, 1, 1, 0, 0.86))
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: Komik.ringan ? 0 : 1.4)) { waktu = (waktu + 1) % 3 } }
        .accessibilityHidden(true)
        .onAppear {
            guard !Komik.ringan else { return }
            DispatchQueue.main.async {
                withAnimation(.linear(duration: 5.2).repeatForever(autoreverses: true)) { geser = true }
                withAnimation(.linear(duration: 17).repeatForever(autoreverses: false)) { terbang = true }
                withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { sorot = true }
            }
        }
    }

    private func malam(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, s in
                for i in 0..<60 {
                    let x = CGFloat((i * 67 + 13) % 101) / 101 * s.width
                    let y = CGFloat((i * 43 + 7) % 97) / 97 * s.height * 0.45
                    let r = 0.8 + CGFloat(i % 3) * 0.4
                    let warna = i % 3 == 0 ? Color(hex: 0xFFE9A8) : Color.white
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(warna.opacity(Double(1 - y / (s.height * 0.5)))))
                }
            }
            LinearGradient(colors: [Color(hex: 0xBFE6FF, alpha: 0), Color(hex: 0xBFE6FF, alpha: 0.4)], startPoint: .top, endPoint: .bottom)
                .frame(width: w * 0.18, height: h * 1.3)
                .clipShape(Poligon(0, 0, 1, 0, 0.55, 1, 0.45, 1))
                .rotationEffect(.degrees(sorot ? 30 : -42), anchor: .bottom)
                .offset(x: w * 0.50, y: -h * 0.35)
        }
    }
}

/// Zayn di kursi kulit, bernapas pelan, asap cerutunya naik.
private struct Zayn: View {
    var lebar: CGFloat
    var body: some View {
        Tokoh("tim_zayn", lebar: lebar)
            .napas()
            .overlay(asap)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var asap: some View {
        if !Komik.ringan {
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { t in
                Canvas { ctx, s in
                    let w = s.width
                    let waktu = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.2) / 4.2
                    for i in 0..<14 {
                        let u = CGFloat((waktu + Double(i) / 14).truncatingRemainder(dividingBy: 1))
                        let goyang = CGFloat(sin(Double(u) * 7 + Double(i) * 1.7))
                        let x = w * 0.102 + goyang * w * 0.018 * (1 + u * 2)
                        let y = w * 0.30 - u * w * 0.27
                        let r = w * (0.010 + u * 0.036)
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                 with: .radialGradient(Gradient(colors: [.white.opacity(0.34 * Double(1 - u)), .white.opacity(0)]),
                                                       center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Persiapan file kota di Beranda: hanya tampil kalau belum lengkap.
struct KartuKota: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var store = WorldStore.shared

    var body: some View {
        if settings.world3D {
            switch store.state {
            case .missing(let dl, let disk):
                baris("exclamationmark.circle", Neon.red, "Kota San Andreas belum diunduh",
                      "Unduh \(WorldStore.mb(dl)), butuh ruang \(WorldStore.mb(disk)). Pakai Wi-Fi kalau bisa.", "Unduh") { store.download() }
            case .failed(let m):
                baris("exclamationmark.triangle", Neon.red, "Unduhan kota berhenti", m, "Lanjut") { store.download() }
            case .downloading(let v, let label):
                kemajuan("Mengunduh kota", v, label, batal: { store.cancel() })
            case .loading:
                kemajuan("Membuka data kota", 1, "Sebentar ya…", batal: nil)
            case .ready:
                switch store.extra {
                case .missing(let dl, _):
                    baris("square.stack.3d.up", Komik.emas, "Interior & objek server belum ada",
                          "Dipakai mapping server. Unduh \(WorldStore.mb(dl)).", "Unduh") { store.downloadExtra() }
                case .downloading(let v, let label):
                    kemajuan("Mengunduh interior & objek", v, label, batal: { store.cancelExtra() })
                case .failed(let m):
                    baris("exclamationmark.triangle", Neon.red, "Unduhan interior berhenti", m, "Lanjut") { store.downloadExtra() }
                default: EmptyView()
                }
            case .unknown: EmptyView()
            }
        }
    }

    private func baris(_ ikon: String, _ warna: Color, _ judul: String, _ ket: String, _ tombol: String, aksi: @escaping () -> Void) -> some View {
        NeonCard(radius: 16, padding: 12, garis: Neon.edgeSoft) {
            HStack(spacing: 12) {
                Image(systemName: ikon).font(.system(size: 18, weight: .bold)).foregroundColor(warna)
                    .frame(width: 38, height: 38).background(Circle().fill(warna.opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(judul).font(.system(size: 15, weight: .semibold)).foregroundColor(Neon.text)
                    Text(ket).font(.system(size: 12)).foregroundColor(Neon.textDim)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                TombolPendek(title: tombol, action: aksi)
            }
        }
    }

    private func kemajuan(_ judul: String, _ v: Double, _ ket: String, batal: (() -> Void)?) -> some View {
        NeonCard(radius: 16, padding: 14, garis: Neon.edgeSoft) {
            HStack {
                Text(judul).font(BenyekFont.condensed(19)).foregroundColor(Neon.text)
                Spacer()
                if batal != nil { Text("\(Int(v * 100))%").font(BenyekFont.condensedItalic(24)).foregroundColor(Komik.emas) }
            }
            BatangMaju(nilai: v)
            HStack {
                Text(ket).font(.system(size: 12)).foregroundColor(Neon.textDim)
                Spacer()
                if let batal {
                    Button("Jeda", action: batal).font(BenyekFont.condensed(17)).foregroundColor(Neon.cyan)
                        .frame(minWidth: 44, minHeight: 32)
                }
            }
            if batal != nil {
                Text("Biarkan aplikasi terbuka. Kalau terputus, unduhan lanjut dari bagian terakhir.")
                    .font(.system(size: 12)).foregroundColor(Neon.textDim)
            }
        }
    }
}

struct UpdateBanner: View {
    var info: UpdateInfo
    @Environment(\.openURL) private var openURL
    var body: some View {
        NeonCard(radius: 16, padding: 14, garis: Komik.emas) {
            HStack(spacing: 12) {
                IconTile(icon: "arrow.down.to.line")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Update \(info.versionName) tersedia").font(BenyekFont.condensed(19)).foregroundColor(Neon.text)
                    if !info.notes.isEmpty {
                        Text(info.notes).font(.system(size: 12)).foregroundColor(Neon.textDim).lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
                TombolPendek(title: "Lihat") { openURL(AppInfo.announceURL) }
            }
        }
    }
}
