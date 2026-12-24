import Foundation

struct UpdateInfo: Equatable {
    var versionName: String
    var build: Int
    var url: URL?
    var notes: String
}

/// Membaca update.json yang sama dengan Android. Versi iOS dibaca dari objek "ios":
/// { "ios": { "versionName": "0.2.0", "build": 2, "url": "https://...", "notes": "..." } }
@MainActor
final class UpdateChecker: ObservableObject {
    @Published var available: UpdateInfo?
    @Published var lastError: String?
    @Published var checked = false

    func check() async {
        var req = URLRequest(url: AppInfo.updateManifestURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            checked = true
            lastError = nil
            guard let ios = obj?["ios"] as? [String: Any] else { available = nil; return }
            let build = (ios["build"] as? Int) ?? Int("\(ios["build"] ?? "0")") ?? 0
            let info = UpdateInfo(versionName: ios["versionName"] as? String ?? "\(build)",
                                  build: build,
                                  url: (ios["url"] as? String).flatMap(URL.init(string:)),
                                  notes: ios["notes"] as? String ?? "")
            // Hanya buka tautan https.
            var safe = info
            if safe.url?.scheme != "https" { safe.url = nil }
            available = Self.lebihBaru(info.versionName, build, dari: AppInfo.version, AppInfo.build) ? safe : nil
        } catch {
            checked = true
            lastError = error.localizedDescription
        }
    }

    /// Nomor versi dibandingkan dulu (0.14.0 > 0.13.0); nomor build hanya penentu kalau versinya sama.
    nonisolated static func lebihBaru(_ versi: String, _ build: Int, dari kini: String, _ buildKini: Int) -> Bool {
        switch versi.compare(kini, options: .numeric) {
        case .orderedDescending: return true
        case .orderedAscending: return false
        case .orderedSame: return build > buildKini
        }
    }
}
