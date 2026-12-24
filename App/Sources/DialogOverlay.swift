import SwiftUI

/// Dialog server SA-MP: 0 pesan, 1 isian, 2 daftar, 3 kata sandi, 4 daftar tab, 5 daftar tab berjudul.
/// Ukurannya mengikuti ruang yang tersisa, jadi tetap terpakai saat papan ketik terbuka di posisi mendatar.
struct DialogOverlay: View {
    @EnvironmentObject var session: SampSession
    let dialog: DialogState
    @State private var text = ""
    @State private var selected = 0
    @State private var diketuk = -1
    @State private var lihatSandi = false
    @State private var disalin = false
    @FocusState private var fokus: Bool

    private var isList: Bool { [2, 4, 5].contains(dialog.style) }
    private var isian: Bool { dialog.style == 1 || dialog.style == 3 }

    /// Baris isi. Baris kosong di tengah tetap dihitung supaya nomor yang dikirim ke server benar;
    /// hanya ekor kosong (akhir "\n") yang dibuang.
    private var semua: [String] {
        var r = dialog.body.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        while let l = r.last, l.isEmpty { r.removeLast() }
        return r
    }
    private var rows: [String] { dialog.style == 5 ? Array(semua.dropFirst()) : semua }
    private var header: [String] { dialog.style == 5 ? (semua.first ?? "").components(separatedBy: "\t") : [] }

    var body: some View {
        GeometryReader { g in
            let sempit = g.size.height < 270   // papan ketik terbuka di posisi mendatar
            let lebar = min(isList ? 560 : 500, g.size.width - 24)
            // tinggi isi = ruang layar dikurangi judul, isian, tombol, dan jarak di antaranya
            let bingkai: CGFloat = sempit ? 102 : 150 + (isian ? 52 : 0) + (header.isEmpty ? 0 : 26)
            let ruang = max(26, g.size.height - bingkai)
            ZStack {
                Color(hex: 0x050816, alpha: 0.6).ignoresSafeArea()
                    .onTapGesture { fokus = false }
                VStack(alignment: .leading, spacing: sempit ? 6 : 10) {
                    kepala(sempit)
                    if isList { list(lebar - 44, ruang) } else { message(sempit, ruang) }
                    // kolom isian harus tetap di tempat yang sama di kedua ukuran: kalau dibuat ulang saat papan
                    // ketik muncul, SwiftUI melepas fokusnya dan papan ketik langsung tertutup lagi
                    HStack(spacing: 8) {
                        if isian { kolomIsian }
                        if !isian || sempit { tombol(sempit ? 38 : 46).frame(width: isian ? lebar * 0.42 : nil) }
                    }
                    if isian && !sempit { tombol(46) }
                }
                .padding(.leading, 22).padding(.trailing, 18).padding(.vertical, sempit ? 8 : 14)
                .frame(width: lebar)
                .panelGame(pekat: 0.95)
                .hantamPelan()
                .frame(width: g.size.width, height: g.size.height)
            }
        }
        .onAppear {
            if isian { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { fokus = true } }
        }
    }

    private func kepala(_ sempit: Bool) -> some View {
        HStack(spacing: 10) {
            if !dialog.title.isEmpty { ChipJudul(SampText.stripColors(dialog.title), ukuran: sempit ? 16 : 20, baris: 1) }
            Spacer(minLength: 0)
            if !isList && !dialog.body.isEmpty && !sempit {
                Button {
                    UIPasteboard.general.string = SampText.stripColors(dialog.body)
                    disalin = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: disalin ? "checkmark" : "doc.on.doc")
                        Text(disalin ? "Tersalin" : "Salin teks")
                    }
                    .font(.system(size: 13)).foregroundColor(Neon.textDim).frame(height: 30)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: isi

    private func message(_ sempit: Bool, _ ruang: CGFloat) -> some View {
        GulirMuat(maks: ruang) {
            Text(SampText.colored(dialog.body.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\t", with: "    "),
                                  base: Color(hex: 0xE2E7F8)))
                .font(.system(size: sempit ? 13 : 15))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var kolomIsian: some View {
        HStack(spacing: 6) {
            Group {
                if dialog.style == 3 && !lihatSandi {
                    SecureField("", text: $text, prompt: petunjuk)
                } else {
                    TextField("", text: $text, prompt: petunjuk)
                }
            }
            .focused($fokus)
            .submitLabel(.done)
            .onSubmit { respond(true) }
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            .font(.system(size: 17)).foregroundColor(.white).tint(Neon.cyan)
            if dialog.style == 3 {
                Button { lihatSandi.toggle(); fokus = true } label: {
                    Image(systemName: lihatSandi ? "eye.slash" : "eye").foregroundColor(Neon.textDim).frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lihatSandi ? "Sembunyikan kata sandi" : "Lihat kata sandi")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(Miring(k: 8).fill(Color(hex: 0x070A20, alpha: 0.9)))
        .overlay(Miring(k: 8).stroke(Neon.edgeField, lineWidth: 1.4))
    }

    private var petunjuk: Text {
        Text(dialog.style == 3 ? "Kata sandi" : "Ketuk untuk mengisi").foregroundColor(Neon.textDim.opacity(0.8))
    }

    private func list(_ lebar: CGFloat, _ ruang: CGFloat) -> some View {
        let isi = rows.map { $0.components(separatedBy: "\t") }
        let kolom = Self.lebarKolom(isi, header, lebar - 28)
        return VStack(spacing: 4) {
            if !header.isEmpty {
                sel(header, kolom, Neon.cyan).font(BenyekFont.condensed(15)).padding(.horizontal, 14)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(isi.indices, id: \.self) { i in
                        Button {
                            // ketuk sekali memilih, ketuk lagi = tombol pertama (seperti klik ganda di PC)
                            if diketuk == i { selected = i; respond(true) } else { selected = i; diketuk = i }
                        } label: {
                            sel(isi[i], kolom, .white)
                                .font(.system(size: 15))
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .frame(minHeight: 36)
                                .background(pilihan(i))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == i ? [.isSelected] : [])
                    }
                }
            }
            .frame(height: min(ruang, max(38, CGFloat(isi.count) * 38)))
        }
    }

    @ViewBuilder private func pilihan(_ i: Int) -> some View {
        if selected == i {
            Miring(k: 6).fill(LinearGradient(colors: [Color(hex: 0x0090E0, alpha: 0.8), Color(hex: 0x0060C0, alpha: 0.6)], startPoint: .top, endPoint: .bottom))
                .overlay(Miring(k: 6).stroke(Neon.cyan, lineWidth: 1.2))
        } else {
            Color.clear
        }
    }

    private func sel(_ isi: [String], _ kolom: [CGFloat], _ warna: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(isi.indices, id: \.self) { k in
                Text(SampText.colored(isi[k], base: warna))
                    .multilineTextAlignment(.leading)
                    .frame(width: k < kolom.count ? kolom[k] : nil, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
    }

    /// Lebar kolom menurut isi terpanjangnya; dikecilkan sebanding kalau tidak muat.
    static func lebarKolom(_ isi: [[String]], _ judul: [String], _ ruang: CGFloat) -> [CGFloat] {
        let n = max(judul.count, isi.map(\.count).max() ?? 1)
        guard n > 1 else { return [ruang] }
        var butuh = [CGFloat](repeating: 24, count: n)
        for b in [judul] + isi.prefix(200) {
            for (k, s) in b.enumerated() { butuh[k] = max(butuh[k], CGFloat(SampText.stripColors(s).count) * 8.2 + 8) }
        }
        let sisa = ruang - CGFloat(n - 1) * 8
        let total = butuh.reduce(0, +)
        if total <= sisa {
            // ruang lebih dibagi rata supaya kolomnya tidak menumpuk di kiri
            return butuh.map { $0 + (sisa - total) / CGFloat(n) }
        }
        return butuh.map { $0 / total * sisa }
    }

    // MARK: tombol

    private func tombol(_ tinggi: CGFloat) -> some View {
        HStack(spacing: 10) {
            TombolGame(judul: nama(dialog.button1, "OK"), ikon: nil, warna: .emas, tinggi: tinggi) { respond(true) }
            if !dialog.button2.isEmpty {
                TombolGame(judul: nama(dialog.button2, "Batal"), ikon: nil, warna: .merah, tinggi: tinggi) { respond(false) }
            }
        }
        .frame(maxWidth: dialog.button2.isEmpty ? 220 : .infinity)
        .frame(maxWidth: .infinity)
    }

    private func nama(_ s: String, _ kosong: String) -> String {
        let t = SampText.stripColors(s).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? kosong : t
    }

    private func respond(_ ok: Bool) {
        Getar.ringan()
        fokus = false
        let listItem = isList && rows.indices.contains(selected) ? selected : -1
        let reply: String
        if isList {
            reply = listItem >= 0 ? SampText.stripColors(rows[selected].components(separatedBy: "\t").first ?? "") : ""
        } else {
            reply = text
        }
        session.respondDialog(button1: ok, listItem: listItem, text: reply)
    }
}

private struct HantamPelan: ViewModifier {
    @State private var ada = Komik.ringan
    func body(content: Content) -> some View {
        content.scaleEffect(ada ? 1 : 0.92).opacity(ada ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { ada = true } }
    }
}

extension View {
    /// Muncul dengan pantulan kecil (dialog).
    func hantamPelan() -> some View { modifier(HantamPelan()) }
}
