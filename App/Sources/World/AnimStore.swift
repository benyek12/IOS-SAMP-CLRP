import Foundation

/// Pustaka animasi tambahan dari anim/anim.img (DANCING, SMOKING, dll) untuk ApplyAnimation.
/// Diunduh sekali saat pertama dibutuhkan (sekitar 11 MB), pustaka dibuka satu per satu.
final class AnimStore {
    static let shared = AnimStore()
    private let lock = NSLock()
    private var img: Data?
    private var dir: [String: (Int, Int)] = [:]
    private var libs: [String: AnimLibrary] = [:]
    private var loading = false
    private var failed = false

    /// nil kalau belum siap (unduhan dimulai sekali) atau pustakanya tidak ada.
    func library(_ name: String) -> AnimLibrary? {
        let key = name.lowercased()
        lock.lock()
        defer { lock.unlock() }
        if let l = libs[key] { return l }
        guard let img else {
            startLoad()
            return nil
        }
        guard let e = dir[key + ".ifp"] else { return nil }
        let o = e.0, n = e.1
        guard o >= 0, n > 0, o + n <= img.count, let l = AnimLibrary(img.subdata(in: o..<(o + n))) else { return nil }
        libs[key] = l
        return l
    }

    private func startLoad() {
        guard !loading, !failed else { return }
        loading = true
        Task.detached(priority: .utility) { [weak self] in
            let d = try? await GameFiles.shared.data("anim/anim.img")
            self?.finish(d)
        }
    }

    private func finish(_ d: Data?) {
        var table: [String: (Int, Int)] = [:]
        var ok = false
        if let d, d.count > 8, d.prefix(4) == Data("VER2".utf8) {
            let r = ByteReader(d: d)
            let n = Int(r.u32(4))
            for i in 0..<min(n, 4000) {
                let b = 8 + i * 32
                guard b + 32 <= d.count else { break }
                let off = Int(r.u32(b)) * 2048
                let size = Int(r.u16(b + 4)) * 2048
                var name = ""
                for k in 0..<24 {
                    let c = r.u8(b + 8 + k)
                    if c == 0 { break }
                    name.append(Character(UnicodeScalar(c)))
                }
                table[name.lowercased()] = (off, size)
            }
            ok = !table.isEmpty
        }
        lock.lock()
        if ok { img = d; dir = table } else { failed = true }
        loading = false
        lock.unlock()
    }
}
