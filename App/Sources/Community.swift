import SwiftUI
import UIKit

// Bagian komunitas yang sama dengan client Android: pengumuman, galeri "Kenangan City Lights",
// traktir kopi (QRIS), lapor bug, dan Tim Kami. Semua data dari situs comun.benyekroblox.my.id.

enum CommunityLinks {
    static let website = URL(string: "https://comun.benyekroblox.my.id")!
    static let announceAPI = URL(string: "https://comun.benyekroblox.my.id/api/samp/announce")!
    static let bugAPI = URL(string: "https://comun.benyekroblox.my.id/api/samp/bug")!
    static let gallery = URL(string: "https://comun.benyekroblox.my.id/samp-clrp/galeri/galeri.json")!
}

enum InstallID {
    /// ID acak per pemasangan (dipakai website untuk membatasi laporan, sama seperti Android).
    static var value: String {
        let d = UserDefaults.standard
        if let v = d.string(forKey: "install_id"), UUID(uuidString: v) != nil { return v }
        let v = UUID().uuidString.lowercased()
        d.set(v, forKey: "install_id")
        return v
    }
}

// MARK: pengumuman

struct Announcement: Identifiable, Codable, Equatable {
    enum Tone: String, Codable { case info, event, penting }
    var id: Int64
    var message: String
    var tone: Tone
    var link: String
}

@MainActor
final class AnnouncementStore: ObservableObject {
    @Published var items: [Announcement] = []
    private let key = "announce_cache"

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let v = try? JSONDecoder().decode([Announcement].self, from: d) { items = v }
    }

    func refresh() async {
        var req = URLRequest(url: CommunityLinks.announceAPI)
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let h = resp as? HTTPURLResponse, (200...299).contains(h.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let arr = root["announcements"] as? [[String: Any]] ?? []
        var out: [Announcement] = []
        for o in arr.prefix(10) {
            let raw = (o["message"] as? String ?? "")
                .components(separatedBy: .controlCharacters).joined(separator: " ")
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !raw.isEmpty else { continue }
            let link = (o["link"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            out.append(Announcement(id: (o["id"] as? NSNumber)?.int64Value ?? 0,
                                    message: String(raw.prefix(300)),
                                    tone: Announcement.Tone(rawValue: o["tone"] as? String ?? "") ?? .info,
                                    link: link.hasPrefix("https://") && link.count <= 300 ? link : ""))
        }
        items = out
        if let d = try? JSONEncoder().encode(out) { UserDefaults.standard.set(d, forKey: key) }
    }
}

struct AnnouncementBar: View {
    var items: [Announcement]
    @State private var index = 0
    @Environment(\.openURL) private var openURL
    private let timer = Timer.publish(every: 6, on: .main, in: .common).autoconnect()

    var body: some View {
        if items.isEmpty {
            EmptyView()
        } else {
            let a = items[min(index, items.count - 1)]
            Button {
                if let u = URL(string: a.link), !a.link.isEmpty { openURL(u) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon(a.tone)).font(.system(size: 18, weight: .bold)).foregroundColor(color(a.tone))
                        .frame(width: 36, height: 36).background(Circle().fill(color(a.tone).opacity(0.15)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(a.tone)).font(BenyekFont.condensed(13)).tracking(1.5).foregroundColor(color(a.tone))
                        Text(a.message).font(.system(size: 13)).foregroundColor(Neon.text).lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    if !a.link.isEmpty { Image(systemName: "chevron.right").foregroundColor(Neon.textDim) }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 18).fill(Neon.glass))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(color(a.tone).opacity(0.7), lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            .onReceive(timer) { _ in
                guard items.count > 1 else { return }
                withAnimation(.easeInOut) { index = (index + 1) % items.count }
            }
        }
    }

    private func label(_ t: Announcement.Tone) -> String {
        switch t { case .penting: return "PENTING"; case .event: return "EVENT"; case .info: return "PENGUMUMAN" }
    }
    private func icon(_ t: Announcement.Tone) -> String {
        switch t { case .penting: return "exclamationmark.triangle.fill"; case .event: return "party.popper.fill"; case .info: return "megaphone.fill" }
    }
    private func color(_ t: Announcement.Tone) -> Color {
        switch t { case .penting: return Neon.red; case .event: return Neon.magenta; case .info: return Neon.cyan }
    }
}

// MARK: galeri Kenangan City Lights

struct GalleryItem: Identifiable, Hashable {
    var id: String { url.absoluteString }
    var kind: String
    var url: URL
    var thumb: URL
    var title: String
    var date: String
}

@MainActor
final class GalleryStore: ObservableObject {
    @Published var items: [GalleryItem] = []
    @Published var loaded = false

    func refresh() async {
        var req = URLRequest(url: CommunityLinks.gallery)
        req.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { loaded = true; return }
        let base = CommunityLinks.gallery
        items = (root["items"] as? [[String: Any]] ?? []).compactMap { o in
            guard let full = o["url"] as? String, !full.isEmpty,
                  let u = URL(string: full, relativeTo: base)?.absoluteURL, u.scheme == "https" else { return nil }
            let t = URL(string: o["thumb"] as? String ?? full, relativeTo: base)?.absoluteURL ?? u
            return GalleryItem(kind: o["type"] as? String ?? "foto", url: u, thumb: t.scheme == "https" ? t : u,
                               title: o["title"] as? String ?? "", date: o["date"] as? String ?? "")
        }
        loaded = true
    }
}

struct MemoriesCard: View {
    @StateObject private var store = GalleryStore()
    @State private var open: GalleryItem?
    @Environment(\.openURL) private var openURL

    var body: some View {
        NeonCard(glow: 0.6, padding: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kenangan City Lights").font(BenyekFont.condensed(20)).foregroundColor(Neon.text)
                    Text(store.items.isEmpty ? "Foto & video komunitas" : "Foto & video komunitas · \(store.items.count)")
                        .font(.system(size: 12)).foregroundColor(Neon.textDim)
                }
                Spacer()
                Image(systemName: "photo.stack.fill").foregroundColor(Neon.magenta)
            }
            if store.items.isEmpty {
                Text(store.loaded ? "Galeri belum bisa dimuat." : "Memuat galeri...").font(.system(size: 12)).foregroundColor(Neon.textDim)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.items) { it in
                            Button {
                                if it.kind == "video" { openURL(it.url) } else { open = it }
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    AsyncImage(url: it.thumb) { img in img.resizable().scaledToFill() } placeholder: { Neon.inner }
                                        .frame(width: 150, height: 100).clipped()
                                    if it.kind == "video" {
                                        Image(systemName: "play.circle.fill").font(.system(size: 30)).foregroundColor(.white)
                                            .frame(width: 150, height: 100)
                                    }
                                    if !it.title.isEmpty {
                                        Text(it.title).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                            .padding(6).frame(width: 150, alignment: .leading)
                                            .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Neon.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .task { if store.items.isEmpty { await store.refresh() } }
        .fullScreenCover(item: $open) { it in PhotoViewer(item: it) }
    }
}

struct PhotoViewer: View {
    let item: GalleryItem
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            AsyncImage(url: item.url) { img in img.resizable().scaledToFit() } placeholder: { ProgressView().tint(Neon.cyan) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .trailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundColor(.white)
                }
                .padding()
                Spacer()
                if !item.title.isEmpty || !item.date.isEmpty {
                    Text([item.title, item.date].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 13)).foregroundColor(.white).padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

// MARK: kartu kecil Traktir / Lapor

struct PromoCard: View {
    var icon: String
    var title: String
    var bodyText: String
    var button: String
    var art: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                Image(art).resizable().scaledToFit().frame(width: 70, height: 70).offset(x: 4, y: -30)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: icon).foregroundColor(.white)
                        Text(title).font(BenyekFont.condensed(18)).foregroundColor(Neon.text).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Rectangle().fill(Neon.line).frame(height: 1)
                    Text(bodyText).font(.system(size: 12)).foregroundColor(Neon.textDim).padding(.trailing, 44)
                    Spacer(minLength: 0)
                    Text(button).font(BenyekFont.condensed(15)).foregroundColor(Neon.text)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Capsule().fill(Neon.inner))
                        .overlay(Capsule().stroke(Neon.edgeSoft, lineWidth: 1.2))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(12)
            .frame(height: 176)
            .background(RoundedRectangle(cornerRadius: 18).fill(Neon.glass))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Neon.edge, lineWidth: 1.5))
            .neonGlow(radius: 18, strength: 0.6)
        }
        .buttonStyle(.plain)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct DonationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var share = false
    var body: some View {
        ZStack {
            PageBackground()
            ScrollView {
                VStack(spacing: 14) {
                    Image("ArtCoffee").resizable().scaledToFit().frame(width: 64, height: 64)
                    Text("Traktir Beli Kopi").font(BenyekFont.condensed(26)).foregroundColor(Neon.text)
                    Text("Makasih banyak sudah mau traktir kopi! Semuanya dipakai buat biaya server & pengembangan SAMP CLRP. Seikhlasnya ya, tidak ada keuntungan khusus di game.")
                        .font(.system(size: 13)).foregroundColor(Neon.textDim).multilineTextAlignment(.center)
                    Image("Qris").resizable().scaledToFit().frame(maxWidth: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .accessibilityLabel("QRIS Benyek Store")
                    Text("Scan dari HP lain, atau simpan gambar lalu pilih \"scan dari galeri\" di aplikasi e-wallet / m-banking kamu.")
                        .font(.system(size: 12)).foregroundColor(Neon.textDim).multilineTextAlignment(.center)
                    NeonButton(title: "SIMPAN / BAGIKAN QRIS", systemImage: "square.and.arrow.down") { share = true }
                    NeonOutlineButton(title: "TUTUP") { dismiss() }
                }
                .padding(22)
            }
        }
        .sheet(isPresented: $share) {
            if let img = UIImage(named: "Qris") { ShareSheet(items: [img]) }
        }
    }
}

// MARK: lapor bug

struct BugReportSheet: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var session: SampSession
    @Environment(\.dismiss) private var dismiss
    @State private var category = "lain"
    @State private var message = ""
    @State private var contact = ""
    @State private var withLog = true
    @State private var sending = false
    @State private var result: String?
    @State private var ok = false

    static let categories: [(String, String)] = [
        ("crash", "Crash / keluar sendiri"), ("grafis", "Tampilan / grafis"), ("kontrol", "Tombol / kontrol"),
        ("suara", "Suara"), ("koneksi", "Koneksi / server"), ("lain", "Lainnya"),
    ]

    var body: some View {
        ZStack {
            PageBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Image("ArtBug").resizable().scaledToFit().frame(width: 52, height: 52)
                        VStack(alignment: .leading) {
                            Text("Lapor Bug").font(BenyekFont.condensed(26)).foregroundColor(Neon.text)
                            Text("Bantu kami memperbaiki server & aplikasi").font(.system(size: 12)).foregroundColor(Neon.textDim)
                        }
                    }
                    Eyebrow(text: "Jenis")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(Self.categories, id: \.0) { c in
                            Button { category = c.0 } label: {
                                Text(c.1).font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(category == c.0 ? .white : Neon.textDim)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(Capsule().fill(category == c.0 ? AnyShapeStyle(Neon.buttonFill) : AnyShapeStyle(Neon.inner)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Eyebrow(text: "Apa yang terjadi?")
                    TextEditorNeon(text: $message, placeholder: "Contoh: saat masuk mobil di server X, suara mesin tersendat lalu game keluar")
                    NeonTextField(placeholder: "Kontak (opsional): Discord / WA", text: $contact)
                    Toggle("Lampirkan log koneksi terakhir (membantu admin mencari penyebab)", isOn: $withLog)
                        .toggleStyle(SwitchToggleStyle(tint: Neon.magenta)).foregroundColor(Neon.text).font(.system(size: 13))
                    if let result {
                        Text(result).font(.system(size: 13)).foregroundColor(ok ? Neon.green : Neon.red)
                    }
                    NeonButton(title: sending ? "MENGIRIM..." : "KIRIM LAPORAN", systemImage: "paperplane.fill",
                               enabled: !sending && message.trimmingCharacters(in: .whitespaces).count >= 5 && !ok) {
                        Task { await send() }
                    }
                    NeonOutlineButton(title: "TUTUP") { dismiss() }
                }
                .padding(22)
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        let log = withLog ? session.logs.suffix(200).joined(separator: "\n") : ""
        let dev = UIDevice.current
        var sys = utsname(); uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
        let body: [String: Any] = [
            "installId": InstallID.value,
            "nick": String(settings.nickname.prefix(24)),
            "server": String(settings.selectedServer.key.prefix(80)),
            "appVersion": "iOS \(AppInfo.version) (\(AppInfo.build))",
            "device": String("\(model), iOS \(dev.systemVersion)".prefix(80)),
            "abi": "arm64",
            "category": category,
            "message": String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000)),
            "contact": String(contact.trimmingCharacters(in: .whitespaces).prefix(80)),
            "log": String(log.suffix(60_000)),
            "logGz": "",
            "screenshot": "",
        ]
        var req = URLRequest(url: CommunityLinks.bugAPI)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("SAMP-CLRP-iOS", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200...299: ok = true; result = "Terkirim. Terima kasih sudah melapor!"
            case 429: result = "Terlalu banyak laporan. Coba lagi nanti (maks. 5 per jam)"
            case 413: result = "Laporan terlalu besar. Coba tanpa log"
            case 400: result = "Isi laporan belum lengkap (tulis minimal 5 huruf)"
            case 503: result = "Laporan bug sedang tidak aktif di server"
            default: result = "Gagal mengirim (HTTP \(code))"
            }
        } catch {
            result = "Gagal mengirim: \(error.localizedDescription)"
        }
    }
}

struct TextEditorNeon: View {
    @Binding var text: String
    var placeholder: String
    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.system(size: 14))
                .foregroundColor(Neon.text)
                .frame(minHeight: 110)
                .padding(8)
                .onAppear { UITextView.appearance().backgroundColor = .clear }
            if text.isEmpty {
                Text(placeholder).font(.system(size: 13)).foregroundColor(Neon.textDim.opacity(0.7)).padding(14).allowsHitTesting(false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Neon.inner))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edgeSoft, lineWidth: 1))
    }
}

// MARK: Tim Kami

struct TeamTeaser: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                HStack(spacing: -14) {
                    ForEach(["CharSuit", "CharRpg", "CharCrew"], id: \.self) { n in
                        Image(n).resizable().scaledToFill().frame(width: 44, height: 44, alignment: .top)
                            .clipShape(Circle()).overlay(Circle().stroke(Neon.night, lineWidth: 2))
                            .background(Circle().fill(Neon.inner))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tim Benyek Store").font(BenyekFont.condensed(20)).foregroundColor(Neon.text)
                    Text("Orang-orang di balik SAMP CLRP").font(.system(size: 12)).foregroundColor(Neon.textDim)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(Neon.textDim)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Neon.glass))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Neon.edgeSoft, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }
}

struct TeamView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var body: some View {
        ZStack {
            PageBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tim Kami").font(BenyekFont.condensed(28)).foregroundColor(Neon.text)
                            Text("Orang-orang di balik CityLights Roleplay").font(.system(size: 12)).foregroundColor(Neon.textDim)
                        }
                        Spacer()
                        Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 28)).foregroundColor(Neon.textDim) }
                    }
                    ZStack(alignment: .bottomLeading) {
                        Image("ArtHeli").resizable().scaledToFill().frame(height: 220).clipped().opacity(0.6)
                        Image("CharGroup").resizable().scaledToFit().frame(height: 220).frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 2) {
                            Eyebrow(text: "BENYEK STORE")
                            Text("Dibuat bareng, dimainkan bareng.").font(BenyekFont.display(22)).foregroundColor(Neon.text)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.clear, Neon.night.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Neon.edge, lineWidth: 1.5))
                    HStack(spacing: 10) {
                        photo("CharSuit", "Gaya bos")
                        photo("CharRpg", "Gaya jalanan")
                        photo("CharCrew", "Gaya santai")
                    }
                    Text("Momen di City Lights").font(BenyekFont.condensed(20)).foregroundColor(Neon.text)
                    ForEach([("ArtHeli", "Bareng di heliport"), ("ArtPolice", "Patroli malam"), ("ArtBoombox", "Nongkrong")], id: \.0) { a in
                        VStack(alignment: .leading, spacing: 4) {
                            Image(a.0).resizable().scaledToFill().frame(height: 170).clipped().clipShape(RoundedRectangle(cornerRadius: 16))
                            Text(a.1).font(.system(size: 12)).foregroundColor(Color(hex: 0xA3ADBB))
                        }
                    }
                    Text("SAMP CLRP dibuat oleh Benyek Store untuk pemain City Lights Roleplay di Android, PC, dan sekarang iPhone. Terima kasih sudah main dan ngetes bareng.")
                        .font(.system(size: 13)).foregroundColor(Neon.textDim)
                    NeonOutlineButton(title: "WEBSITE KOMUNITAS", systemImage: "globe") { openURL(CommunityLinks.website) }
                    Text("v\(AppInfo.version)").font(.system(size: 11)).foregroundColor(Color(hex: 0x6B7684)).frame(maxWidth: .infinity)
                }
                .padding(18)
            }
        }
    }

    private func photo(_ name: String, _ caption: String) -> some View {
        VStack(spacing: 4) {
            Image(name).resizable().scaledToFill().frame(height: 150, alignment: .top).frame(maxWidth: .infinity).clipped()
                .background(Neon.inner)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Neon.edgeSoft, lineWidth: 1))
            Text(caption).font(.system(size: 12)).foregroundColor(Color(hex: 0xA3ADBB))
        }
    }
}

/// "CityLights Roleplay · SAMP CLRP / by Benyek Store" di bawah halaman (sama dengan Android).
struct BrandFooter: View {
    var body: some View {
        VStack(spacing: 2) {
            (Text("CityLights Roleplay · ").foregroundColor(Color(hex: 0xC3CBD6)) + Text("SAMP CLRP").foregroundColor(Neon.magenta))
                .font(BenyekFont.condensed(14)).tracking(1)
            (Text("by ").foregroundColor(Color(hex: 0x8A93C0)) + Text("Benyek Store").foregroundColor(Neon.cyan))
                .font(.system(size: 12))
            Text("BY BENYEK SAMP · iOS v\(AppInfo.version)").font(BenyekFont.displaySemi(10)).tracking(2).foregroundColor(Neon.textDim)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
    }
}
