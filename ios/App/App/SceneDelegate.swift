import UIKit
import Capacitor

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        // Startup smoothness: match the splash KG blue (#002D72) so no
        // black window shows through before the WebView's first paint.
        // RGB 0/45/114 = #002D72.
        window?.backgroundColor = UIColor(red: 0.0, green: 0.1764705882, blue: 0.4470588235, alpha: 1.0)
        // 関学の CampusFence プラグインは BridgeViewController の
        // capacitorDidLoad で登録される（従来の配線をそのまま維持）。
        window?.rootViewController = BridgeViewController()
        window?.makeKeyAndVisible()

        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}
