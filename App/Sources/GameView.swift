import SwiftUI

/// Layar bermain: chat, HUD, textdraw, gametext, dialog, pilih karakter, tombol aksi, dan menu jeda.
struct GameView: View {
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var settings: AppSettings
    var close: () -> Void
    @State private var input = ""
    @State private var showScores = false
    @State private var showMap = false
    @FocusState private var inputFocused: Bool
    @ObservedObject private var world = WorldStore.shared

    var body: some View {
        ZStack {
            if settings.world3D, let data = world.data, world.isReady, session.phase == .spawned {
                World3DView(live: session.map, hour: session.hour, world: data,
                            onMove: { session.moveLocal($0) },
                            onCar: { session.moveCar($0) },
                            onVehicle: { session.vehicleAction($0) },
                            onShot: { session.shoot($0) },
                            onAim: { session.aim(eye: $0, dir: $1) }).ignoresSafeArea()
            } else {
                PageBackground()
            }
            TextDrawLayer().ignoresSafeArea()
            GameTextLayer()
            VStack(spacing: 8) {
                topBar
                HStack(alignment: .top) {
                    ChatBox(lines: settings.chatLines, fontSize: settings.chatFontSize, timestamps: settings.showTimestamps,
                            highlight: settings.chatHighlight ? settings.nickname : "")
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 8) {
                        HudPanel().scaleEffect(settings.hudScale, anchor: .topTrailing)
                        if session.phase == .spawned { ScriptButtonsView().opacity(max(settings.buttonOpacity, 0.8)) }
                    }
                }
                Spacer()
                if walking3D {
                    HStack(alignment: .bottom) {
                        JoystickView(size: 130 * settings.hudScale).opacity(settings.buttonOpacity)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 10) {
                            if settings.showRadar {
                                RadarView(live: session.map, diameter: 104 * settings.hudScale)
                                    .onTapGesture { showMap = true }
                            }
                            VehicleButtons().opacity(max(settings.buttonOpacity, 0.85))
                            WeaponButtons().opacity(settings.buttonOpacity)
                            MoveButtons().opacity(settings.buttonOpacity)
                        }
                    }
                } else if settings.showRadar && session.phase == .spawned && !session.classSelect {
                    HStack {
                        RadarView(live: session.map, diameter: 118 * settings.hudScale)
                            .onTapGesture { showMap = true }
                        Spacer()
                    }
                }
                if session.classSelect { classBar }
                if session.tdSelectColor != nil {
                    NeonOutlineButton(title: "TUTUP PILIHAN", systemImage: "xmark") { session.cancelTextDrawSelect() }
                        .frame(maxWidth: 260)
                }
                bottomBar
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if let d = session.dialog { DialogOverlay(dialog: d).transition(.opacity) }
            if session.paused { PauseMenu(showScores: $showScores, showMap: $showMap, exit: exit).transition(.opacity) }
            if case .disconnected(let reason) = session.phase, !session.paused { disconnectedOverlay(reason) }
        }
        .animation(.easeInOut(duration: 0.18), value: session.dialog)
        .animation(.easeInOut(duration: 0.18), value: session.paused)
        .sheet(isPresented: $showScores) { ScoreboardSheet().environmentObject(session) }
        .fullScreenCover(isPresented: $showMap) {
            FullMapView(live: session.map) { x, y in session.clickMap(x: x, y: y) }
        }
        .statusBarHidden(true)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { session.paused = true } label: {
                Image(systemName: "pause.fill").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Neon.buttonFill))
                    .overlay(Circle().stroke(Neon.magenta, lineWidth: 1))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(session.server.title).font(BenyekFont.condensed(15)).foregroundColor(Neon.text).lineLimit(1)
                Text(phaseText).font(.system(size: 11)).foregroundColor(Neon.textDim)
            }
            Spacer()
            Button { session.refreshScores(); showScores = true } label: {
                Image(systemName: "list.number").font(.system(size: 15, weight: .bold)).foregroundColor(Neon.cyan)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Neon.inner))
                    .overlay(Circle().stroke(Neon.edgeSoft, lineWidth: 1))
            }
        }
    }

    /// Dunia 3D tampil dan pemain bisa berjalan.
    private var walking3D: Bool {
        settings.world3D && world.isReady && world.data != nil && session.phase == .spawned && !session.classSelect
            && session.dialog == nil && !session.paused
    }

    private var phaseText: String {
        switch session.phase {
        case .idle: return "Tidak tersambung"
        case .connecting: return "Menyambung..."
        case .joined: return session.classSelect ? "Pilih karakter" : "Tersambung"
        case .spawned: return "Di dalam kota"
        case .disconnected: return "Terputus"
        }
    }

    private var classBar: some View {
        HStack(spacing: 10) {
            roundKey("chevron.left") { session.nextClass(-1) }
            NeonButton(title: "SPAWN", systemImage: "figure.walk") { session.spawn() }.frame(maxWidth: 200)
            roundKey("chevron.right") { session.nextClass(1) }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if settings.showKeyButtons && session.phase == .spawned {
                HStack(spacing: 8) {
                    Spacer()
                    keyButton("Y") { session.press(keys: 0, extra: 1) }
                    keyButton("N") { session.press(keys: 0, extra: 2) }
                    keyButton("H") { session.press(keys: 0, extra: 3) }
                    keyButton("F") { session.press(keys: 16) }
                    keyButton("ALT") { session.press(keys: 1024) }
                    keyButton("2") { session.press(keys: 512) }
                    keyButton("TAB") { session.press(keys: 1) }
                }
                .opacity(settings.buttonOpacity)
            }
            HStack(spacing: 8) {
                TextField("Ketik chat atau /perintah", text: $input)
                    .focused($inputFocused)
                    .submitLabel(.send)
                    .onSubmit(sendInput)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .font(.system(size: 15))
                    .foregroundColor(Neon.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Capsule().fill(Neon.glass))
                    .overlay(Capsule().stroke(Neon.edgeSoft, lineWidth: 1))
                Button(action: sendInput) {
                    Image(systemName: "paperplane.fill").foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Neon.buttonFill))
                }
                .disabled(!session.active)
            }
        }
    }

    private func sendInput() {
        session.send(input)
        input = ""
    }

    private func keyButton(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            if settings.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            action()
        } label: {
            Text(label).font(BenyekFont.condensed(16)).foregroundColor(.white)
                .frame(minWidth: 40, minHeight: 40)
                .padding(.horizontal, label.count > 1 ? 6 : 0)
                .background(Circle().fill(Neon.glass).scaleEffect(label.count > 1 ? 1.25 : 1))
                .overlay(Circle().stroke(Neon.edge, lineWidth: 1.2).scaleEffect(label.count > 1 ? 1.25 : 1))
        }
        .buttonStyle(.plain)
    }

    private func roundKey(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundColor(Neon.text)
                .frame(width: 46, height: 46)
                .background(Circle().fill(Neon.inner))
                .overlay(Circle().stroke(Neon.edge, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }

    private func disconnectedOverlay(_ reason: String) -> some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            NeonCard {
                Eyebrow(text: "Terputus")
                Text(reason).font(.system(size: 14)).foregroundColor(Neon.text)
                NeonButton(title: "SAMBUNG LAGI", systemImage: "arrow.clockwise") {
                    session.connect(server: session.server, nickname: settings.nickname, pcIdentity: settings.pcIdentity)
                }
                NeonOutlineButton(title: "KELUAR", systemImage: "xmark", action: exit)
            }
            .frame(maxWidth: 360)
            .padding()
        }
    }

    private func exit() {
        session.disconnect()
        close()
    }
}

struct ChatBox: View {
    @EnvironmentObject var session: SampSession
    var lines: Int
    var fontSize: Double
    var timestamps: Bool
    var highlight: String = ""
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(session.chat) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            if timestamps {
                                Text("[\(Self.fmt.string(from: l.time))]").foregroundColor(Neon.textDim)
                            }
                            Text(l.text)
                        }
                        .font(.system(size: fontSize, weight: .semibold))
                        .shadow(color: .black, radius: 1, x: 1, y: 1)
                        .padding(.horizontal, mine(l) ? 4 : 0)
                        .background(RoundedRectangle(cornerRadius: 4).fill(mine(l) ? Neon.magenta.opacity(0.28) : .clear))
                        .id(l.id)
                    }
                }
            }
            .frame(maxWidth: 520, maxHeight: CGFloat(lines) * (fontSize + 5), alignment: .topLeading)
            .onChange(of: session.chat.count) { _ in
                if let last = session.chat.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    private func mine(_ l: ChatLine) -> Bool {
        highlight.count >= 3 && l.plain.range(of: highlight, options: .caseInsensitive) != nil
    }
}

struct HudPanel: View {
    @EnvironmentObject var session: SampSession
    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(String(format: "%02d:%02d", session.hour, session.minute))
                .font(BenyekFont.condensedItalic(22)).foregroundColor(Neon.text)
            Text("$\(session.money)").font(BenyekFont.condensedItalic(20)).foregroundColor(Neon.green)
            bar(value: session.health, color: Neon.red, icon: "heart.fill")
            if session.armour > 0 { bar(value: session.armour, color: Neon.text, icon: "shield.fill") }
            if session.wanted > 0 {
                HStack(spacing: 1) {
                    ForEach(0..<min(6, session.wanted), id: \.self) { _ in
                        Image(systemName: "star.fill").font(.system(size: 11)).foregroundColor(Color(hex: 0xE2C063))
                    }
                }
            }
        }
        .shadow(color: .black, radius: 1, x: 1, y: 1)
    }

    private func bar(value: Int, color: Color, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10)).foregroundColor(color)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.5)).frame(width: 90, height: 8)
                Capsule().fill(color).frame(width: 90 * CGFloat(min(100, max(0, value))) / 100, height: 8)
            }
        }
    }
}

struct GameTextLayer: View {
    @EnvironmentObject var session: SampSession
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(session.gameTexts.keys.sorted(), id: \.self) { style in
                    if let g = session.gameTexts[style] {
                        Text(SampText.tilde(g.text, base: Neon.text))
                            .font(style == 1 || style == 2 ? BenyekFont.condensedItalic(40) : BenyekFont.condensed(24))
                            .multilineTextAlignment(.center)
                            .shadow(color: .black, radius: 2, x: 2, y: 2)
                            .position(x: geo.size.width / 2, y: geo.size.height * position(style))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func position(_ style: Int) -> CGFloat {
        switch style {
        case 0, 2: return 0.42
        case 1: return 0.7
        case 3, 4, 5: return 0.3
        case 6: return 0.18
        default: return 0.75
        }
    }
}

/// Menu jeda bertema neon (sama dengan menu jeda client Android).
struct PauseMenu: View {
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var updates: UpdateChecker
    @Binding var showScores: Bool
    @Binding var showMap: Bool
    var exit: () -> Void
    @State private var showSettings = false
    @State private var showLogs = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().onTapGesture { session.paused = false }
            VStack(spacing: 12) {
                Image("CityLightsLogo").resizable().scaledToFit().frame(width: 110).neonGlow(radius: 14)
                Text("MENU JEDA").font(BenyekFont.condensedItalic(26)).foregroundColor(Neon.text)
                NeonButton(title: "LANJUT", systemImage: "play.fill") { session.paused = false }
                NeonOutlineButton(title: "PETA", systemImage: "map.fill") { showMap = true }
                NeonOutlineButton(title: "PEMAIN", systemImage: "list.number") { session.refreshScores(); showScores = true }
                NeonOutlineButton(title: "PENGATURAN", systemImage: "gearshape.fill") { showSettings = true }
                NeonOutlineButton(title: "LOG KONEKSI", systemImage: "doc.text.magnifyingglass") { showLogs = true }
                NeonOutlineButton(title: "KELUAR DARI SERVER", systemImage: "rectangle.portrait.and.arrow.right", action: exit)
                Text("SAMP CLRP · BY BENYEK SAMP").font(BenyekFont.displaySemi(10)).tracking(2).foregroundColor(Neon.textDim)
            }
            .padding(22)
            .frame(maxWidth: 340)
            .background(RoundedRectangle(cornerRadius: 26).fill(Neon.glass))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Neon.edge, lineWidth: 1.5))
            .neonGlow(radius: 26)
        }
        .sheet(isPresented: $showSettings) {
            NavigationView { SettingsView().navigationBarHidden(true) }
                .environmentObject(settings).environmentObject(updates).environmentObject(session)
        }
        .sheet(isPresented: $showLogs) { LogSheet().environmentObject(session) }
    }
}

struct ScoreboardSheet: View {
    @EnvironmentObject var session: SampSession
    var body: some View {
        ZStack {
            PageBackground()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Eyebrow(text: "Pemain online")
                    Spacer()
                    Text("\(session.scores.count)").font(BenyekFont.condensed(16)).foregroundColor(Neon.text)
                    Button { session.refreshScores() } label: { Image(systemName: "arrow.clockwise").foregroundColor(Neon.cyan) }
                }
                HStack {
                    Text("ID").frame(width: 40, alignment: .leading)
                    Text("Nama")
                    Spacer()
                    Text("Skor").frame(width: 60, alignment: .trailing)
                    Text("Ping").frame(width: 50, alignment: .trailing)
                }
                .font(BenyekFont.condensed(13)).foregroundColor(Neon.textDim)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(session.scores) { r in
                            HStack {
                                Text("\(r.id)").frame(width: 40, alignment: .leading).foregroundColor(Neon.textDim)
                                Text(r.name).foregroundColor(Color(rgba: r.color | 0xFF)).lineLimit(1)
                                Spacer()
                                Text("\(r.score)").frame(width: 60, alignment: .trailing).foregroundColor(Neon.text)
                                Text("\(r.ping)").frame(width: 50, alignment: .trailing).foregroundColor(Neon.text)
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.vertical, 6).padding(.horizontal, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Neon.glassSoft))
                        }
                    }
                }
            }
            .padding(18)
        }
        .onAppear { session.refreshScores() }
    }
}

struct LogSheet: View {
    @EnvironmentObject var session: SampSession
    var body: some View {
        ZStack {
            PageBackground()
            VStack(alignment: .leading) {
                Eyebrow(text: "Log koneksi")
                ScrollView {
                    Text(session.logs.suffix(300).joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced)).foregroundColor(Neon.textDim)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(18)
        }
    }
}
