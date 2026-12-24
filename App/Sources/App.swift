import SwiftUI

@main
struct SAMPCLRPApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var settings = AppSettings()
    @StateObject private var session = SampSession()
    @StateObject private var updates = UpdateChecker()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(session)
                .environmentObject(updates)
                .preferredColorScheme(.dark)
        }
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static var build: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }
    /// Halaman pengumuman versi (dari permintaan pemilik).
    static let announceURL = URL(string: "https://comun.benyekroblox.my.id/samp")!
    static let updateManifestURL = URL(string: "https://comun.benyekroblox.my.id/samp-clrp/update.json")!
    static let modpackCatalogURL = URL(string: "https://comun.benyekroblox.my.id/samp-clrp/modpacks.json")!
    /// Manifest konten iOS (format content.json yang sama dengan Android).
    static let iosContentURL = URL(string: "https://comun.benyekroblox.my.id/samp-clrp/ios/content.json")!
}
