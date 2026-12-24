import SwiftUI

// Isi layar saat bermain: status pemain, chat, tombol SA-MP, spidometer, kabar tewas, menu server.

/// Jam, uang, darah, pelindung, dan bintang di kanan atas.
struct HudPanel: View {
    @EnvironmentObject var session: SampSession
    @ObservedObject private var senjata = WeaponLive.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(String(format: "%02d:%02d", session.hour, session.minute))
                .font(BenyekFont.condensedItalic(22)).foregroundColor(.white)
            Text(uang).font(BenyekFont.condensedItalic(24)).foregroundColor(session.money < 0 ? Neon.red : Neon.green)
            batang(session.health, [Color(hex: 0xFF4F7A), Color(hex: 0xD5121E)], "heart.fill")
            if session.armour > 0 { batang(session.armour, [Color(hex: 0xE8F0FF), Color(hex: 0x9FB6E8)], "shield.fill") }
            if session.wanted > 0 {
                HStack(spacing: 1) {
                    ForEach(0..<min(6, session.wanted), id: \.self) { _ in
                        Image(systemName: "star.fill").font(.system(size: 12)).foregroundColor(Komik.emas)
                    }
                }
            }
        }
        .bayangTinta()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Darah \(session.health), pelindung \(session.armour), uang \(session.money)")
    }

    private var uang: String {
        let n = NumberFormatter.localizedString(from: NSNumber(value: abs(session.money)), number: .decimal)
        return (session.money < 0 ? "-$" : "$") + n
    }

    private func batang(_ v: Int, _ warna: [Color], _ ikon: String) -> some View {
        let isi = CGFloat(max(0, min(100, v))) / 100
        return HStack(spacing: 5) {
            Image(systemName: ikon).font(.system(size: 10, weight: .bold)).foregroundColor(.white)
            ZStack(alignment: .leading) {
                Miring(k: 5).fill(Color(hex: 0x0B1030, alpha: 0.8))
                Miring(k: 5).fill(LinearGradient(colors: warna, startPoint: .top, endPoint: .bottom))
                    .frame(width: isi > 0 ? max(8, 104 * isi) : 0)
            }
            .frame(width: 104, height: 12)
            .overlay(Miring(k: 5).stroke(Komik.tinta, lineWidth: 1.6))
        }
    }
}

// MARK: chat

/// Chat server. Diketuk untuk mengetik; saat mengetik latarnya gelap dan riwayatnya bisa digulir.
struct ChatGame: View {
    @EnvironmentObject var session: SampSession
    @EnvironmentObject var settings: AppSettings
    @Binding var mengetik: Bool
    var tinggi: CGFloat

    @State private var isi = ""
    @State private var riwayat: [String] = []
    @State private var posisi = -1
    @FocusState private var fokus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ChatBox(lines: settings.chatLines, fontSize: settings.chatFontSize, timestamps: settings.showTimestamps,
                    highlight: settings.chatHighlight ? settings.nickname : "", tinggi: tinggi)
                .padding(mengetik ? 8 : 0)
                .background(Sudut(r: 10).fill(Color(hex: 0x0B1030, alpha: mengetik ? 0.82 : 0)))
                .contentShape(Rectangle())
                .onTapGesture { buka() }
                .accessibilityAction(named: "Tulis pesan") { buka() }
            if mengetik { baris }
        }
        .onChange(of: fokus) { ada in
            // papan ketik ditutup pemain: kembali ke permainan
            if !ada && mengetik { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if !fokus { mengetik = false } } }
        }
        .onChange(of: mengetik) { ya in if ya { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { fokus = true } } }
    }

    private var baris: some View {
        HStack(spacing: 6) {
            TombolKunci(label: "/", sisi: 40) { if !isi.hasPrefix("/") { isi = "/" + isi }; fokus = true }
            TextField("", text: $isi, prompt: Text("Ketik chat atau /perintah").foregroundColor(Neon.textDim))
                .focused($fokus)
                .submitLabel(.send)
                .onSubmit(kirim)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .font(.system(size: 16)).foregroundColor(.white).tint(Neon.cyan)
                .padding(.horizontal, 12).frame(height: 40)
                .background(Sudut(r: 10).fill(Color(hex: 0x070A20, alpha: 0.92)))
                .overlay(Sudut(r: 10).stroke(Neon.edgeField, lineWidth: 1.5))
            TombolKunci(label: "Sebelumnya", ikon: "chevron.up", sisi: 40) { panggil(1) }.disabled(riwayat.isEmpty)
            TombolKunci(label: "Berikutnya", ikon: "chevron.down", sisi: 40) { panggil(-1) }.disabled(riwayat.isEmpty)
            TombolKunci(label: "Kirim", ikon: "paperplane.fill", aktif: true, sisi: 40, action: kirim)
        }
    }

    private func buka() {
        guard session.active else { return }
        posisi = -1
        mengetik = true
    }

    private func panggil(_ arah: Int) {
        let p = max(-1, min(riwayat.count - 1, posisi + arah))
        posisi = p
        isi = p < 0 ? "" : riwayat[p]
        fokus = true
    }

    private func kirim() {
        let t = isi.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty {
            session.send(t)
            riwayat.removeAll { $0 == t }
            riwayat.insert(t, at: 0)
            if riwayat.count > 30 { riwayat.removeLast() }
        }
        isi = ""
        posisi = -1
        fokus = false
        mengetik = false
    }
}

struct ChatBox: View {
    @EnvironmentObject var session: SampSession
    var lines: Int
    var fontSize: Double
    var timestamps: Bool
    var highlight: String = ""
    var tinggi: CGFloat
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
                        .shadow(color: .black, radius: 0.6, x: 1, y: 1)
                        .padding(.horizontal, mine(l) ? 4 : 0)
                        .background(Sudut(r: 5).fill(mine(l) ? Neon.blue.opacity(0.35) : .clear))
                        .id(l.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .frame(height: min(tinggi, CGFloat(lines) * (fontSize + 5)))
            // id baris terakhir, bukan jumlahnya: jumlah tidak berubah lagi setelah chat penuh
            .onChange(of: session.chat.last?.id) { id in
                if let id { proxy.scrollTo(id, anchor: .bottom) }
            }
            .onChange(of: tinggi) { _ in
                if let id = session.chat.last?.id { proxy.scrollTo(id, anchor: .bottom) }
            }
            .onAppear { if let id = session.chat.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
        }
    }

    private func mine(_ l: ChatLine) -> Bool {
        highlight.count >= 3 && l.plain.range(of: highlight, options: .caseInsensitive) != nil
    }
}

// MARK: tombol SA-MP

/// Deretan tombol SA-MP di bawah radar; ">>" untuk membuka dan "<<" untuk menutupnya.
struct BarisKunci: View {
    @EnvironmentObject var session: SampSession
    @AppStorage("kunci_buka") private var buka = true
    var sisi: CGFloat
    var skor: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            TombolKunci(label: buka ? "<<" : ">>", sisi: sisi) { withAnimation(.easeOut(duration: 0.16)) { buka.toggle() } }
            if buka {
                kunci("MENU") { session.paused = true }
                kunci("TAB") { session.press(keys: 1); skor() }
                kunci("ALT") { session.press(keys: 1024) }
                kunci("F") { Self.tekanF(session) }
                kunci("H") { session.press(keys: VehicleLive.shared.inside ? 2 : 0, extra: 3) }
                kunci("Y") { session.press(keys: 0, extra: 1) }
                kunci("N") { session.press(keys: 0, extra: 2) }
                kunci("G") {
                    if VehicleLive.shared.near != nil && !VehicleLive.shared.inside { VehicleLive.shared.request = .enterPassenger }
                }
                kunci("C") { session.press(keys: 2) }
                kunci("2") { session.press(keys: 512) }
            }
        }
    }

    private func kunci(_ s: String, _ a: @escaping () -> Void) -> some View {
        TombolKunci(label: s, sisi: sisi) { Getar.ringan(); a() }
    }

    /// F: turun kalau di kendaraan, naik kalau ada kendaraan di dekat. Tombolnya sendiri tetap dikirim (pintu, toko).
    static func tekanF(_ session: SampSession) {
        let v = VehicleLive.shared
        if v.inside { v.request = .exit } else if v.near != nil { v.request = .enterDriver }
        session.press(keys: 16)
    }
}

// MARK: kabar & tulisan besar

/// "A menembak B" di kanan layar.
struct KabarView: View {
    @EnvironmentObject var session: SampSession
    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            ForEach(session.kabar) { k in
                HStack(spacing: 6) {
                    if !k.pembunuh.isEmpty { Text(k.pembunuh).foregroundColor(Color(rgba: k.warnaPembunuh | 0xFF)) }
                    Text(nama(k)).font(BenyekFont.condensed(11)).foregroundColor(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Miring(k: 4).fill(Color(hex: 0x0B1030, alpha: 0.8)))
                    Text(k.korban).foregroundColor(Color(rgba: k.warnaKorban | 0xFF))
                }
                .font(.system(size: 12, weight: .bold)).lineLimit(1)
                .bayangTinta(0.8)
            }
        }
        .allowsHitTesting(false)
    }

    private func nama(_ k: KabarTewas) -> String {
        switch k.senjata {
        case 200: return "masuk"
        case 201: return "keluar"
        case 49: return "tertabrak"
        case 50: return "baling-baling"
        case 51: return "ledakan"
        case 53: return "tenggelam"
        case 54: return "jatuh"
        case 0: return "pukulan"
        default: return k.pembunuh.isEmpty ? "tewas" : (WeaponInfo.table[k.senjata]?.name ?? "tewas")
        }
    }
}

struct GameTextLayer: View {
    @EnvironmentObject var session: SampSession
    var body: some View {
        GeometryReader { geo in
            let s = min(1.4, max(0.7, geo.size.height / 390))
            ZStack {
                ForEach(session.gameTexts.keys.sorted(), id: \.self) { style in
                    if let g = session.gameTexts[style] {
                        Text(SampText.tilde(g.text, base: Neon.text))
                            .font(style == 1 || style == 2 ? BenyekFont.condensedItalic(40 * s) : BenyekFont.condensed(26 * s))
                            .multilineTextAlignment(.center)
                            .shadow(color: .black, radius: 1.5, x: 1.5, y: 1.5)
                            .frame(maxWidth: geo.size.width * 0.8)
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

/// Layar tewas.
struct TewasView: View {
    var keterangan: String
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xD5121E, alpha: 0.1), Color(hex: 0x3A0318, alpha: 0.75)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 10) {
                Text("KAMU TEWAS ").font(BenyekFont.condensedItalic(64)).foregroundColor(Color(hex: 0xFF2D55)).hantam(0, miring: 0)
                    .shadow(color: Color(hex: 0xFF2D55, alpha: 0.7), radius: 12)
                if !keterangan.isEmpty {
                    Text(keterangan).font(BenyekFont.condensed(18)).foregroundColor(.white).bayangTinta()
                }
                Text("Menunggu respawn…").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(Miring(k: 8).fill(Color(hex: 0x3A0318, alpha: 0.9)))
                    .overlay(Miring(k: 8).stroke(Komik.tinta, lineWidth: 2))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: spidometer

/// Spidometer bulat 0-240 dengan jarum merah, angka km/jam, dan darah kendaraan.
struct SpidoView: View {
    @ObservedObject private var live = SpidoLive.shared
    var ukuran: CGFloat = 112

    // derajat searah jarum jam dari arah atas: mulai kiri bawah, berakhir kanan bawah
    private static let awal = -135.0, busur = 270.0

    var body: some View {
        HStack(alignment: .center, spacing: -6) {
            ZStack {
                Circle().fill(Color(hex: 0x0B1030, alpha: 0.88))
                Canvas { c, sz in Self.gambar(&c, sz) }
                jarum
                VStack(spacing: -4) {
                    Text("\(live.laju)").font(BenyekFont.condensedItalic(ukuran * 0.23)).foregroundColor(.white)
                    Text("KM/H").font(BenyekFont.condensedItalic(ukuran * 0.1)).foregroundColor(Komik.emas)
                }
                .offset(y: ukuran * 0.29)
            }
            .frame(width: ukuran, height: ukuran)
            .overlay(Circle().stroke(Komik.tinta, lineWidth: 3))
            .zIndex(1)
            darah
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kecepatan \(live.laju) kilometer per jam, kondisi kendaraan \(live.darah) persen")
    }

    private var jarum: some View {
        let v = min(1, Double(live.laju) / 240)
        return Path { p in
            let r = ukuran / 2
            p.move(to: CGPoint(x: r - 2.4, y: r + 6))
            p.addLine(to: CGPoint(x: r, y: r - r * 0.74))
            p.addLine(to: CGPoint(x: r + 2.4, y: r + 6))
            p.closeSubpath()
        }
        .fill(Color(hex: 0xFF3B4E))
        .overlay(Circle().fill(Color.white).frame(width: 7, height: 7))
        .rotationEffect(.degrees(Self.awal + v * Self.busur))
        .animation(.linear(duration: 0.12), value: live.laju)
    }

    private var darah: some View {
        let d = live.darah
        let warna = d > 60 ? Neon.green : (d > 30 ? Komik.oranye : Neon.red)
        return HStack(spacing: 6) {
            Image(systemName: "car.fill").font(.system(size: 12, weight: .bold)).foregroundColor(d > 30 ? .white : Neon.red)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(hex: 0x33407C))
                Rectangle().fill(warna).frame(width: 46 * CGFloat(d) / 100)
            }
            .frame(width: 46, height: 8)
            Text("\(d)").font(BenyekFont.condensedItalic(16)).foregroundColor(.white).frame(width: 28, alignment: .trailing)
        }
        .padding(.leading, 14).padding(.trailing, 10)
        .frame(height: 28)
        .background(Miring(k: 6).fill(Color(hex: 0x0B1030, alpha: 0.88)))
        .overlay(Miring(k: 6).stroke(Komik.tinta, lineWidth: 2))
    }

    private static func gambar(_ c: inout GraphicsContext, _ sz: CGSize) {
        let r = sz.width / 2, pusat = CGPoint(x: r, y: r)
        func titik(_ v: Double, _ jari: CGFloat) -> CGPoint {
            let a = (awal + v * busur - 90) * .pi / 180
            return CGPoint(x: pusat.x + CGFloat(cos(a)) * jari, y: pusat.y + CGFloat(sin(a)) * jari)
        }
        // busur warna: biru ke ungu, merah mulai 200
        let bagian = 40
        for i in 0..<bagian {
            let a = Double(i) / Double(bagian), b = Double(i + 1) / Double(bagian) + 0.004
            var p = Path()
            p.move(to: titik(a, r - 6)); p.addLine(to: titik(min(1, b), r - 6))
            let warna: Color = a >= 200.0 / 240 ? Color(hex: 0xD5121E)
                : Color(red: 0.0 + 0.7 * a, green: 0.75 - 0.5 * a, blue: 1)
            c.stroke(p, with: .color(warna), lineWidth: 5)
        }
        for v in stride(from: 0, through: 240, by: 20) {
            let f = Double(v) / 240, besar = v % 40 == 0
            var p = Path()
            p.move(to: titik(f, r - 9)); p.addLine(to: titik(f, r - (besar ? 16 : 13)))
            c.stroke(p, with: .color(v >= 200 ? Color(hex: 0xFF5A6A) : .white), lineWidth: besar ? 2 : 1)
            if besar {
                c.draw(Text("\(v)").font(BenyekFont.condensedItalic(r * 0.17)).foregroundColor(v >= 200 ? Color(hex: 0xFF5A6A) : .white), at: titik(f, r - 26))
            }
        }
    }
}

// MARK: menu server (CreateMenu)

struct MenuServerView: View {
    @EnvironmentObject var session: SampSession
    var menu: ServerMenu
    var tinggi: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ChipJudul(SampText.stripTilde(menu.judul), ukuran: 20, baris: 1)
                Spacer()
                TombolTutup(sisi: 34) { session.quitMenu() }
            }
            if menu.kolom.contains(where: { !$0.isEmpty }) {
                kolom(menu.kolom, Neon.cyan).padding(.horizontal, 12)
            }
            GulirMuat(maks: max(80, tinggi - 90)) {
                VStack(spacing: 4) {
                    ForEach(menu.baris.indices, id: \.self) { i in
                        let boleh = menu.aktif.indices.contains(i) ? menu.aktif[i] : true
                        Button { Getar.ringan(); session.pickMenu(i) } label: {
                            kolom(menu.baris[i], boleh ? .white : Neon.textDim.opacity(0.6))
                                .padding(.horizontal, 12).frame(minHeight: 40)
                                .background(Miring(k: 7).fill(Color(hex: 0x16204D, alpha: 0.85)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(GayaTekan())
                        .disabled(!boleh)
                    }
                }
            }
        }
        .padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 12)
        .frame(width: 300)
        .panelGame()
    }

    private func kolom(_ isi: [String], _ warna: Color) -> some View {
        HStack(spacing: 8) {
            ForEach(isi.indices, id: \.self) { i in
                Text(SampText.tilde(isi[i], base: warna))
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: i == 0 ? .leading : .trailing)
            }
        }
    }
}
