import SwiftUI

/// The app is portrait. Only the camera screens are landscape, in the sensor's native
/// direction (top of the phone to the player's left).
@MainActor
enum Orientation {
    static private(set) var allowed: UIInterfaceOrientationMask = .portrait

    /// Allows `mask` and turns the interface to fit it, even with rotation lock on.
    static func set(_ mask: UIInterfaceOrientationMask) {
        allowed = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            var controller = scene.keyWindow?.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }
    }

    /// Allows `mask` without turning anything until the player turns the phone.
    static func permit(_ mask: UIInterfaceOrientationMask) {
        allowed = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            var controller = scene.keyWindow?.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Orientation.allowed
    }
}
