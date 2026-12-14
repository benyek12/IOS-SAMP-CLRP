import CryptoKit
import Foundation

/// Unduh berkas dari manifest dan hanya ambil yang berubah (dibandingkan lewat sha256).
/// Format manifest sama dengan content.json Android:
/// { "packs": [ { "id": "...", "files": [ { "path": "a/b.txd", "url": "https://...", "size": 123, "sha256": "..." } ] } ] }
struct ContentFile: Hashable {
    var path: String
    var url: URL
    var size: Int64
    var sha256: String
}

@MainActor
final class ContentSync: ObservableObject {
    enum State: Equatable { case idle, checking, downloading, done, failed(String) }

    @Published var state: State = .idle
    @Published var total = 0
    @Published var changed = 0
    @Published var done = 0
    @Published var bytesDone: Int64 = 0
    @Published var bytesTotal: Int64 = 0

    let root: URL
    private let manifestURL: URL
    private var task: Task<Void, Never>?

    init(manifestURL: URL = AppInfo.iosContentURL, folder: String = "content") {
        self.manifestURL = manifestURL
        root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(folder, isDirectory: true)
    }

    private var cacheURL: URL { root.appendingPathComponent(".hashes.json") }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            await self?.run()
            self?.task = nil
        }
    }

    func cancel() { task?.cancel(); task = nil; state = .idle }

    private func run() async {
        state = .checking
        done = 0; changed = 0; bytesDone = 0; bytesTotal = 0
        do {
            var req = URLRequest(url: manifestURL)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 15
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let h = resp as? HTTPURLResponse, h.statusCode == 404 {
                state = .failed("Belum ada paket berkas untuk iOS di server.")
                return
            }
            let files = try Self.parse(data, base: manifestURL)
            total = files.count
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var known = loadHashes()
            let todo = files.filter { f in
                let dst = root.appendingPathComponent(f.path)
                return known[f.path] != f.sha256.lowercased() || !FileManager.default.fileExists(atPath: dst.path)
            }
            changed = todo.count
            bytesTotal = todo.reduce(0) { $0 + $1.size }
            state = todo.isEmpty ? .done : .downloading
            for f in todo {
                try Task.checkCancellation()
                try await download(f)
                known[f.path] = f.sha256.lowercased()
                saveHashes(known)
                done += 1
            }
            state = .done
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func download(_ f: ContentFile) async throws {
        let (tmp, resp) = try await URLSession.shared.download(from: f.url)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
        let hash = try Self.sha256(of: tmp)
        guard hash == f.sha256.lowercased() else {
            try? FileManager.default.removeItem(at: tmp)
            throw NSError(domain: "ContentSync", code: 1, userInfo: [NSLocalizedDescriptionKey: "Berkas \(f.path) rusak saat diunduh."])
        }
        let dst = root.appendingPathComponent(f.path)
        try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: dst.path) { try FileManager.default.removeItem(at: dst) }
        try FileManager.default.moveItem(at: tmp, to: dst)
        bytesDone += f.size
    }

    static func parse(_ data: Data, base: URL) throws -> [ContentFile] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        var groups: [[String: Any]] = []
        if let packs = root["packs"] as? [[String: Any]] {
            for p in packs { groups.append(contentsOf: p["files"] as? [[String: Any]] ?? []) }
        }
        groups.append(contentsOf: root["files"] as? [[String: Any]] ?? [])
        var out: [ContentFile] = []
        var seen = Set<String>()
        for o in groups {
            guard let path = o["path"] as? String, safePath(path), !seen.contains(path),
                  let urlText = o["url"] as? String, let url = URL(string: urlText, relativeTo: base)?.absoluteURL,
                  url.scheme == "https",
                  let sha = o["sha256"] as? String, sha.count == 64 else { continue }
            let size = (o["size"] as? NSNumber)?.int64Value ?? 0
            seen.insert(path)
            out.append(ContentFile(path: path, url: url, size: size, sha256: sha))
        }
        return out
    }

    /// Tolak jalur yang keluar dari folder (../) atau jalur absolut.
    static func safePath(_ p: String) -> Bool {
        !p.isEmpty && !p.hasPrefix("/") && !p.contains("\\") && !p.split(separator: "/").contains { $0 == ".." || $0 == "." || $0.isEmpty }
    }

    static func sha256(of url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            let chunk = h.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func loadHashes() -> [String: String] {
        guard let d = try? Data(contentsOf: cacheURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
    }

    private func saveHashes(_ h: [String: String]) {
        if let d = try? JSONEncoder().encode(h) { try? d.write(to: cacheURL, options: .atomic) }
    }

    var sizeOnDisk: Int64 {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var sum: Int64 = 0
        for case let u as URL in e { sum += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return sum
    }

    func clear() {
        try? FileManager.default.removeItem(at: root)
        state = .idle
    }
}
