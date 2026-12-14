import SwiftUI

/// Dialog server SA-MP: 0 pesan, 1 isian, 2 daftar, 3 kata sandi, 4 daftar tab, 5 daftar tab berjudul.
struct DialogOverlay: View {
    @EnvironmentObject var session: SampSession
    let dialog: DialogState
    @State private var text = ""
    @State private var selected = 0

    private var isList: Bool { [2, 4, 5].contains(dialog.style) }

    private var rows: [String] {
        var r = dialog.body.components(separatedBy: "\n").filter { !$0.isEmpty }
        if dialog.style == 5, !r.isEmpty { r.removeFirst() }
        return r
    }

    private var header: [String] {
        guard dialog.style == 5, let first = dialog.body.components(separatedBy: "\n").first else { return [] }
        return first.components(separatedBy: "\t")
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text(SampText.colored(dialog.title, base: Neon.cyan))
                    .font(BenyekFont.condensed(20)).lineLimit(2)
                Rectangle().fill(Neon.edge).frame(height: 1.2)
                if isList { list } else { message }
                if dialog.style == 1 || dialog.style == 3 {
                    NeonTextField(placeholder: dialog.style == 3 ? "Kata sandi" : "Ketik di sini", text: $text, secure: dialog.style == 3)
                        .onSubmit { respond(true) }
                }
                HStack(spacing: 10) {
                    if !dialog.button2.isEmpty {
                        NeonOutlineButton(title: SampText.stripColors(dialog.button2).uppercased()) { respond(false) }
                    }
                    NeonButton(title: SampText.stripColors(dialog.button1.isEmpty ? "OK" : dialog.button1).uppercased()) { respond(true) }
                }
            }
            .padding(18)
            .frame(maxWidth: 520)
            .background(RoundedRectangle(cornerRadius: 22).fill(Neon.glass))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Neon.edge, lineWidth: 1.5))
            .neonGlow(radius: 22)
            .padding(16)
        }
        .onAppear { text = ""; selected = 0 }
        .onChange(of: dialog.id) { _ in text = ""; selected = 0 }
    }

    private var message: some View {
        ScrollView {
            Text(SampText.colored(dialog.body.replacingOccurrences(of: "\t", with: "    "), base: Color(hex: 0xA9C4E4)))
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 300)
    }

    private var list: some View {
        VStack(spacing: 4) {
            if !header.isEmpty {
                HStack {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, h in
                        Text(SampText.colored(h, base: Neon.textDim)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(BenyekFont.condensed(14))
                .padding(.horizontal, 10)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                            Button {
                                if selected == i { respond(true) } else { selected = i }
                            } label: {
                                HStack {
                                    ForEach(Array(row.components(separatedBy: "\t").enumerated()), id: \.offset) { _, c in
                                        Text(SampText.colored(c, base: Neon.text)).frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.vertical, 8).padding(.horizontal, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(selected == i ? Neon.blue.opacity(0.45) : Neon.inner.opacity(0.6)))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected == i ? Neon.cyan : .clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
    }

    private func respond(_ ok: Bool) {
        let listItem = isList ? selected : -1
        let reply: String
        if isList, rows.indices.contains(selected) {
            reply = SampText.stripColors(rows[selected].components(separatedBy: "\t").first ?? "")
        } else {
            reply = text
        }
        session.respondDialog(button1: ok, listItem: listItem, text: reply)
    }
}
