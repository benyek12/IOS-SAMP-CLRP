import SwiftUI

/// Lapisan peta yang sama untuk peta penuh dan radar: gambar kota, gang zone, ikon server,
/// pemain lain, checkpoint, tanda, dan panah pemain sendiri.
struct MapLayers: View {
    @ObservedObject var live: MapLive
    @ObservedObject var assets: MapAssets
    /// titik peta (0..1) yang ada di tengah tampilan
    var center: CGPoint
    /// lebar seluruh peta dalam poin layar
    var mapSize: CGFloat
    var compact = false
    @State private var blink = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Neon.night
                if let img = assets.image {
                    Image(uiImage: img).resizable().interpolation(.medium)
                        .frame(width: mapSize, height: mapSize)
                        .position(at(CGPoint(x: 0.5, y: 0.5), size))
                        .saturation(0.85)
                }
                Canvas { ctx, sz in
                    for z in live.zones.values {
                        let a = at(MapAssets.unit(z.x0, z.y1), sz), b = at(MapAssets.unit(z.x1, z.y0), sz)
                        let r = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
                        let c = (blink ? z.flash : nil) ?? z.color
                        ctx.fill(Path(r), with: .color(Color(rgba: c)))
                    }
                    if let r = live.race, let n = r.next {
                        var p = Path()
                        p.move(to: at(MapAssets.unit(r.at.x, r.at.y), sz))
                        p.addLine(to: at(MapAssets.unit(n.x, n.y), sz))
                        ctx.stroke(p, with: .color(Neon.red.opacity(0.7)), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    }
                    if let me = live.me, let t = live.target {
                        var p = Path()
                        p.move(to: at(MapAssets.unit(me.x, me.y), sz))
                        p.addLine(to: at(MapAssets.unit(t.x, t.y), sz))
                        ctx.stroke(p, with: .color(Neon.magenta.opacity(0.85)), style: StrokeStyle(lineWidth: compact ? 2 : 2.5, dash: [6, 5]))
                    }
                }
                ForEach(Array(live.icons.keys), id: \.self) { k in
                    if let ic = live.icons[k] {
                        let info = RadarIcon.info(ic.type)
                        Image(systemName: info.symbol)
                            .font(.system(size: compact ? 8 : 11, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: compact ? 14 : 20, height: compact ? 14 : 20)
                            .background(Circle().fill(iconColor(ic, info.color)))
                            .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1))
                            .position(at(MapAssets.unit(ic.x, ic.y), size))
                    }
                }
                if live.markersMode != 0 {
                    ForEach(Array(live.players.keys), id: \.self) { k in
                        if let p = live.players[k] {
                            Circle().fill(Color(rgba: p.color | 0xFF))
                                .frame(width: compact ? 6 : 9, height: compact ? 6 : 9)
                                .overlay(Circle().stroke(Color.black, lineWidth: 1))
                                .position(at(MapAssets.unit(p.x, p.y), size))
                        }
                    }
                }
                if let c = live.checkpoint { marker(c, Neon.red, "flag.fill", size) }
                if let r = live.race { marker(r.at, Neon.red, r.finish ? "flag.checkered" : "flag.fill", size) }
                if let w = live.waypoint { marker(w, Neon.magenta, "mappin", size) }
                if let me = live.me {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: compact ? 14 : 18, weight: .black))
                        .foregroundColor(.white)
                        .shadow(color: Neon.cyan, radius: 4)
                        .rotationEffect(.degrees(Double(-me.angle)))
                        .position(at(MapAssets.unit(me.x, me.y), size))
                }
            }
            .clipped()
        }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            if live.zones.values.contains(where: { $0.flash != nil }) { blink.toggle() }
        }
    }

    private func marker(_ p: MapLive.Point, _ color: Color, _ symbol: String, _ size: CGSize) -> some View {
        Image(systemName: symbol)
            .font(.system(size: compact ? 9 : 12, weight: .bold))
            .foregroundColor(.white)
            .frame(width: compact ? 16 : 22, height: compact ? 16 : 22)
            .background(Circle().fill(color))
            .overlay(Circle().stroke(Color.white, lineWidth: 1.2))
            .shadow(color: color, radius: 5)
            .position(at(MapAssets.unit(p.x, p.y), size))
    }

    private func iconColor(_ ic: MapLive.Icon, _ fallback: Color) -> Color {
        // warna server dipakai hanya untuk ikon titik biasa (tipe 0/1/56), sama seperti GTA
        if [0, 1, 56].contains(ic.type), ic.color & 0xFF != 0 { return Color(rgba: ic.color) }
        return fallback
    }

    func at(_ u: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + (u.x - center.x) * mapSize, y: size.height / 2 + (u.y - center.y) * mapSize)
    }
}

/// Radar bulat di layar game (ketuk = buka peta penuh).
struct RadarView: View {
    @ObservedObject var live: MapLive
    @ObservedObject var assets = MapAssets.shared
    var diameter: CGFloat = 128
    /// jari-jari radar dalam satuan dunia GTA
    var range: CGFloat = 320

    var body: some View {
        let center = live.me.map { MapAssets.unit($0.x, $0.y) } ?? CGPoint(x: 0.5, y: 0.5)
        let mapSize = (diameter / 2) / (range / 6000)
        ZStack {
            MapLayers(live: live, assets: assets, center: center, mapSize: mapSize, compact: true)
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
            if live.interior != 0 {
                Circle().fill(Neon.night.opacity(0.8))
                Text("DI DALAM\nRUANGAN").font(BenyekFont.condensed(13)).multilineTextAlignment(.center).foregroundColor(Neon.textDim)
            } else if assets.image == nil {
                Circle().fill(Neon.night.opacity(0.6))
                if case .failed = assets.state {
                    Image(systemName: "map").foregroundColor(Neon.textDim)
                } else {
                    ProgressView().tint(Neon.cyan)
                }
            }
            if let me = live.me, let t = live.target, live.interior == 0 {
                edgeArrow(me: me, t: t)
            }
            Text("N").font(BenyekFont.condensed(12)).foregroundColor(.white)
                .frame(width: 18, height: 18).background(Circle().fill(Neon.red))
                .offset(y: -diameter / 2)
        }
        .frame(width: diameter, height: diameter)
        .overlay(Circle().stroke(Neon.edge, lineWidth: 2))
        .neonGlow(radius: diameter / 2, strength: 0.6)
        .onAppear { assets.load() }
    }

    /// Panah di tepi radar kalau tujuan di luar jangkauan.
    @ViewBuilder private func edgeArrow(me: MapLive.Me, t: MapLive.Point) -> some View {
        let dx: CGFloat = CGFloat(t.x) - CGFloat(me.x)
        let dy: CGFloat = CGFloat(t.y) - CGFloat(me.y)
        let dist: CGFloat = hypot(dx, dy)
        if dist > range * 0.9 {
            let ang: CGFloat = atan2(-dy, dx)  // layar: y ke bawah
            let r: CGFloat = diameter / 2 - 9
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: 12)).foregroundColor(Neon.magenta)
                .shadow(color: Neon.magenta, radius: 4)
                .rotationEffect(.radians(Double(ang)))
                .offset(x: cos(ang) * r, y: sin(ang) * r)
        }
    }
}

/// Peta penuh (menu jeda → PETA, atau ketuk radar).
struct FullMapView: View {
    @ObservedObject var live: MapLive
    var onClickMap: (Float, Float) -> Void
    @ObservedObject private var assets = MapAssets.shared
    @Environment(\.dismiss) private var dismiss
    @State private var center = CGPoint(x: 0.5, y: 0.5)
    @State private var zoom: CGFloat = 1
    @State private var dragStart: CGPoint?
    @State private var zoomStart: CGFloat?
    @State private var centered = false

    var body: some View {
        ZStack {
            Neon.night.ignoresSafeArea()
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let mapSize = side * zoom
                MapLayers(live: live, assets: assets, center: center, mapSize: mapSize)
                    .contentShape(Rectangle())
                    .gesture(drag(mapSize: mapSize, size: geo.size).simultaneously(with: pinch))
                    .onAppear {
                        if !centered, let me = live.me { center = MapAssets.unit(me.x, me.y); zoom = 2.5; centered = true }
                    }
            }
            .ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Spacer()
                status
                footer
            }
        }
        .onAppear { assets.load() }
        .statusBarHidden(true)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    .frame(width: 40, height: 40).background(Circle().fill(Neon.buttonFill))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("PETA").font(BenyekFont.condensedItalic(24)).foregroundColor(Neon.text)
                Text(here).font(.system(size: 12)).foregroundColor(Neon.textDim).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(LinearGradient(colors: [Neon.night.opacity(0.95), Neon.night.opacity(0)], startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder private var status: some View {
        switch assets.state {
        case .loading(let t):
            HStack(spacing: 8) { ProgressView().tint(Neon.cyan); Text(t) }
                .font(.system(size: 13)).foregroundColor(Neon.text)
                .padding(12).background(Capsule().fill(Neon.glass))
        case .failed(let err):
            VStack(spacing: 8) {
                Text("Peta belum bisa dimuat: \(err)").font(.system(size: 13)).foregroundColor(Neon.text).multilineTextAlignment(.center)
                NeonOutlineButton(title: "COBA LAGI", systemImage: "arrow.clockwise") { assets.retry() }.frame(maxWidth: 220)
            }
            .padding(14).background(RoundedRectangle(cornerRadius: 16).fill(Neon.glass)).padding(.horizontal, 24)
        default:
            EmptyView()
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let t = live.target, let me = live.me {
                Text(targetLine(t, from: me))
                    .font(BenyekFont.condensed(15)).foregroundColor(Neon.text).lineLimit(1)
            } else {
                Text("Ketuk peta untuk memberi tanda tujuan").font(.system(size: 12)).foregroundColor(Neon.textDim)
            }
            HStack(spacing: 10) {
                NeonOutlineButton(title: "POSISIKU", systemImage: "location.fill") {
                    if let me = live.me { withAnimation { center = MapAssets.unit(me.x, me.y); zoom = max(zoom, 2.5) } }
                }
                NeonOutlineButton(title: "SELURUH KOTA", systemImage: "map") {
                    withAnimation { center = CGPoint(x: 0.5, y: 0.5); zoom = 1 }
                }
                if live.waypoint != nil {
                    NeonOutlineButton(title: "HAPUS TANDA", systemImage: "xmark") { live.waypoint = nil }
                }
            }
        }
        .padding(14)
        .background(LinearGradient(colors: [Neon.night.opacity(0), Neon.night.opacity(0.95)], startPoint: .top, endPoint: .bottom))
    }

    private func targetLine(_ t: MapLive.Point, from me: MapLive.Me) -> String {
        let dx: Double = Double(t.x) - Double(me.x)
        let dy: Double = Double(t.y) - Double(me.y)
        let d: Int = Int(hypot(dx, dy))
        let place: String = assets.placeName(x: t.x, y: t.y)
        return "\(targetName) · \(d) m · \(place)"
    }

    private var targetName: String {
        if live.race != nil { return "Checkpoint balapan" }
        if live.checkpoint != nil { return "Checkpoint" }
        return "Tanda"
    }

    private var here: String {
        if live.interior != 0 { return "Kamu di dalam ruangan" }
        guard let me = live.me else { return "Posisi belum diketahui" }
        return "Kamu di " + assets.placeName(x: me.x, y: me.y)
    }

    private func drag(mapSize: CGFloat, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if dragStart == nil { dragStart = center }
                guard let s = dragStart else { return }
                center = clamp(CGPoint(x: s.x - v.translation.width / mapSize, y: s.y - v.translation.height / mapSize))
            }
            .onEnded { v in
                defer { dragStart = nil }
                guard abs(v.translation.width) < 6, abs(v.translation.height) < 6, let s = dragStart else { return }
                center = s
                let u = CGPoint(x: s.x + (v.location.x - size.width / 2) / mapSize, y: s.y + (v.location.y - size.height / 2) / mapSize)
                guard (0...1).contains(u.x), (0...1).contains(u.y) else { return }
                let (wx, wy) = MapAssets.worldOf(u)
                live.waypoint = MapLive.Point(x: wx, y: wy)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onClickMap(wx, wy)
            }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { m in
                if zoomStart == nil { zoomStart = zoom }
                zoom = min(10, max(1, (zoomStart ?? 1) * m))
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(1, max(0, p.x)), y: min(1, max(0, p.y)))
    }
}
