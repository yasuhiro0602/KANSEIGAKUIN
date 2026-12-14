// スタブ（型検査専用・出荷物には含めない）
//
// Linux には iOS SDK が無いため、CampusFencePlugin.swift と
// BridgeViewController.swift の「プラグイン自身の Swift コード」を
// swiftc で型検査する目的で、Capacitor / CoreLocation の利用面だけを
// 実 API のシグネチャに合わせて再現したもの。実 API の挙動は再現
// しない（全て空実装）。検査で見るのは、プラグイン側の型・optional・
// 辞書型・closure・async/await・CLMonitor API の使い方の整合性。
import Foundation

// Capacitor スタブ（型検査専用・出荷物には含めない）

public typealias CAPPluginReturnType = String
public let CAPPluginReturnPromise: CAPPluginReturnType = "promise"
public let CAPPluginReturnCallback: CAPPluginReturnType = "callback"

public struct CAPPluginMethod {
    public var name: String
    public var returnType: CAPPluginReturnType
    public init(name: String, returnType: CAPPluginReturnType) {
        self.name = name
        self.returnType = returnType
    }
}

public protocol CAPBridgedPlugin: AnyObject {
    var identifier: String { get }
    var jsName: String { get }
    var pluginMethods: [CAPPluginMethod] { get }
}

open class CAPPluginCall: NSObject {
    public func getArray(_ key: String) -> [Any]? { return nil }
    public func resolve() {}
    public func resolve(_ data: [String: Any] = [:]) {}
    public func reject(_ message: String, _ code: String? = nil, _ error: Error? = nil) {}
}

open class CAPPlugin: NSObject {
    open func load() {}
    public func notifyListeners(_ eventName: String, data: [String: Any]?) {}
    public func notifyListeners(_ eventName: String, data: [String: Any]?, retainUntilConsumed: Bool) {}
}

open class CAPBridge: NSObject {
    public func registerPluginInstance(_ plugin: CAPPlugin) {}
}

open class CAPBridgeViewController: NSObject {
    public var bridge: CAPBridge?
    open func capacitorDidLoad() {}
}

