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

extension Announcement.Tone {
    var nama: String {
        switch self { case .penting: return "PENTING"; case .event: return "EVENT"; case .info: return "INFO" }
    }
    var ikon: String {
        switch self { case .penting: return "exclamationmark.triangle.fill"; case .event: return "party.popper.fill"; case .info: return "megaphone.fill" }
    }
    var warna: Color {
        switch self { case .penting: return Color(hex: 0xFF4F7B); case .event: return Color(hex: 0xFFC542); case .info: return Neon.cyan }
    }
}

/// Pita pengumuman di Beranda, berganti tiap 6 detik. Ketuk untuk membuka semuanya.
struct AnnouncementBar: View {
    var items: [Announcement]
    var buka: () -> Void
    @State private var index = 0
    private let timer = Timer.publish(every: 6, on: .main, in: .common).autoconnect()

    init(items: [Announcement], buka: @escaping () -> Void) { self.items = items; self.buka = buka }

    var body: some View {
        if !items.isEmpty {
            let a = items[index % items.count]
            Button(action: buka) {
                HStack(spacing: 10) {
                    Text(a.tone.nama).font(BenyekFont.condensedItalic(16)).foregroundColor(Komik.tinta)
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(Miring(k: 6).fill(a.tone.warna))
                    Text(a.message).font(.system(size: 13, weight: .semibold)).foregroundColor(Neon.text)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(a.id)
                        .transition(.opacity)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundColor(Neon.textDim)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Sudut(r: 12).fill(Neon.glass))
                .overlay(Sudut(r: 12).stroke(a.tone.warna, lineWidth: 1.5))
                .contentShape(Rectangle())
            }
            .buttonStyle(GayaTekan())
            .accessibilityHint("Buka semua pengumuman")
            .onReceive(timer) { _ in
                guard items.count > 1 else { return }
                withAnimation(.easeInOut(duration: 0.3)) { index = (index + 1) % items.count }
            }
        }
    }
}

struct NewsSheet: View {
    var items: [Announcement]
    @Environment(\.openURL) private var openURL

    var body: some View {
        LembarKomik(judul: "Pengumuman", ket: "Kabar terbaru dari admin", karakter: "tim_madam", latar: "k_r_madam") {
            if items.isEmpty {
                Text("Belum ada pengumuman dari server.").font(.system(size: 14)).foregroundColor(Neon.textDim)
            }
            ForEach(items) { a in
                NeonCard(padding: 14, garis: a.tone.warna) {
                    HStack(spacing: 8) {
                        Image(systemName: a.tone.ikon)
                        Text(a.tone.nama).font(BenyekFont.condensedItalic(18))
                    }
                    .foregroundColor(a.tone.warna)
                    Text(a.message).font(.system(size: 15)).foregroundColor(Neon.text).textSelection(.enabled)
                    if let u = URL(string: a.link), !a.link.isEmpty {
                        TombolPendek(title: "Buka tautan", jenis: .kedua) { openURL(u) }
                    }
                }
            }
        }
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

/// Galeri foto & video komunitas.
struct MemoriesCard: View {
    @StateObject private var store = GalleryStore()
    @State private var open: GalleryItem?
    @State private var semua = false
    @State private var bukaDiSemua: GalleryItem?
    @Environment(\.openURL) private var openURL

    var body: some View {
        NeonCard(padding: 14, garis: Neon.edgeSoft) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Kenangan City Lights ").font(BenyekFont.condensedItalic(24)).foregroundColor(Neon.text)
                    Text("Foto & video komunitas").font(.system(size: 12)).foregroundColor(Neon.textDim)
                }
                Spacer(minLength: 6)
                if store.items.count > 3 {
                    Button { semua = true } label: {
                        Text("Lihat semua ›").font(BenyekFont.condensed(16)).foregroundColor(Komik.emas).frame(height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if store.items.isEmpty {
                Text(store.loaded ? "Galeri belum bisa dimuat." : "Memuat galeri…").font(.system(size: 13)).foregroundColor(Neon.textDim)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.items.prefix(12)) { it in foto(it) { open = it }.frame(width: 156, height: 104) }
                    }
                }
            }
        }
        .task { if store.items.isEmpty { await store.refresh() } }
        .fullScreenCover(item: $open) { PhotoViewer(item: $0) }
        .sheet(isPresented: $semua) {
            LembarKomik(judul: "Kenangan", ket: "\(store.items.count) foto & video komunitas", karakter: "tim_neptuna") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(store.items) { it in foto(it) { bukaDiSemua = it }.aspectRatio(1.5, contentMode: .fit) }
                }
            }
            .fullScreenCover(item: $bukaDiSemua) { PhotoViewer(item: $0) }
        }
    }

    private func foto(_ it: GalleryItem, _ buka: @escaping () -> Void) -> some View {
        Button {
            if it.kind == "video" { openURL(it.url) } else { buka() }
        } label: {
            Neon.inner
                .overlay(AsyncImage(url: it.thumb) { img in img.resizable().scaledToFill().allowsHitTesting(false) } placeholder: { Color.clear })
                .overlay(alignment: .bottom) {
                    if !it.title.isEmpty {
                        Text(it.title).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                    }
                }
                .overlay {
                    if it.kind == "video" { Image(systemName: "play.circle.fill").font(.system(size: 32)).foregroundColor(.white).shadow(radius: 4) }
                }
                .clipShape(Sudut(r: 12))
                .overlay(Sudut(r: 12).stroke(Komik.tinta, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel((it.kind == "video" ? "Video " : "Foto ") + it.title)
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

// MARK: traktir kopi

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct DonationSheet: View {
    @State private var share = false
    var body: some View {
        LembarKomik(judul: "Traktir kopi", ket: "Biar server tetap nyala", karakter: "tim_arin") {
            Text("Makasih banyak sudah mau traktir kopi! Semuanya dipakai buat biaya server dan pengembangan SAMP CLRP. Seikhlasnya ya, tidak ada keuntungan khusus di game.")
                .font(.system(size: 14)).foregroundColor(Neon.text)
            Image("Qris").resizable().scaledToFit()
                .frame(maxWidth: 320)
                .padding(10)
                .background(Color.white)
                .clipShape(Sudut(r: 14))
                .overlay(Sudut(r: 14).stroke(Komik.tinta, lineWidth: 3))
                .frame(maxWidth: .infinity)
                .accessibilityLabel("QRIS Benyek Store")
            NeonButton(title: "Simpan QRIS", systemImage: "square.and.arrow.down") { share = true }
            Text("Scan dari HP lain, atau simpan gambarnya lalu pilih \"scan dari galeri\" di aplikasi e-wallet atau m-banking kamu.")
                .font(.system(size: 13)).foregroundColor(Neon.textDim)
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
        LembarKomik(judul: "Lapor bug", ket: "Bantu kami memperbaikinya", karakter: "tim_vean") {
            Eyebrow(text: "Jenis masalah")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Self.categories, id: \.0) { c in
                    Button { category = c.0 } label: {
                        Text(c.1).font(BenyekFont.condensed(16)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundColor(category == c.0 ? Color(hex: 0x03182A) : Neon.text)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(Miring(k: 9).fill(category == c.0 ? Neon.cyan : Neon.inner))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GayaTekan())
                    .accessibilityAddTraits(category == c.0 ? [.isSelected] : [])
                }
            }
            Eyebrow(text: "Apa yang terjadi?")
            TextEditorNeon(text: $message, placeholder: "Contoh: saat naik mobil di server, layar berhenti lalu aplikasi tertutup")
            Eyebrow(text: "Kontak (boleh kosong)")
            NeonTextField(placeholder: "Discord atau WhatsApp", text: $contact)
            NeonToggleRow(title: "Lampirkan log koneksi", subtitle: "Membantu admin mencari penyebabnya", isOn: $withLog)
            if let result {
                Text(result).font(.system(size: 14, weight: .semibold)).foregroundColor(ok ? Neon.green : Neon.red)
            }
            NeonButton(title: sending ? "Mengirim…" : (ok ? "Terkirim" : "Kirim laporan"), systemImage: ok ? "checkmark" : "paperplane.fill",
                       enabled: !sending && message.trimmingCharacters(in: .whitespacesAndNewlines).count >= 5 && !ok) {
                Task { await send() }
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

/// Isian tulisan panjang. UITextView dipakai langsung karena latar TextEditor tidak bisa dibuat bening di iOS 15.
struct TextEditorNeon: View {
    @Binding var text: String
    var placeholder: String
    var body: some View {
        ZStack(alignment: .topLeading) {
            TulisanPanjang(text: $text).frame(height: 130).padding(6)
            if text.isEmpty {
                Text(placeholder).font(.system(size: 15)).foregroundColor(Neon.textDim.opacity(0.75))
                    .padding(.horizontal, 12).padding(.vertical, 14).allowsHitTesting(false)
            }
        }
        .background(Sudut(r: 14).fill(Color(hex: 0x070A20, alpha: 0.85)))
        .overlay(Sudut(r: 14).stroke(text.isEmpty ? AnyShapeStyle(Neon.edgeSoft) : AnyShapeStyle(Neon.edgeField), lineWidth: 1.6))
    }
}

private struct TulisanPanjang: UIViewRepresentable {
    @Binding var text: String

    final class Coordinator: NSObject, UITextViewDelegate {
        var induk: TulisanPanjang
        init(_ i: TulisanPanjang) { induk = i }
        func textViewDidChange(_ v: UITextView) { induk.text = v.text }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.backgroundColor = .clear
        v.textColor = UIColor(Neon.text)
        v.tintColor = UIColor(Neon.cyan)
        v.font = .systemFont(ofSize: 15)
        v.keyboardAppearance = .dark
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.induk = self
        if v.text != text { v.text = text }
    }
}

// MARK: Tim Kami

/// Halaman tim: satu anggota satu layar, geser atau ketuk panah untuk berpindah.
struct TeamView: View {
    var tutup: () -> Void
    @State private var nomor = 0
    @State private var arah: CGFloat = 1

    init(_ tutup: @escaping () -> Void) { self.tutup = tutup }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
            let a = Anggota.semua[nomor]
            let lebar = max(w * 1.18, h * 0.64)
            ZStack(alignment: .bottom) {
                Sinar()
                Tokoh(a.gambar, lebar: lebar)
                    .napas()
                    .masuk(arah)
                    .id(nomor)
                    .padding(.bottom, 96)
                    .frame(width: w, height: h, alignment: .bottom)
                bawah(a, g.safeAreaInsets.bottom)
                atas.padding(.top, g.safeAreaInsets.top + 8)
                    .frame(width: w, height: h, alignment: .top)
                HStack {
                    panah("chevron.left", "Anggota sebelumnya") { pindah(-1) }
                    Spacer()
                    panah("chevron.right", "Anggota berikutnya") { pindah(1) }
                }
                .padding(.horizontal, 10)
                .frame(width: w, height: h, alignment: .center)
            }
            .frame(width: w, height: h)
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                pindah(v.translation.width < 0 ? 1 : -1)
            })
            .ignoresSafeArea()
        }
        .background(Komik.tinta.ignoresSafeArea())
    }

    private var atas: some View {
        HStack {
            Button(action: tutup) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .heavy))
                    Text("Kembali").font(BenyekFont.condensed(18))
                }
                .foregroundColor(.white).padding(.horizontal, 16).frame(height: 44)
                .background(Miring(k: 9).fill(Komik.tinta))
                .contentShape(Rectangle())
            }
            .buttonStyle(GayaTekan())
            Spacer()
            Text("\(nomor + 1) / \(Anggota.semua.count)").font(BenyekFont.condensed(18)).foregroundColor(.white)
                .padding(.horizontal, 16).frame(height: 44)
                .background(Miring(k: 9).fill(Komik.tinta))
        }
        .padding(.horizontal, 14)
    }

    private func bawah(_ a: Anggota, _ aman: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TeksEmas(a.nama, a.nama.count > 8 ? 58 : 74).hantam(0.1, miring: -2)
            Text(a.jabatan).font(BenyekFont.condensed(22)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6).padding(.leading, 4)
        }
        .id(nomor)
        .padding(.horizontal, 20)
        .padding(.bottom, 18 + aman)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 188 + aman, alignment: .bottomLeading)
        .background(Poligon(0, 0.22, 1, 0, 1, 1, 0, 1).fill(Komik.tinta))
        .accessibilityElement(children: .combine)
    }

    private func panah(_ ikon: String, _ nama: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: ikon).font(.system(size: 22, weight: .black)).foregroundColor(Komik.tinta)
                .frame(width: 48, height: 56)
                .background(Miring(k: 8).fill(Komik.emasFill))
                .overlay(Miring(k: 8).stroke(Komik.tinta, lineWidth: 2.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(GayaTekan())
        .accessibilityLabel(nama)
    }

    private func pindah(_ d: Int) {
        arah = CGFloat(d)
        nomor = (nomor + d + Anggota.semua.count) % Anggota.semua.count
    }
}

/// Tulisan kecil di bawah halaman (sama dengan Android).
struct BrandFooter: View {
    var body: some View {
        VStack(spacing: 2) {
            (Text("CityLights Roleplay · ").foregroundColor(Color(hex: 0xC3CBD6)) + Text("SAMP CLRP").foregroundColor(Komik.emas))
                .font(BenyekFont.condensed(16))
            Text("iOS v\(AppInfo.version) · by Benyek Store").font(.system(size: 12)).foregroundColor(Neon.textDim)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
