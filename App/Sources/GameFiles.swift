import Foundation
import Compression

/// Mengambil file game satu per satu dari paket resmi SAMP CLRP (gta.zip, sama dengan yang diunduh
/// client Android) tanpa mengunduh seluruh paket: daftar isi ZIP dibaca dari ujung berkas, lalu tiap
/// file diambil dengan HTTP Range. File disimpan di HP dan hanya diunduh lagi kalau CRC-nya berubah.
actor GameFiles {
    static let shared = GameFiles()

    struct Entry: Codable {
        var method: Int
        var csize: Int64
        var usize: Int64
        var crc: UInt32
        var offset: Int64
    }

    enum Failure: LocalizedError {
        case noPackage, badResponse(Int), notZip, missing(String), tooBig, inflate, write, noSpace(Int64)
        var errorDescription: String? {
            switch self {
            case .noPackage: return "Alamat paket game tidak ditemukan di update.json"
            case .badResponse(let c): return "Server paket menjawab HTTP \(c)"
            case .notZip: return "Paket game tidak bisa dibaca"
            case .missing(let p): return "\(p) tidak ada di paket game"
            case .tooBig: return "File terlalu besar"
            case .inflate: return "File yang diunduh rusak. Ketuk coba lagi"
            case .write: return "File tidak bisa ditulis. Pastikan memori HP masih cukup, lalu coba lagi"
            case .noSpace(let n): return "Memori HP kurang. Perlu ruang kosong sekitar \(n / 1_048_576) MB"
            }
        }
    }

    private var entries: [String: Entry]?
    private var resolved: (url: URL, until: Date, total: Int64)?
    private var packageURL: URL?
    private var packageKey = ""

    private let fm = FileManager.default
    private var root: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("game", isDirectory: true)
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Isi file (huruf besar/kecil diabaikan), dari simpanan kalau CRC sama.
    func data(_ path: String) async throws -> Data {
        let list = try await directory()
        guard let hit = list.first(where: { $0.key.caseInsensitiveCompare(path) == .orderedSame }) else { throw Failure.missing(path) }
        let name = hit.key, e = hit.value
        guard e.usize <= 64 << 20 else { throw Failure.tooBig }
        let local = root.appendingPathComponent(name)
        var crcs = loadCrcs()
        if crcs[name] == e.crc, let d = try? Data(contentsOf: local), d.count == Int(e.usize) { return d }

        // header lokal 30 byte + nama + extra, lalu data terkompresi
        let head = try await range(e.offset, 30)
        guard head.count >= 30, head.u32(0) == 0x04034b50 else { throw Failure.notZip }
        let start = e.offset + 30 + Int64(head.u16(26)) + Int64(head.u16(28))
        let comp = try await range(start, e.csize)
        let out: Data
        switch e.method {
        case 0: out = comp
        case 8: out = try Self.inflate(comp, size: Int(e.usize))
        default: throw Failure.notZip
        }
        guard CRC32.of(out) == e.crc else { throw Failure.inflate }
        try fm.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try out.write(to: local, options: .atomic)
        crcs[name] = e.crc
        saveCrcs(crcs)
        return out
    }

    // MARK: file besar (dunia 3D)

    /// Tempat file disimpan di HP (dipakai juga oleh data()).
    nonisolated func localURL(_ path: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("game", isDirectory: true).appendingPathComponent(path)
    }

    /// Nama persis di paket (huruf besar/kecil bisa beda dengan yang diminta).
    func entryName(_ path: String) async throws -> String {
        let list = try await directory()
        guard let hit = list.keys.first(where: { $0.caseInsensitiveCompare(path) == .orderedSame }) else { throw Failure.missing(path) }
        return hit
    }

    /// Ukuran unduhan (terkompresi) dan ukuran di HP untuk file yang belum ada atau sudah berubah.
    /// `partial` = bagian unduhan yang sudah tersimpan dari unduhan yang terputus.
    func pending(_ paths: [String]) async throws -> (download: Int64, disk: Int64, partial: Int64) {
        let list = try await directory()
        let crcs = loadCrcs()
        var dl: Int64 = 0, disk: Int64 = 0, partial: Int64 = 0
        for p in paths {
            guard let hit = list.first(where: { $0.key.caseInsensitiveCompare(p) == .orderedSame }) else { continue }
            if crcs[hit.key] == hit.value.crc, fileSize(localURL(hit.key)) == hit.value.usize { continue }
            dl += hit.value.csize
            disk += hit.value.usize
            partial += min(hit.value.csize, max(0, fileSize(partURL(hit.key, hit.value))))
        }
        return (dl, disk, partial)
    }

    /// File sudah ada di HP (dicek dari CRC yang tersimpan dan ukurannya, tanpa internet).
    nonisolated func installedLocally(_ path: String) -> URL? {
        let base = localURL("")
        guard let d = try? Data(contentsOf: base.appendingPathComponent(".crc.json")),
              let crcs = try? JSONDecoder().decode([String: UInt32].self, from: d) else { return nil }
        guard let name = crcs.keys.first(where: { $0.caseInsensitiveCompare(path) == .orderedSame }) else { return nil }
        let u = localURL(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Unduh satu file besar dari paket. Data terkompresi disimpan dulu di berkas `.zpart-<crc>` potongan
    /// demi potongan, jadi unduhan yang putus (sinyal hilang, app ditutup, HP terkunci) dilanjutkan dari
    /// situ, bukan dari nol. `progress` menerima byte terkompresi yang sudah masuk.
    func install(_ path: String, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let list = try await directory()
        guard let hit = list.first(where: { $0.key.caseInsensitiveCompare(path) == .orderedSame }) else { throw Failure.missing(path) }
        let name = hit.key, e = hit.value
        let local = localURL(name)
        var crcs = loadCrcs()
        if crcs[name] == e.crc, fileSize(local) == e.usize { progress(e.csize); return local }

        try fm.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        jauhkanDariCadangan()
        let packed = partURL(name, e)
        buangPotonganLama(name, kecuali: packed)
        var have = max(0, fileSize(packed))
        if have > e.csize { try? fm.removeItem(at: packed); have = 0 }

        if have < e.csize {
            let head = try await range(e.offset, 30)
            guard head.count >= 30, head.u32(0) == 0x04034b50 else { throw Failure.notZip }
            let start = e.offset + 30 + Int64(head.u16(26)) + Int64(head.u16(28))
            if !fm.fileExists(atPath: packed.path) { fm.createFile(atPath: packed.path, contents: nil) }
            guard let h = FileHandle(forWritingAtPath: packed.path) else { throw Failure.write }
            defer { try? h.close() }
            _ = try h.seekToEnd()
            progress(have)
            var gagal = 0
            while have < e.csize {
                try Task.checkCancellation()
                // tiga potongan sekaligus, ditulis berurutan
                var potong: [(from: Int64, len: Int64)] = []
                var p = have
                while p < e.csize, potong.count < 3 {
                    let n = min(Self.potongan, e.csize - p)
                    potong.append((start + p, n))
                    p += n
                }
                let batch = potong
                let sudah = have
                let data: [Int: Data]
                do {
                    data = try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                        for (i, r) in batch.enumerated() {
                            group.addTask { (i, try await self.range(r.from, r.len)) }
                        }
                        var out: [Int: Data] = [:]
                        var masuk: Int64 = 0
                        for try await (i, d) in group {
                            out[i] = d
                            masuk += Int64(d.count)
                            progress(sudah + masuk)
                        }
                        return out
                    }
                } catch {
                    if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
                    gagal += 1
                    if gagal > 8 { throw error }
                    resolved = nil
                    progress(have)
                    try await Task.sleep(nanoseconds: UInt64(min(10, gagal * 2)) * 1_000_000_000)
                    continue
                }
                gagal = 0
                for i in batch.indices {
                    guard let d = data[i] else { throw Failure.inflate }
                    do { try h.write(contentsOf: d) } catch { throw Failure.write }
                    have += Int64(d.count)
                }
                progress(have)
            }
        }
        progress(e.csize)

        // buka (inflate) dari berkas potongan ke file jadi, lalu cocokkan CRC
        let tmp = local.appendingPathExtension("part")
        try? fm.removeItem(at: tmp)
        do {
            try await Task.detached(priority: .userInitiated) {
                try Self.bongkar(packed, ke: tmp, raw: e.method == 0, ukuran: e.usize, crc: e.crc)
            }.value
        } catch {
            try? fm.removeItem(at: tmp)
            // isi potongan rusak: jangan dipakai lagi. Kalau gagal menulis (memori penuh) potongan tetap disimpan.
            if case Failure.inflate = error { try? fm.removeItem(at: packed) }
            throw error
        }
        try? fm.removeItem(at: local)
        try fm.moveItem(at: tmp, to: local)
        try? fm.removeItem(at: packed)
        crcs = loadCrcs()
        crcs[name] = e.crc
        saveCrcs(crcs)
        return local
    }

    private static let potongan: Int64 = 3 << 20

    private func partURL(_ name: String, _ e: Entry) -> URL {
        localURL(name).appendingPathExtension("zpart-" + String(e.crc, radix: 16))
    }

    /// Potongan dari versi file yang sudah diganti di paket tidak berguna lagi.
    private func buangPotonganLama(_ name: String, kecuali: URL? = nil) {
        let local = localURL(name)
        let folder = local.deletingLastPathComponent()
        let awalan = local.lastPathComponent + ".zpart-"
        for n in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where n.hasPrefix(awalan) && n != kecuali?.lastPathComponent {
            try? fm.removeItem(at: folder.appendingPathComponent(n))
        }
    }

    /// File game bisa diunduh ulang, jadi tidak perlu ikut cadangan iCloud.
    private func jauhkanDariCadangan() {
        var u = root
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }

    private static func bongkar(_ dari: URL, ke: URL, raw: Bool, ukuran: Int64, crc harus: UInt32) throws {
        FileManager.default.createFile(atPath: ke.path, contents: nil)
        guard let masuk = FileHandle(forReadingAtPath: dari.path), let keluar = FileHandle(forWritingAtPath: ke.path) else { throw Failure.write }
        defer { try? masuk.close(); try? keluar.close() }
        let inflater = try StreamInflater(raw: raw)
        var crc: UInt32 = 0xFFFFFFFF
        var written: Int64 = 0
        func sink(_ b: UnsafeRawBufferPointer) throws {
            crc = CRC32.update(crc, b)
            written += Int64(b.count)
            do { try keluar.write(contentsOf: Data(b)) } catch { throw Failure.write }
        }
        var habis = false
        while !habis {
            try autoreleasepool {
                let d = try masuk.read(upToCount: 1 << 20) ?? Data()
                habis = d.isEmpty
                try d.withUnsafeBytes { try inflater.feed($0, final: habis, sink: sink) }
            }
        }
        guard written == ukuran, crc ^ 0xFFFFFFFF == harus else { throw Failure.inflate }
    }

    /// Ruang kosong di HP (byte), nil kalau tidak bisa dibaca.
    nonisolated func freeSpace() -> Int64? {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    /// Hapus file yang diunduh (untuk tombol HAPUS di pengaturan).
    func remove(_ paths: [String]) {
        var crcs = loadCrcs()
        for p in paths {
            buangPotonganLama(entries?.keys.first(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) ?? p)
            for k in crcs.keys where k.caseInsensitiveCompare(p) == .orderedSame {
                try? fm.removeItem(at: localURL(k))
                crcs[k] = nil
            }
        }
        saveCrcs(crcs)
    }

    private func fileSize(_ u: URL) -> Int64 {
        ((try? fm.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? -1
    }

    // MARK: daftar isi ZIP

    private func directory() async throws -> [String: Entry] {
        if let entries { return entries }
        try await loadPackageInfo()
        let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("gta-zip-\(packageKey).json")
        if let d = try? Data(contentsOf: cache), let v = try? JSONDecoder().decode([String: Entry].self, from: d), !v.isEmpty {
            entries = v
            return v
        }
        let total = try await resolve().total
        let tailLen = min(total, 65_558)
        let tail = try await range(total - tailLen, tailLen)
        guard let eocd = tail.lastIndex(of: [0x50, 0x4b, 0x05, 0x06]) else { throw Failure.notZip }
        let count = Int(tail.u16(eocd + 10))
        let cdSize = Int64(tail.u32(eocd + 12))
        let cdOff = Int64(tail.u32(eocd + 16))
        guard cdSize > 0, cdSize < 16 << 20, cdOff + cdSize <= total else { throw Failure.notZip }
        let cd = cdOff >= total - tailLen ? tail.subdata(in: Int(cdOff - (total - tailLen))..<Int(cdOff - (total - tailLen) + cdSize))
                                          : try await range(cdOff, cdSize)
        var out: [String: Entry] = [:]
        var p = 0
        for _ in 0..<count {
            guard p + 46 <= cd.count, cd.u32(p) == 0x02014b50 else { break }
            let nl = Int(cd.u16(p + 28)), el = Int(cd.u16(p + 30)), cl = Int(cd.u16(p + 32))
            guard p + 46 + nl <= cd.count else { break }
            let name = String(decoding: cd.subdata(in: p + 46..<p + 46 + nl), as: UTF8.self)
            if !name.hasSuffix("/"), !name.contains("..") {
                out[name] = Entry(method: Int(cd.u16(p + 10)), csize: Int64(cd.u32(p + 20)), usize: Int64(cd.u32(p + 24)),
                                  crc: cd.u32(p + 16), offset: Int64(cd.u32(p + 42)))
            }
            p += 46 + nl + el + cl
        }
        guard !out.isEmpty else { throw Failure.notZip }
        if let d = try? JSONEncoder().encode(out) { try? d.write(to: cache, options: .atomic) }
        entries = out
        return out
    }

    private func loadPackageInfo() async throws {
        if packageURL != nil { return }
        var req = URLRequest(url: AppInfo.updateManifestURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        let (d, _) = try await URLSession.shared.data(for: req)
        guard let root = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let files = root["files"] as? [String: Any],
              let s = files["url"] as? String, let u = URL(string: s), u.scheme == "https" else { throw Failure.noPackage }
        packageURL = u
        let sha = (files["sha256"] as? String ?? "").prefix(16)
        packageKey = sha.isEmpty ? String(abs(s.hashValue)) : String(sha)
    }

    /// Alamat akhir (setelah redirect GitHub) dan ukuran total, dipakai ulang 20 menit.
    private func resolve() async throws -> (url: URL, until: Date, total: Int64) {
        if let r = resolved, r.until > Date() { return r }
        try await loadPackageInfo()
        guard let u = packageURL else { throw Failure.noPackage }
        var req = URLRequest(url: u)
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        req.timeoutInterval = 20
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let h = resp as? HTTPURLResponse else { throw Failure.badResponse(0) }
        guard h.statusCode == 206 else { throw Failure.badResponse(h.statusCode) }
        let cr = h.value(forHTTPHeaderField: "Content-Range") ?? ""
        guard let slash = cr.lastIndex(of: "/"), let total = Int64(cr[cr.index(after: slash)...]) else { throw Failure.notZip }
        let r = (url: h.url ?? u, until: Date().addingTimeInterval(20 * 60), total: total)
        resolved = r
        return r
    }

    private func range(_ start: Int64, _ length: Int64) async throws -> Data {
        guard length > 0 else { return Data() }
        for attempt in 0..<2 {
            let r = try await resolve()
            var req = URLRequest(url: r.url)
            req.setValue("bytes=\(start)-\(start + length - 1)", forHTTPHeaderField: "Range")
            req.timeoutInterval = 60
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 206, d.count == Int(length) { return d }
            if attempt == 0 && (code == 403 || code == 404) { resolved = nil; continue }  // alamat bertanda tangan kedaluwarsa
            throw Failure.badResponse(code)
        }
        throw Failure.badResponse(0)
    }

    static func inflate(_ src: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        guard !src.isEmpty else { throw Failure.inflate }
        var out = Data(count: size)
        let n = out.withUnsafeMutableBytes { dst in
            src.withUnsafeBytes { s in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                          s.bindMemory(to: UInt8.self).baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw Failure.inflate }
        return out
    }

    private var crcFile: URL { root.appendingPathComponent(".crc.json") }
    private func loadCrcs() -> [String: UInt32] {
        (try? JSONDecoder().decode([String: UInt32].self, from: Data(contentsOf: crcFile))) ?? [:]
    }
    private func saveCrcs(_ v: [String: UInt32]) {
        if let d = try? JSONEncoder().encode(v) { try? d.write(to: crcFile, options: .atomic) }
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func of(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        d.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            for x in b { c = table[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFFFFFF
    }
    static func of(_ s: String) -> UInt32 { of(Data(s.utf8)) }
    /// Lanjutkan CRC berjalan (mulai dari 0xFFFFFFFF, hasil akhir di-XOR 0xFFFFFFFF).
    static func update(_ start: UInt32, _ b: UnsafeRawBufferPointer) -> UInt32 {
        var c = start
        for x in b { c = table[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) }
        return c
    }
}

/// Inflate (deflate mentah, seperti di ZIP) sedikit demi sedikit, supaya file ratusan MB tidak perlu
/// ditampung utuh di memori.
final class StreamInflater {
    private let raw: Bool
    private let stream: UnsafeMutablePointer<compression_stream>
    private let outBuf: UnsafeMutablePointer<UInt8>
    private let cap = 1 << 18
    private var done = false

    init(raw: Bool) throws {
        self.raw = raw
        stream = .allocate(capacity: 1)
        outBuf = .allocate(capacity: 1 << 18)
        if !raw {
            guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                throw GameFiles.Failure.inflate
            }
        }
    }

    deinit {
        if !raw { compression_stream_destroy(stream) }
        stream.deallocate()
        outBuf.deallocate()
    }

    func feed(_ input: UnsafeRawBufferPointer, final: Bool, sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        if raw {
            if input.count > 0 { try sink(input) }
            return
        }
        if done { return }
        let base = input.bindMemory(to: UInt8.self).baseAddress
        stream.pointee.src_ptr = UnsafePointer(base ?? UnsafePointer(outBuf))
        stream.pointee.src_size = input.count
        while true {
            stream.pointee.dst_ptr = outBuf
            stream.pointee.dst_size = cap
            let st = compression_stream_process(stream, final ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            let produced = cap - stream.pointee.dst_size
            if produced > 0 { try sink(UnsafeRawBufferPointer(start: outBuf, count: produced)) }
            if st == COMPRESSION_STATUS_ERROR { throw GameFiles.Failure.inflate }
            if st == COMPRESSION_STATUS_END { done = true; return }
            if stream.pointee.src_size == 0 && produced < cap && !final { return }
            if final && produced == 0 && stream.pointee.src_size == 0 { return }
        }
    }
}

extension Data {
    func u16(_ o: Int) -> UInt16 { UInt16(self[startIndex + o]) | UInt16(self[startIndex + o + 1]) << 8 }
    func u32(_ o: Int) -> UInt32 { UInt32(u16(o)) | UInt32(u16(o + 2)) << 16 }
    func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }
    /// Posisi terakhir urutan byte (relatif ke awal Data).
    func lastIndex(of pattern: [UInt8]) -> Int? {
        guard count >= pattern.count else { return nil }
        var i = count - pattern.count
        while i >= 0 {
            var ok = true
            for (k, b) in pattern.enumerated() where self[startIndex + i + k] != b { ok = false; break }
            if ok { return i }
            i -= 1
        }
        return nil
    }
}
