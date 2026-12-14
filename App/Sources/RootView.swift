import SwiftUI

enum Tab: Hashable { case home, servers, mod, settings }

struct RootView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var updates: UpdateChecker
    @State private var tab: Tab = .home
    @State private var splash = true
    @State private var showGame = false
    @State private var askNick = false

    var body: some View {
        ZStack {
            PageBackground()
            VStack(spacing: 0) {
                Group {
                    switch tab {
                    case .home: HomeView(play: play)
                    case .servers: ServersView(play: play)
                    case .mod: ModView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                BottomNav(tab: $tab, play: play)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }
            if splash { SplashView().transition(.opacity) }
        }
        .fullScreenCover(isPresented: $showGame) {
            GameView(close: { showGame = false })
                .environmentObject(settings).environmentObject(session).environmentObject(updates)
        }
        .sheet(isPresented: $askNick) { NicknameSheet(onDone: { askNick = false; play() }).environmentObject(settings) }
        .task {
            await updates.check()
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            withAnimation(.easeOut(duration: 0.5)) { splash = false }
        }
    }

    private func play() {
        guard settings.nicknameValid else { askNick = true; return }
        let s = settings.selectedServer
        MapAssets.shared.load()
        WorldStore.shared.refresh()
        session.connect(server: s, nickname: settings.nickname, pcIdentity: settings.pcIdentity)
        session.maxChat = max(50, settings.chatLines * 10)
        showGame = true
    }
}

struct SplashView: View {
    @State private var appear = false
    var body: some View {
        ZStack {
            Neon.night.ignoresSafeArea()
            Image("SplashBG").resizable().scaledToFill().ignoresSafeArea().opacity(0.55)
            LinearGradient(colors: [.clear, Neon.night.opacity(0.9)], startPoint: .center, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 14) {
                Image("CityLightsLogo").resizable().scaledToFit().frame(width: 230)
                    .neonGlow(radius: 22, strength: 0.9)
                    .scaleEffect(appear ? 1 : 0.85)
                Text("SAMP CLRP").font(BenyekFont.condensedItalic(40)).foregroundColor(Neon.text)
                Text("BY BENYEK SAMP").font(BenyekFont.displaySemi(12)).tracking(4).foregroundColor(Neon.cyan)
            }
            .opacity(appear ? 1 : 0)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { appear = true } }
    }
}

/// Navigasi bawah yang sama dengan client Android: 4 tab + tombol MAIN bulat di tengah.
struct BottomNav: View {
    @Binding var tab: Tab
    var play: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(hex: 0x0B1030, alpha: 0.94))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Neon.edgeSoft, lineWidth: 1.2))
                .frame(height: 68)
                .shadow(color: Neon.purple.opacity(0.35), radius: 14)
            HStack(spacing: 0) {
                item(.home, "house.fill", "Beranda")
                item(.servers, "server.rack", "Server")
                Color.clear.frame(width: 84)
                item(.mod, "puzzlepiece.extension.fill", "Mod")
                item(.settings, "gearshape.fill", "Pengaturan")
            }
            .frame(height: 68)
            PlayButton(action: play).offset(y: -16)
        }
        .frame(height: 84, alignment: .bottom)
    }

    private func item(_ t: Tab, _ icon: String, _ label: String) -> some View {
        let on = tab == t
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { tab = t }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                Text(label).font(BenyekFont.condensed(12))
            }
            .foregroundColor(on ? Neon.cyan : Neon.textDim)
            .shadow(color: on ? Neon.cyan.opacity(0.7) : .clear, radius: 6)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

/// Tombol MAIN: cincin gradasi berputar dan cahaya magenta berdenyut.
struct PlayButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            PulseClock(period: 2.4) { pulse, spin in
                AnyView(
                    ZStack {
                        Circle().fill(Neon.magenta.opacity(0.25 + 0.25 * pulse)).frame(width: 84, height: 84).blur(radius: 10)
                        Circle()
                            .stroke(AngularGradient(colors: [Neon.cyan, Neon.purple, Neon.magenta, Neon.cyan], center: .center), lineWidth: 4)
                            .frame(width: 74, height: 74)
                            .rotationEffect(.degrees(spin))
                        Circle().fill(Neon.buttonFill).frame(width: 64, height: 64)
                        VStack(spacing: 0) {
                            Image(systemName: "play.fill").font(.system(size: 20, weight: .bold))
                            Text("MAIN").font(BenyekFont.condensedItalic(14))
                        }
                        .foregroundColor(.white)
                    }
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Main")
    }
}

struct NicknameSheet: View {
    @EnvironmentObject var settings: AppSettings
    var onDone: () -> Void
    @State private var name = ""

    var body: some View {
        ZStack {
            PageBackground()
            VStack(alignment: .leading, spacing: 16) {
                Eyebrow(text: "NAMA PEMAIN")
                Text("Isi nama karakter dulu").font(BenyekFont.display(22)).foregroundColor(Neon.text)
                Text("Contoh: Benyek_Hantu. 3 sampai 24 huruf, angka, atau _ [ ] ( ) $ @ . =")
                    .font(.footnote).foregroundColor(Neon.textDim)
                NeonTextField(placeholder: "Nama_Karakter", text: $name)
                NeonButton(title: "SIMPAN DAN MAIN", systemImage: "play.fill", enabled: valid) {
                    settings.nickname = name
                    onDone()
                }
                Spacer()
            }
            .padding(24)
        }
        .onAppear { name = settings.nickname }
    }

    private var valid: Bool { AppSettings.isValidNickname(name) }
}

struct NeonTextField: View {
    var placeholder: String
    @Binding var text: String
    var secure = false
    var body: some View {
        Group {
            if secure { SecureField(placeholder, text: $text) } else { TextField(placeholder, text: $text) }
        }
        .textInputAutocapitalization(.never)
        .disableAutocorrection(true)
        .font(BenyekFont.displaySemi(16))
        .foregroundColor(Neon.text)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Neon.inner))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edgeSoft, lineWidth: 1))
    }
}
