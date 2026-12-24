import UIKit

/// Arah layar: launcher tegak, game mendatar (sama dengan client Android).
enum ArahLayar {
    /// Dibaca AppDelegate setiap kali iOS menanyakan arah yang boleh.
    private(set) static var izin: UIInterfaceOrientationMask = launcher

    static var launcher: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }

    @MainActor
    static func pakai(_ mask: UIInterfaceOrientationMask) {
        izin = mask
        terapkan(mask, sisa: 2)
    }

    @MainActor
    private static func terapkan(_ mask: UIInterfaceOrientationMask, sisa: Int) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState != .unattached }) else { return }
        if #available(iOS 16.0, *) {
            for w in scene.windows {
                var vc = w.rootViewController
                while let v = vc {
                    v.setNeedsUpdateOfSupportedInterfaceOrientations()
                    vc = v.presentedViewController
                }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        } else {
            let mendatar = mask == .landscape
            if mendatar != scene.interfaceOrientation.isLandscape {
                UIDevice.current.setValue((mendatar ? UIInterfaceOrientation.landscapeRight : .portrait).rawValue, forKey: "orientation")
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
        // permintaan bisa ditolak saat iOS masih menjalankan perpindahan layar: cek sekali lagi
        guard sisa > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard izin == mask, mask == .landscape, !scene.interfaceOrientation.isLandscape else { return }
            terapkan(mask, sisa: sisa - 1)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        ArahLayar.izin
    }
}
