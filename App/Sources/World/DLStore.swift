import Foundation

/// Berkas model custom 0.3.DL (dff/txd) yang dikirim server, disimpan di HP dengan nama crc-nya,
/// jadi server lain yang memakai berkas sama tidak perlu mengunduh lagi.
final class DLStore {
    static let shared = DLStore()

    let dir: URL
    private let lock = NSLock()
    private var active: Set<UInt64> = []
    private var queue: [(crc: UInt32, kind: Int, url: URL)] = []
    private let maxParallel = 3
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 600
        c.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: c)
    }()

    /// Dipanggil di thread utama setiap kali satu berkas selesai (berhasil atau gagal).
    var onProgress: ((_ done: Int, _ failed: Int) -> Void)?
    private(set) var done = 0
    private(set) var failed = 0

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("samp-dl", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // berkas yang sudah ada didaftarkan ke kode jaringan
        if let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            for n in names {
                guard n.count >= 12, let kind = Int(String(n.prefix(1))) else { continue }
                let hex = n.dropFirst(2).prefix(8)
                if let crc = UInt32(hex, radix: 16) { SampBridge.dlMarkHave(crc, kind: kind) }
            }
        }
    }

    static func fileName(_ crc: UInt32, kind: Int) -> String {
        String(format: "%d_%08X.%@", kind, crc, kind == 1 ? "dff" : "txd")
    }

    func file(_ crc: UInt32, kind: Int) -> URL { dir.appendingPathComponent(Self.fileName(crc, kind: kind)) }

    func data(_ crc: UInt32, kind: Int) -> Data? {
        guard crc != 0 else { return nil }
        return try? Data(contentsOf: file(crc, kind: kind), options: .mappedIfSafe)
    }

    func resetCounters() {
        lock.lock(); done = 0; failed = 0; lock.unlock()
    }

    /// Alamat unduh dari server (DlFileUrl).
    func enqueue(crc: UInt32, kind: Int, url: String) {
        guard kind == 1 || kind == 2, let u = URL(string: url), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return }
        if FileManager.default.fileExists(atPath: file(crc, kind: kind).path) {
            SampBridge.dlMarkHave(crc, kind: kind)
            return
        }
        let key = UInt64(kind) << 32 | UInt64(crc)
        lock.lock()
        if active.contains(key) || queue.contains(where: { $0.crc == crc && $0.kind == kind }) { lock.unlock(); return }
        queue.append((crc, kind, u))
        lock.unlock()
        pump()
    }

    private func pump() {
        lock.lock()
        while active.count < maxParallel, !queue.isEmpty {
            let job = queue.removeFirst()
            active.insert(UInt64(job.kind) << 32 | UInt64(job.crc))
            start(job)
        }
        lock.unlock()
    }

    private func start(_ job: (crc: UInt32, kind: Int, url: URL)) {
        var req = URLRequest(url: job.url)
        req.setValue("SAMP CLRP iOS", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req) { [weak self] tmp, resp, _ in
            guard let self else { return }
            var ok = false
            if let tmp, let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let attrs = try? FileManager.default.attributesOfItem(atPath: tmp.path),
               let size = attrs[.size] as? Int, size > 12, size < 64 * 1024 * 1024 {
                let dest = self.file(job.crc, kind: job.kind)
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.moveItem(at: tmp, to: dest)) != nil {
                    // isi harus berkas RenderWare (clump 0x10 untuk dff, kamus tekstur 0x16 untuk txd)
                    if let h = try? FileHandle(forReadingFrom: dest), let head = try? h.read(upToCount: 4), head.count == 4 {
                        try? h.close()
                        let t = UInt32(head[0]) | UInt32(head[1]) << 8 | UInt32(head[2]) << 16 | UInt32(head[3]) << 24
                        ok = job.kind == 1 ? (t == 0x10) : (t == 0x16)
                    }
                    if !ok { try? FileManager.default.removeItem(at: dest) }
                }
            }
            if ok { SampBridge.dlMarkHave(job.crc, kind: job.kind) }
            self.lock.lock()
            self.active.remove(UInt64(job.kind) << 32 | UInt64(job.crc))
            if ok { self.done += 1 } else { self.failed += 1 }
            let d = self.done, f = self.failed
            self.lock.unlock()
            DispatchQueue.main.async { self.onProgress?(d, f) }
            self.pump()
        }
        task.resume()
    }

    /// Ukuran semua berkas model custom di HP (byte).
    func usedBytes() -> Int64 {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return 0 }
        var t: Int64 = 0
        for n in names {
            if let a = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(n).path), let s = a[.size] as? Int64 { t += s }
            else if let a = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(n).path), let s = a[.size] as? Int { t += Int64(s) }
        }
        return t
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
}
