import SwiftUI

/// Menu jeda: kartu pemain, daftar menu, info server, dan peta kecil.
struct MenuJeda: View {
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var settings: AppSettings
    var buka: (LayarGame) -> Void
    var keluar: () -> Void
    @State private var yakinKeluar = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let baris = min(46, max(30, (h - 24) / 8.6))
            ZStack {
                Color(hex: 0x050816, alpha: 0.72).ignoresSafeArea()
                    .onTapGesture { session.paused = false }
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image("clrp_logo").resizable().scaledToFit().frame(maxHeight: h * 0.36)
                            .frame(maxWidth: .infinity).accessibilityHidden(true)
                        Spacer(minLength: 0)
                        kartuPemain
                        Text("SAMP CLRP v\(AppInfo.version) · by Benyek SAMP")
                            .font(BenyekFont.condensed(12)).foregroundColor(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7).bayangTinta()
                    }
                    .frame(width: w * 0.29)
                    .masuk(-1)
                    VStack(spacing: 5) {
                        TombolGame(judul: "Lanjutkan main", ikon: "play.fill", warna: .emas, tinggi: baris * 1.2, kiri: true) { session.paused = false }
                        menu("Peta & GPS", "map", baris, .peta)
                        menu("Pemain online", "person.2", baris, .pemain)
                        menu("Pengaturan", "gearshape", baris, .pengaturan)
                        menu("Lapor bug", "ladybug", baris, .lapor)
                        menu("Log koneksi", "doc.text", baris, .log)
                        TombolGame(judul: "Keluar dari game", ikon: "rectangle.portrait.and.arrow.right", warna: .merah, tinggi: baris, kiri: true) { yakinKeluar = true }
                    }
                    .frame(width: w * 0.29)
                    .masuk(-1, 1)
                    VStack(spacing: 10) {
                        infoServer
                        kartuPeta
                    }
                    .masuk(1, 1)
                }
                .padding(.vertical, 10)
                .frame(width: w, height: h, alignment: .top)
            }
        }
        .onAppear { session.refreshScores() }
        .alert("Keluar dari server?", isPresented: $yakinKeluar) {
            Button("Keluar", role: .destructive, action: keluar)
            Button("Lanjut main", role: .cancel) {}
        } message: { Text("Karaktermu akan terputus dari server.") }
    }

    private func menu(_ judul: String, _ ikon: String, _ tinggi: CGFloat, _ l: LayarGame) -> some View {
        TombolGame(judul: judul, ikon: ikon, warna: .gelap, tinggi: tinggi, kiri: true) { buka(l) }
    }

    private var saya: ScoreRow? { session.scores.first { $0.id == session.bridge.playerId } }

    private var kartuPemain: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(settings.nickname + " ").font(BenyekFont.condensedItalic(27)).foregroundStyle(Komik.teksEmas)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text("ID \(session.bridge.playerId)" + (saya.map { " · ping \($0.ping) ms" } ?? ""))
                .font(BenyekFont.condensed(15)).foregroundColor(Neon.cyan)
            if let s = saya {
                Text("Skor \(s.score)").font(BenyekFont.condensed(14)).foregroundColor(Neon.cyan)
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .background(Capsule().fill(Neon.cyan.opacity(0.16)))
            }
        }
        .padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelGame()
    }

    private var infoServer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text((session.serverName.isEmpty ? session.server.title : session.serverName).uppercased() + " ")
                    .font(BenyekFont.condensedItalic(20)).foregroundColor(Neon.cyan).lineLimit(2).minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                TombolTutup(sisi: 36) { session.paused = false }
            }
            Text(session.server.key).font(.system(size: 12)).foregroundColor(Neon.textDim)
            GarisPemisah()
            HStack {
                angka("Pemain online", session.scores.isEmpty ? "-" : "\(session.scores.count)", Neon.cyan)
                angka("Ping", saya.map { "\($0.ping) ms" } ?? "-", Neon.green)
                angka("Jam kota", String(format: "%02d:%02d", session.hour, session.minute), .white)
            }
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 10)
        .panelGame()
    }

    private func angka(_ judul: String, _ isi: String, _ warna: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(judul).font(.system(size: 11)).foregroundColor(Neon.textDim).lineLimit(1).minimumScaleFactor(0.7)
            Text(isi).font(BenyekFont.condensed(18)).foregroundColor(warna).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var kartuPeta: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "map").foregroundColor(Neon.cyan)
                Text("PETA & GPS ").font(BenyekFont.condensedItalic(18)).foregroundColor(Neon.cyan)
                Spacer()
                Text("Layar penuh ›").font(BenyekFont.condensed(14)).foregroundColor(Neon.magenta)
            }
            PetaKecil(live: session.map)
                .clipShape(Sudut(r: 10))
                .overlay(Sudut(r: 10).stroke(Neon.edgeField, lineWidth: 1.5))
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 10)
        .frame(maxHeight: .infinity)
        .panelGame()
        .contentShape(Rectangle())
        .onTapGesture { buka(.peta) }
        .accessibilityElement()
        .accessibilityLabel("Buka peta layar penuh")
        .accessibilityAddTraits(.isButton)
    }
}

/// Peta di sekitar pemain (menu jeda, dan latar saat main tanpa kota 3D).
struct PetaKecil: View {
    @ObservedObject var live: MapLive
    @ObservedObject private var assets = MapAssets.shared
    var lebarPeta: CGFloat = 1100
    var body: some View {
        MapLayers(live: live, assets: assets, center: live.me.map { MapAssets.unit($0.x, $0.y) } ?? CGPoint(x: 0.5, y: 0.5),
                  mapSize: lebarPeta, compact: true)
            .allowsHitTesting(false)
            .onAppear { assets.load() }
    }
}

/// Daftar pemain (TAB). Ketuk nama = OnPlayerClickPlayer.
struct PanelPemain: View {
    @EnvironmentObject var session: SampSession
    var tutup: () -> Void
    @State private var cari = ""

    var body: some View {
        PanelLayar(judul: session.serverName.isEmpty ? session.server.title : session.serverName, ikon: "person.2.fill", tutup: tutup) {
            HStack {
                Text("Pemain online: \(session.scores.count)").font(.system(size: 13)).foregroundColor(Neon.textDim)
                Spacer()
                Button { session.refreshScores() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .bold)).foregroundColor(Neon.cyan).frame(width: 40, height: 30)
                }
                .accessibilityLabel("Segarkan daftar")
            }
            baris("ID", "Nama", "Skor", "Ping", nama: Neon.cyan, lain: Neon.cyan).font(BenyekFont.condensed(15))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(session.scores) { r in
                        Button { session.clickPlayer(r.id) } label: {
                            baris("\(r.id)", r.name, "\(r.score)", "\(r.ping)", nama: Color(rgba: r.color | 0xFF), lain: .white)
                                .font(.system(size: 14, weight: .semibold))
                                .frame(height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .onAppear { session.refreshScores() }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in session.refreshScores() }
    }

    private func baris(_ id: String, _ n: String, _ skor: String, _ ping: String, nama: Color, lain: Color) -> some View {
        HStack(spacing: 8) {
            Text(id).foregroundColor(lain).frame(width: 44, alignment: .leading)
            Text(n).foregroundColor(nama).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(skor).foregroundColor(lain).frame(width: 64, alignment: .trailing)
            Text(ping).foregroundColor(lain).frame(width: 52, alignment: .trailing)
        }
    }
}

/// Log koneksi, untuk dilampirkan saat melapor masalah.
struct PanelLog: View {
    @EnvironmentObject var session: SampSession
    var tutup: () -> Void
    @State private var disalin = false

    var body: some View {
        PanelLayar(judul: "Log koneksi", ikon: "doc.text", tutup: tutup) {
            ScrollView {
                Text(session.logs.isEmpty ? "Log masih kosong." : session.logs.suffix(300).joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(Color(hex: 0xC6D2F2))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            TombolGame(judul: disalin ? "Log tersalin" : "Salin log", ikon: disalin ? "checkmark" : "doc.on.doc", warna: .biru, tinggi: 38) {
                UIPasteboard.general.string = session.logs.joined(separator: "\n")
                disalin = true
            }
            .frame(maxWidth: 220)
        }
    }
}

/// Panel tengah setinggi layar dengan judul dan tombol tutup.
struct PanelLayar<Isi: View>: View {
    var judul: String
    var ikon: String
    var tutup: () -> Void
    @ViewBuilder var isi: () -> Isi

    var body: some View {
        ZStack {
            Color(hex: 0x050816, alpha: 0.72).ignoresSafeArea().onTapGesture(perform: tutup)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: ikon).font(.system(size: 17, weight: .bold)).foregroundColor(Neon.cyan)
                    Text(judul).font(BenyekFont.condensed(21)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer()
                    TombolTutup(sisi: 36, action: tutup)
                }
                GarisPemisah()
                isi()
            }
            .padding(.leading, 24).padding(.trailing, 20).padding(.vertical, 12)
            .frame(maxWidth: 560, maxHeight: .infinity)
            .panelGame()
            .padding(.vertical, 8)
            .masuk(1)
        }
    }
}
