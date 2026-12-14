import Capacitor

/// 自作プラグイン CampusFence をブリッジへ登録するための ViewController。
/// Main.storyboard の初期 ViewController はこのクラスを使う。
class BridgeViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(CampusFencePlugin())
    }
}
