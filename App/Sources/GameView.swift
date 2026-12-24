import SwiftUI

/// Panel yang dibuka di atas permainan.
enum LayarGame: Identifiable {
    case peta, pemain, pengaturan, lapor, log
    var id: Self { self }
}

/// Layar bermain: dunia 3D (atau peta kalau file kota belum ada), textdraw, HUD, tombol, dialog,
/// menu jeda, dan layar loading.
struct GameView: View {
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    var close: () -> Void
    @ObservedObject private var world = WorldStore.shared
    @ObservedObject private var vehicle = VehicleLive.shared
    @State private var mengetik = false
    @State private var layar: LayarGame?
    @State private var lembar: LayarGame?
    @State private var peta = false
    /// Layar loading masih menutupi permainan.
    @State private var memuat = true

    var body: some View {
        ZStack {
            latar.zIndex(0)
            TextDrawLayer(items: textDraw, pilih: session.tdSelectColor) { session.clickTextDraw($0) }
                .ignoresSafeArea()
                .allowsHitTesting(session.tdSelectColor != nil)
                // saat server meminta memilih, textdraw harus di atas semua tombol lain
                .zIndex(session.tdSelectColor != nil ? 4 : 1)
                .opacity(memuat || session.paused ? 0 : 1)
            GameTextLayer().zIndex(2)
            if let t = session.tewas { TewasView(keterangan: t).zIndex(2) }
            if !memuat && !session.paused { hud.ignoresSafeArea(.keyboard).zIndex(3) }
            if session.tdSelectColor != nil && session.dialog == nil && !session.paused && !memuat { tutupPilihan.zIndex(5) }
            if session.hp.kotak != nil && !session.paused && !memuat { LapisanHp(hp: session.hp).zIndex(5.5) }
            if let d = session.dialog, !session.paused { DialogOverlay(dialog: d).id(d.nomor).zIndex(6) }
            if session.paused { MenuJeda(buka: buka, keluar: exit).zIndex(7).transition(.opacity) }
            if layar == .pemain { PanelPemain { layar = nil }.zIndex(8) }
            if layar == .log { PanelLog { layar = nil }.zIndex(8) }
            if memuat || putus != nil {
                LayarMuat(nick: settings.nickname, gagal: putus, kembali: exit, sambungLagi: sambungLagi)
                    .zIndex(9).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: session.paused)
        .animation(.easeInOut(duration: 0.35), value: memuat)
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlaysTersembunyi()
        .fullScreenCover(isPresented: $peta) {
            FullMapView(live: session.map) { x, y in session.clickMap(x: x, y: y) }
        }
        .sheet(item: $lembar) { l in
            Group {
                if l == .lapor { BugReportSheet() } else {
                    ZStack(alignment: .topTrailing) {
                        PageBackground()
                        SettingsView(bukaTim: nil, diGame: true)
                        TombolTutup { lembar = nil }.padding(14)
                    }
                }
            }
            .environmentObject(settings).environmentObject(updates).environmentObject(session)
        }
        .onAppear { ArahLayar.pakai(.landscape) }
        .onDisappear { PlayerInput.shared.reset() }
        .task(id: session.phase) { await tungguSiap() }
        .onChange(of: session.siap) { if $0 { selesaiMemuat() } }
        .onChange(of: session.paused) { if $0 { mengetik = false; PlayerInput.shared.reset() } }
    }

    /// Textdraw server, tanpa gambar HP server yang sudah diganti HP kita.
    private var textDraw: [Int: TextDrawItem] {
        session.hpSembunyi.isEmpty ? session.textDraws : session.textDraws.filter { !session.hpSembunyi.contains($0.key) }
    }

    // MARK: loading

    private var putus: String? {
        if case .disconnected(let r) = session.phase { return r }
        return nil
    }

    /// Layar loading hilang begitu ada yang bisa dilakukan pemain, atau beberapa detik setelah diterima
    /// server (ada server yang hanya menampilkan chat).
    private func tungguSiap() async {
        switch session.phase {
        case .connecting:
            memuat = !session.siap
        case .joined:
            if session.siap { selesaiMemuat(); return }
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            if !Task.isCancelled { selesaiMemuat() }
        case .spawned:
            selesaiMemuat()
        default: break
        }
    }

    private func selesaiMemuat() { if memuat { memuat = false } }

    private func sambungLagi() {
        layar = nil
        memuat = true
        session.connect(server: session.server, nickname: settings.nickname, options: settings.connectOptions)
    }

    private func exit() {
        session.disconnect()
        close()
    }

    private func buka(_ l: LayarGame) {
        switch l {
        case .peta: peta = true
        case .pengaturan, .lapor: lembar = l
        case .pemain, .log: layar = l
        }
    }

    // MARK: latar

    private var tampil3D: Bool {
        settings.world3D && world.isReady && world.data != nil
            && (session.phase == .spawned || session.serverCamera || session.classSelect)
    }

    /// Bisa berjalan sendiri di dunia 3D.
    private var bisaJalan: Bool { tampil3D && session.phase == .spawned && !session.classSelect && !session.spectating }

    @ViewBuilder private var latar: some View {
        if tampil3D, let data = world.data {
            World3DView(live: session.map, hour: session.hour, world: data,
                        onMove: { session.moveLocal($0) },
                        onCar: { session.moveCar($0) },
                        onVehicle: { session.vehicleAction($0) },
                        onShot: { session.shoot($0) },
                        onAim: { session.aim(eye: $0, dir: $1) },
                        onSpectatorCamera: { session.spectatorCamera($0) }).ignoresSafeArea()
        } else {
            ZStack {
                PageBackground()
                if session.phase == .spawned {
                    // tanpa file kota: peta kota di sekitar pemain
                    PetaKecil(live: session.map, lebarPeta: 2600).ignoresSafeArea()
                    Color(hex: 0x050816, alpha: 0.35).ignoresSafeArea()
                }
            }
        }
    }

    // MARK: HUD

    private var hud: some View {
        GeometryReader { g in
            let h = g.size.height, w = g.size.width
            let s = min(1.35, max(0.78, h / 380)) * settings.hudScale
            let radar = settings.showRadar && session.phase == .spawned
            ZStack(alignment: .topLeading) {
                if mengetik {
                    // ketuk di luar chat = selesai mengetik
                    Color.black.opacity(0.001).onTapGesture { mengetik = false }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 12) {
                        if radar && !mengetik {
                            RadarView(live: session.map, diameter: 100 * s)
                                .onTapGesture { peta = true }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Radar, ketuk untuk membuka peta")
                                .accessibilityAddTraits(.isButton)
                                .padding(.top, 8)
                        }
                        ChatGame(mengetik: $mengetik, tinggi: mengetik ? max(70, h * 0.27) : h * 0.4)
                            .frame(width: mengetik ? min(620, w * 0.86) : w * (radar ? 0.42 : 0.5))
                    }
                    if !mengetik && settings.showKeyButtons && session.phase == .spawned && session.tdSelectColor == nil {
                        BarisKunci(sisi: 36 * min(1.15, s)) { layar = .pemain }
                            .opacity(settings.buttonOpacity)
                    }
                }
                if !mengetik {
                    if !session.hpBuka { kanan(s).frame(width: w, alignment: .topTrailing) }
                    if session.tdSelectColor == nil { kontrol(s).frame(width: w, height: h, alignment: .bottom) }
                    bawahTengah(w, h, s)
                    if let m = session.menu {
                        MenuServerView(menu: m, tinggi: h * 0.86).frame(width: w, height: h, alignment: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func kanan(_ s: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                HudPanel().scaleEffect(min(1.2, s), anchor: .topTrailing)
                TombolKunci(label: "Menu jeda", ikon: "line.3.horizontal", sisi: 40) { session.paused = true }
            }
            KabarView().padding(.top, 30 * max(0, s - 1))
            if session.phase == .spawned { ScriptButtonsView() }
        }
    }

    @ViewBuilder private func kontrol(_ s: CGFloat) -> some View {
        if bisaJalan && session.dialog == nil && session.menu == nil {
            HStack(alignment: .bottom) {
                KontrolKiri(skala: s).padding(.leading, 12).padding(.bottom, 10)
                Spacer(minLength: 0)
                if vehicle.inside && settings.showSpeedo && !session.spidoServer && !session.hpBuka {
                    SpidoView(ukuran: 108 * s)
                    Spacer(minLength: 0)
                }
                if !session.hpBuka { KontrolKanan(skala: s).padding(.trailing, 4).padding(.bottom, 6) }
            }
            .opacity(settings.buttonOpacity)
        }
    }

    @ViewBuilder private func bawahTengah(_ w: CGFloat, _ h: CGFloat, _ s: CGFloat) -> some View {
        Group {
            if session.classSelect && !session.spectating && session.dialog == nil && session.menu == nil && session.tdSelectColor == nil {
                HStack(spacing: 10) {
                    TombolKunci(label: "Karakter sebelumnya", ikon: "chevron.left", sisi: 50) { Getar.ringan(); session.nextClass(-1) }
                    TombolGame(judul: "Spawn", ikon: "figure.walk", warna: .emas, tinggi: 50) { Getar.ringan(); session.spawn() }.frame(width: 190)
                    TombolKunci(label: "Karakter berikutnya", ikon: "chevron.right", sisi: 50) { Getar.ringan(); session.nextClass(1) }
                }
            } else if session.phase == .spawned && settings.world3D && !tampil3D {
                Text(world.busy ? "Kota sedang disiapkan…" : "File kota belum diunduh. Unduh di Beranda untuk bermain di kota 3D.")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(Miring(k: 8).fill(Color(hex: 0x0B1030, alpha: 0.9)))
                    .overlay(Miring(k: 8).stroke(Komik.tinta, lineWidth: 2))
            }
        }
        .padding(.bottom, 8)
        .frame(width: w, height: h, alignment: .bottom)
        .allowsHitTesting(session.classSelect)
    }

    /// Server meminta memilih textdraw: tombol batal seperti ESC di PC.
    private var tutupPilihan: some View {
        HStack(spacing: 8) {
            TombolKunci(label: "Menu jeda", ikon: "line.3.horizontal", sisi: 38) { session.paused = true }
            Button { session.tutupPilihan() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "xmark")
                    Text("Tutup")
                }
                .font(BenyekFont.condensed(16)).foregroundColor(.white)
                .padding(.horizontal, 14).frame(height: 38)
                .background(Miring(k: 7).fill(Komik.merah))
                .overlay(Miring(k: 7).stroke(Komik.tinta, lineWidth: 2))
            }
            .buttonStyle(GayaTekan())
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

private extension View {
    /// Garis Home iPhone diredupkan supaya tidak mengganggu tombol bawah (iOS 16 ke atas).
    @ViewBuilder func persistentSystemOverlaysTersembunyi() -> some View {
        if #available(iOS 16.0, *) { persistentSystemOverlays(.hidden) } else { self }
    }
}
