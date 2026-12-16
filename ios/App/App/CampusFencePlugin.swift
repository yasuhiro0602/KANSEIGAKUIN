import Foundation
import Capacitor
import CoreLocation

/// CampusFence — 関学生のミカタ自作プラグイン。
///
/// 役割（Web 側 master10 の仕様に合わせた契約（master9 で確立））:
/// - キャンパスのジオフェンスを CoreLocation の region monitoring に登録し、
///   入域をネイティブ側で検知する。アプリが未起動でも iOS がアプリを起こして
///   入域を届ける（監視の継続は iOS の仕組み。常時追跡はしない）。
/// - 入域したらワンショット測位（requestLocation）を1回行い、入域イベント
///   { latitude, longitude, accuracy?, timestamp（入域時刻・epoch ミリ秒）,
///     fenceId } をネイティブ側ストレージ（UserDefaults）に保留する。
/// - Web 側は起動時に getPendingFixes() で保留分を受け取り（受け取った分は
///   ネイティブ側でクリア）、入域時刻を基準に出席判定する。
/// - フォアグラウンドで WebView が生きていれば fenceEnter イベントでも同じ
///   fix を即時通知する（Web 側は3分より古い fix を保留分と同じ経路で処理）。
///
/// 強制終了後の再起動対策（master11）:
/// - ジオフェンスに加えて Significant Location Change（SLC）も併用監視し、
///   終了状態のアプリが iOS に起こされる機会を増やす。SLC で起こされて
///   届いた測位がフェンス内なら、入域イベントとして同じ保留経路に乗せる
///   （イベントに source: "slc" を付けて発生源を区別する）。
/// - iOS 17+ では CLMonitor の遡及経路も重ねる: 起動時にモニターを
///   再生成し、record(for:) の lastEvent と自前保存状態を比較＋events
///   のイテレーションで、終了中に取りこぼした入域を遅延記録として
///   拾う（発生源 source: "clmonitor"。詳細と制約は CampusFenceMonitor
///   のコメント参照）。iOS 17 未満は従来経路にフォールバックする。
/// - それでも届かなかった場合の代替策として requestState を用意する:
///   次回手動起動時に Web 側が現在の在域状態を問い合わせ、在域なら
///   その fix を入域イベントとして出席判定にかけられる。
/// - 注意（正直な区別）: スワイプによる強制終了後は、Apple DTS の公式
///   見解ではバックグラウンド起動を防ぐフラグが立ち、文書化された回避
///   方法はない。ジオフェンス＋SLC の併用は再起動の「可能性を上げる」
///   対策に留まり、閉じている間の検知を保証するものではない。
///   requestState は「次に開いたとき」に記録が付く代替策である。
/// - SLC・ジオフェンスとも、バックグラウンドでアプリを起こしてもらう
///   前提は位置情報の「常に許可（authorizedAlways）」。使用中のみ許可
///   では終了状態からの再起動は期待できない。
///
/// メソッド: registerFences / unregisterFences / requestCurrentFix /
///           getPendingFixes / getAuthorizationStatus / requestAlwaysUpgrade /
///           requestState
/// イベント: fenceEnter（fix）, fenceAuth（{ status }）
@objc(CampusFencePlugin)
public class CampusFencePlugin: CAPPlugin, CAPBridgedPlugin, CLLocationManagerDelegate {
    public let identifier = "CampusFencePlugin"
    public let jsName = "CampusFence"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "registerFences", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "unregisterFences", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestCurrentFix", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getPendingFixes", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getAuthorizationStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestAlwaysUpgrade", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestState", returnType: CAPPluginReturnPromise),
    ]

    private let regionsKey = "CampusFence.regions.v1"
    private let pendingKey = "CampusFence.pendingFixes.v1"
    private let lastEntryKey = "CampusFence.lastEntry.v1"
    /// 保留キューの上限（master17 で 100 → 500）。入域・退域・証跡は
    /// 同じキューを共用し、判定の遡及範囲は Web 側で15日ある。上限が
    /// 小さいと、アプリを開かない日が続いただけで未判定の入退域が
    /// removeFirst で落ちる。証跡側は SLC 範囲外証跡の間引き
    /// （shouldStoreOutsideEvidence）と合わせて圧迫を抑える。
    private let maxPending = 500

    private var manager: CLLocationManager?
    /// ワンショット要求（requestCurrentFix）の待ち行列。測位結果で全件解決する。
    private var fixWaiters: [CAPPluginCall] = []
    /// 許可ダイアログの結果待ちで保留したワンショット要求。
    private var fixWaitersAwaitingAuth: [CAPPluginCall] = []
    /// 入域イベントの測位待ち（region id と入域時刻と発生源）。
    /// source は didDetermineState 由来の入域だけ "state"（境界遷移では
    /// なく「登録時点で既に内にいた」検知。Web 側の欠席証明では境界
    /// 遷移と区別される）。didEnterRegion 由来は nil（境界遷移）。
    private var pendingEntry: (id: String, date: Date, source: String?)?
    /// requestState の状態問い合わせ中（同時に1件だけ）。結果は
    /// didDetermineState で返るため、未応答の region id を保持する。
    private var stateQueryCall: CAPPluginCall?
    private var stateQueryRemaining: Set<String> = []
    /// requestState で在域と分かり、ワンショット測位の結果待ちの呼び出し。
    private var stateFixWaiters: [CAPPluginCall] = []
    /// CLMonitor 経由の入域の測位待ち（fence id と CLMonitor が記録した入域時刻）。
    private var pendingMonitorEntry: (id: String, date: Date)?
    /// CLMonitor ラッパー（iOS 17+ のみ。型が iOS 17 限定のため Any で保持）。
    private var monitorBox: Any?

    // MARK: - lifecycle

    override public func load() {
        DispatchQueue.main.async { [weak self] in
            self?.setupManager()
        }
    }

    private func setupManager() {
        if manager != nil { return }
        let m = CLLocationManager()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyBest
        manager = m
        // アプリが終了状態から入域で再起動された場合、JS の registerFences
        // 呼び出しを待たずに監視を復元する（でないと入域イベントを受けられない）。
        restoreMonitoredRegions()
    }

    // MARK: - helpers

    private func statusString(_ s: CLAuthorizationStatus) -> String {
        switch s {
        case .authorizedAlways: return "always"
        case .authorizedWhenInUse: return "whenInUse"
        case .denied: return "denied"
        case .restricted: return "restricted"
        default: return "notDetermined"
        }
    }

    private func currentStatus() -> String {
        guard let m = manager else { return "notDetermined" }
        return statusString(m.authorizationStatus)
    }

    private func fixDict(from loc: CLLocation, timestamp: Date, fenceId: String?) -> [String: Any] {
        var d: [String: Any] = [
            "latitude": loc.coordinate.latitude,
            "longitude": loc.coordinate.longitude,
            "timestamp": timestamp.timeIntervalSince1970 * 1000.0,
        ]
        if loc.horizontalAccuracy >= 0 {
            d["accuracy"] = loc.horizontalAccuracy
        }
        if let fenceId = fenceId {
            d["fenceId"] = fenceId
        }
        return d
    }

    private func storePendingFix(_ fix: [String: Any]) {
        let ud = UserDefaults.standard
        var arr = (ud.array(forKey: pendingKey) as? [[String: Any]]) ?? []
        arr.append(fix)
        if arr.count > maxPending { arr.removeFirst(arr.count - maxPending) }
        ud.set(arr, forKey: pendingKey)
    }

    private func savedRegions() -> [[String: Any]] {
        return (UserDefaults.standard.array(forKey: regionsKey) as? [[String: Any]]) ?? []
    }

    private func restoreMonitoredRegions() {
        guard let m = manager else { return }
        let defs = savedRegions()
        guard !defs.isEmpty else { return }
        let wanted = Set(defs.compactMap { $0["id"] as? String })
        for region in m.monitoredRegions where !wanted.contains(region.identifier) {
            m.stopMonitoring(for: region)
        }
        for def in defs {
            guard let id = def["id"] as? String,
                  let lat = (def["lat"] as? NSNumber)?.doubleValue,
                  let lon = (def["lon"] as? NSNumber)?.doubleValue,
                  let radius = (def["radiusM"] as? NSNumber)?.doubleValue else { continue }
            if m.monitoredRegions.contains(where: { $0.identifier == id }) { continue }
            let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                          radius: radius, identifier: id)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            m.startMonitoring(for: region)
        }
        startSLCIfNeeded()
        startCLMonitorIfAvailable()
    }

    /// Significant Location Change（大きな位置変化）の監視をジオフェンスと
    /// 併用する（master11）。SLC はジオフェンスと並んで「終了状態のアプリを
    /// iOS が起こせる」仕組みで、再起動の機会を増やすために併用する。
    /// 開始条件はフェンス登録フローに揃える（監視対象のフェンス定義が
    /// 保存されている＋位置情報が許可済み）。前提は「常に許可」:
    /// 使用中のみ許可では終了状態からの再起動は期待できない。
    /// なお SLC 併用でも強制終了後の再起動は保証されない（クラス冒頭の
    /// コメント参照）。あくまで可能性を上げる対策である。
    private func startSLCIfNeeded() {
        guard let m = manager else { return }
        guard !savedRegions().isEmpty else { return }
        switch m.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            m.startMonitoringSignificantLocationChanges()
        default:
            break
        }
    }

    private func stopSLC() {
        manager?.stopMonitoringSignificantLocationChanges()
    }

    /// 座標が指定フェンスの内側にあるか。
    private func isInside(_ coord: CLLocationCoordinate2D, fenceId: String) -> Bool {
        guard let def = savedRegions().first(where: { ($0["id"] as? String) == fenceId }),
              let lat = (def["lat"] as? NSNumber)?.doubleValue,
              let lon = (def["lon"] as? NSNumber)?.doubleValue,
              let radius = (def["radiusM"] as? NSNumber)?.doubleValue else { return false }
        let point = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        let center = CLLocation(latitude: lat, longitude: lon)
        return point.distance(from: center) <= radius
    }

    // MARK: - CLMonitor（iOS 17+）遡及経路

    /// CLMonitor 経路の開始（二層構造の上層）。iOS 17 未満では何もしない
    /// （従来経路＝region monitoring＋SLC＋requestState にフォールバック）。
    private func startCLMonitorIfAvailable() {
        if #available(iOS 17, *) {
            let defs = savedRegions()
            guard !defs.isEmpty else { return }
            let mon: CampusFenceMonitor
            if let existing = monitorBox as? CampusFenceMonitor {
                mon = existing
            } else {
                mon = CampusFenceMonitor()
                mon.onMissedEntry = { [weak self] id, date in
                    self?.handleMonitorEntry(id: id, at: date)
                }
                mon.onMissedExit = { [weak self] id, date in
                    self?.handleMonitorExit(id: id, at: date)
                }
                monitorBox = mon
            }
            mon.start(defs: defs)
        }
    }

    private func stopCLMonitorIfAvailable() {
        if #available(iOS 17, *) {
            (monitorBox as? CampusFenceMonitor)?.stopAll()
            monitorBox = nil
        }
    }

    /// CLMonitor が「未処理の入域」として拾ったイベント。入域時刻は
    /// CLMonitor の記録した時刻を使い、座標は現在位置のワンショットで
    /// 裏付ける（既にフェンス外へ出ている等、裏付けが取れなければ
    /// 記録しない＝分からなければ記録しない方針）。
    private func handleMonitorEntry(id: String, at date: Date) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.pendingMonitorEntry = (id: id, date: date)
            self.manager?.requestLocation()
        }
    }

    /// 座標が保存済みフェンスのどれかの内側にあれば、その fence id を返す。
    private func fenceContaining(_ coord: CLLocationCoordinate2D) -> String? {
        let point = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        for def in savedRegions() {
            guard let id = def["id"] as? String,
                  let lat = (def["lat"] as? NSNumber)?.doubleValue,
                  let lon = (def["lon"] as? NSNumber)?.doubleValue,
                  let radius = (def["radiusM"] as? NSNumber)?.doubleValue else { continue }
            let center = CLLocation(latitude: lat, longitude: lon)
            if point.distance(from: center) <= radius { return id }
        }
        return nil
    }

    /// 同一フェンスへの入域イベントの重複（didEnterRegion と didDetermineState の
    /// 二重経路、再登録時の再通知）を10分窓で抑える。
    private func shouldRecordEntry(id: String, at date: Date) -> Bool {
        let ud = UserDefaults.standard
        var map = (ud.dictionary(forKey: lastEntryKey) as? [String: Double]) ?? [:]
        if let last = map[id], date.timeIntervalSince1970 - last < 600 {
            return false
        }
        map[id] = date.timeIntervalSince1970
        ud.set(map, forKey: lastEntryKey)
        return true
    }

    private func handleEntry(id: String, at date: Date, source: String?) {
        guard shouldRecordEntry(id: id, at: date) else { return }
        pendingEntry = (id: id, date: date, source: source)
        manager?.requestLocation()
    }

    /// 退域イベントを保留に保存する（master11・滞在ベース判定）。
    /// 出席判定は「滞在区間 [入域, 退域] と授業時間帯の重なり」で行うため、
    /// 入域だけでなく退域（フェンスを出た時刻）も保存し、Web 側が後から
    /// 滞在区間を再構成できる形にする。退域には座標は不要（時刻と
    /// フェンスだけ）。対応する入域が無い退域は Web 側で捨てられる。
    private func storeExitEvent(id: String, at date: Date, source: String?) {
        var ev: [String: Any] = [
            "type": "exit",
            "timestamp": date.timeIntervalSince1970 * 1000.0,
            "fenceId": id,
        ]
        if let source = source { ev["source"] = source }
        storePendingFix(ev)
        notifyListeners("fenceExit", data: ev)
        // 退域が確定したら入域デデュープ窓を解除する（master17）。
        // 退域→再入域が10分以内に起きても、再入域は本物の境界遷移で
        // あり、窓で潰すと滞在が「退域で確定」したままになり、開始
        // 時刻に実際は戻っていた授業が欠席に誤判定される。
        let ud = UserDefaults.standard
        var lastMap = (ud.dictionary(forKey: lastEntryKey) as? [String: Double]) ?? [:]
        if lastMap.removeValue(forKey: id) != nil {
            ud.set(lastMap, forKey: lastEntryKey)
        }
    }

    /// SLC 由来の範囲外証跡を保留キューへ残すかの間引き（master17）。
    /// 範囲外証跡は「その時刻にキャンパス外にいた」材料だが、欠席判定
    /// が使うのは開始時刻より前で最後の証跡だけであり、密に積んでも
    /// 判定は変わらない。無制限に積むと保留キューの上限を圧迫し、
    /// 未判定の入退域が押し出されるため、最後尾が30分以内の範囲外
    /// 証跡なら追加しない。
    private func shouldStoreOutsideEvidence(at date: Date) -> Bool {
        let arr = (UserDefaults.standard.array(forKey: pendingKey) as? [[String: Any]]) ?? []
        if let last = arr.last,
           (last["type"] as? String) == "evidence",
           (last["inside"] as? Bool) == false,
           let ts = (last["timestamp"] as? NSNumber)?.doubleValue,
           date.timeIntervalSince1970 * 1000.0 - ts < 30 * 60 * 1000 {
            return false
        }
        return true
    }

    /// CLMonitor 経由の退域（unsatisfied 遷移）。滞在区間の確定に使う。
    private func handleMonitorExit(id: String, at date: Date) {
        storeExitEvent(id: id, at: date, source: "clmonitor")
    }

    // MARK: - plugin methods

    @objc func registerFences(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.setupManager()
            guard let m = self.manager else { call.reject("unavailable: location manager"); return }
            let regions = call.getArray("regions") ?? []
            var defs: [[String: Any]] = []
            for item in regions {
                guard let obj = item as? [String: Any],
                      let id = obj["id"] as? String,
                      let lat = (obj["lat"] as? NSNumber)?.doubleValue,
                      let lon = (obj["lon"] as? NSNumber)?.doubleValue,
                      let radius = (obj["radiusM"] as? NSNumber)?.doubleValue else { continue }
                defs.append(["id": id, "lat": lat, "lon": lon, "radiusM": radius])
            }
            UserDefaults.standard.set(defs, forKey: self.regionsKey)
            self.restoreMonitoredRegions()
            // 登録時点で既にフェンス内にいる場合は didDetermineState で入域扱いにする
            for region in m.monitoredRegions {
                m.requestState(for: region)
            }
            // 閉じている間の検知には「常に許可」が必要。未決定ならここで求める
            // （設定で自動記録を ON にした操作の延長として出す）。
            if m.authorizationStatus == .notDetermined {
                m.requestAlwaysAuthorization()
            }
            call.resolve(["status": self.currentStatus()])
        }
    }

    @objc func unregisterFences(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.setupManager()
            if let m = self.manager {
                for region in m.monitoredRegions {
                    m.stopMonitoring(for: region)
                }
            }
            self.stopSLC()
            self.stopCLMonitorIfAvailable()
            UserDefaults.standard.removeObject(forKey: self.regionsKey)
            call.resolve()
        }
    }

    @objc func requestCurrentFix(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let m = self.manager else {
                call.reject("unavailable: location manager")
                return
            }
            switch m.authorizationStatus {
            case .denied, .restricted:
                call.reject("denied: location permission not granted", "denied")
            case .notDetermined:
                // 許可ダイアログを出し、結果が来たら測位する
                self.fixWaitersAwaitingAuth.append(call)
                m.requestWhenInUseAuthorization()
            default:
                self.fixWaiters.append(call)
                m.requestLocation()
            }
        }
    }

    @objc func getPendingFixes(_ call: CAPPluginCall) {
        let ud = UserDefaults.standard
        let fixes = (ud.array(forKey: pendingKey) as? [[String: Any]]) ?? []
        ud.removeObject(forKey: pendingKey)
        call.resolve(["fixes": fixes])
    }

    @objc func getAuthorizationStatus(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            self?.setupManager()
            call.resolve(["status": self?.currentStatus() ?? "notDetermined"])
        }
    }

    @objc func requestAlwaysUpgrade(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.setupManager()
            guard let m = self.manager else { call.reject("unavailable: location manager"); return }
            // 「使用中のみ許可」からの格上げ要求。iOS の都合で即時にダイアログが
            // 出ない場合もある（その場合は Web 側が設定アプリへ案内する）。
            if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .notDetermined {
                m.requestAlwaysAuthorization()
            }
            call.resolve(["status": self.currentStatus()])
        }
    }

    /// 現在どのフェンス内にいるかを Web 側へ返す（master11）。
    /// 強制終了などで閉じている間の入域を取りこぼした場合の代替策:
    /// 次回手動起動時に Web 側がこれを呼び、「今フェンス内にいる」なら
    /// 返した fix を入域イベントとして出席判定にかける。
    /// 返却: { inside: Bool, fenceId?: String, fix?: fix }
    /// fix は在域のときだけ付き、timestamp は問い合わせ時刻（≒現在）。
    /// 在域の根拠は region の状態問い合わせ（requestState / didDetermineState）
    /// を正とし、直近の既知位置が新しい場合だけそれで即答する。
    @objc func requestState(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let m = self.manager else {
                call.reject("unavailable: location manager")
                return
            }
            let defs = self.savedRegions()
            guard !defs.isEmpty else {
                call.resolve(["inside": false])
                return
            }
            switch m.authorizationStatus {
            case .denied, .restricted:
                call.reject("denied: location permission not granted", "denied")
                return
            case .notDetermined:
                call.resolve(["inside": false])
                return
            default:
                break
            }
            // 直近の既知位置が新しければ（5分以内）、それで在域を即答する
            if let loc = m.location, Date().timeIntervalSince(loc.timestamp) < 300 {
                if let fenceId = self.fenceContaining(loc.coordinate) {
                    let fix = self.fixDict(from: loc, timestamp: Date(), fenceId: fenceId)
                    call.resolve(["inside": true, "fenceId": fenceId, "fix": fix])
                } else {
                    call.resolve(["inside": false])
                }
                return
            }
            // 状態問い合わせは同時に1件だけ（Web 側は起動時に1回だけ呼ぶ）
            if self.stateQueryCall != nil {
                call.resolve(["inside": false])
                return
            }
            self.stateQueryCall = call
            self.stateQueryRemaining = Set(defs.compactMap { $0["id"] as? String })
            for def in defs {
                guard let id = def["id"] as? String,
                      let lat = (def["lat"] as? NSNumber)?.doubleValue,
                      let lon = (def["lon"] as? NSNumber)?.doubleValue,
                      let radius = (def["radiusM"] as? NSNumber)?.doubleValue else { continue }
                let region = m.monitoredRegions.first(where: { $0.identifier == id })
                    ?? CLCircularRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                        radius: radius, identifier: id)
                m.requestState(for: region)
            }
            // 応答が返らない region があっても呼び出し側を固まらせない
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self = self, self.stateQueryCall === call else { return }
                self.stateQueryCall = nil
                self.stateQueryRemaining = []
                call.resolve(["inside": false])
            }
        }
    }

    // MARK: - CLLocationManagerDelegate

    public func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        handleEntry(id: region.identifier, at: Date(), source: nil)
    }

    public func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        storeExitEvent(id: region.identifier, at: Date(), source: nil)
    }

    public func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        // requestState の問い合わせ中なら、その応答として先に処理する
        if let call = stateQueryCall, stateQueryRemaining.contains(region.identifier) {
            stateQueryRemaining.remove(region.identifier)
            if state == .inside {
                stateQueryCall = nil
                stateQueryRemaining = []
                // 在域が確定したので、ワンショット測位の fix を付けて返す
                stateFixWaiters.append(call)
                manager.requestLocation()
            } else if stateQueryRemaining.isEmpty {
                stateQueryCall = nil
                call.resolve(["inside": false])
            }
        }
        if state == .inside {
            handleEntry(id: region.identifier, at: Date(), source: "state")
        }
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let now = Date()
        var consumed = false
        if let entry = pendingEntry {
            pendingEntry = nil
            consumed = true
            var fix = fixDict(from: loc, timestamp: entry.date, fenceId: entry.id)
            fix["type"] = "enter"
            if let src = entry.source { fix["source"] = src }
            storePendingFix(fix)
            notifyListeners("fenceEnter", data: fix)
        }
        if let mEntry = pendingMonitorEntry {
            pendingMonitorEntry = nil
            consumed = true
            // CLMonitor 遡及分: 入域時刻は CLMonitor の記録時刻、座標は
            // 現在のワンショットで裏付ける。フェンス外なら記録しない。
            if isInside(loc.coordinate, fenceId: mEntry.id) {
                var fix = fixDict(from: loc, timestamp: mEntry.date, fenceId: mEntry.id)
                fix["type"] = "enter"
                fix["source"] = "clmonitor"
                storePendingFix(fix)
                notifyListeners("fenceEnter", data: fix)
            }
        }
        if !fixWaiters.isEmpty {
            consumed = true
            let fix = fixDict(from: loc, timestamp: now, fenceId: nil)
            let waiters = fixWaiters
            fixWaiters.removeAll()
            for call in waiters { call.resolve(fix) }
        }
        if !stateFixWaiters.isEmpty {
            consumed = true
            let waiters = stateFixWaiters
            stateFixWaiters.removeAll()
            for call in waiters {
                // 在域の根拠は didDetermineState の .inside。fix の座標でも
                // フェンス内であることを再確認してから返す。
                if let fenceId = fenceContaining(loc.coordinate) {
                    let fix = fixDict(from: loc, timestamp: now, fenceId: fenceId)
                    call.resolve(["inside": true, "fenceId": fenceId, "fix": fix])
                } else {
                    call.resolve(["inside": false])
                }
            }
        }
        if !consumed, fenceContaining(loc.coordinate) == nil,
           Date().timeIntervalSince(loc.timestamp) < 300,
           shouldStoreOutsideEvidence(at: loc.timestamp) {
            // SLC で届いた範囲外の測位は、入域ではないが「その時刻に
            // キャンパス外にいた」証跡として Web 側の欠席判定の材料に
            // なるため、証跡アイテムとして保留へ残す（座標は判定材料で、
            // 出席の自動記録には使われない）。時刻は配信時刻ではなく
            // 測位そのものの時刻を使う（master17。鮮度チェックで最大
            // 5分のずれは許容済みだが、開始時刻の前後を取り違えない
            // ため実測時刻を正とする）。
            var ev: [String: Any] = [
                "type": "evidence",
                "inside": false,
                "timestamp": loc.timestamp.timeIntervalSince1970 * 1000.0,
                "latitude": loc.coordinate.latitude,
                "longitude": loc.coordinate.longitude,
                "source": "slc",
            ]
            if loc.horizontalAccuracy >= 0 { ev["accuracy"] = loc.horizontalAccuracy }
            storePendingFix(ev)
        }
        if !consumed, let fenceId = fenceContaining(loc.coordinate) {
            // どの要求にも紐づかない測位は、SLC（大きな位置変化）で終了
            // 状態から起こされて届いた可能性が高い。フェンス内なら入域
            // イベントとして既存の保留経路に乗せる（発生源 source: "slc"）。
            // 通常の入域（didEnterRegion）と重なった場合は
            // shouldRecordEntry の10分窓で二重化を抑える。滞在の開始
            // 時刻は測位そのものの時刻（master17）。
            if shouldRecordEntry(id: fenceId, at: loc.timestamp) {
                var fix = fixDict(from: loc, timestamp: loc.timestamp, fenceId: fenceId)
                fix["type"] = "enter"
                fix["source"] = "slc"
                storePendingFix(fix)
                notifyListeners("fenceEnter", data: fix)
            }
        }
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        if let entry = pendingEntry {
            pendingEntry = nil
            // 測位に失敗しても、直近の既知位置が新しければ入域の証拠として使う
            if let cached = manager.location,
               Date().timeIntervalSince(cached.timestamp) < 600,
               cached.horizontalAccuracy >= 0 {
                var fix = fixDict(from: cached, timestamp: entry.date, fenceId: entry.id)
                fix["type"] = "enter"
                if let src = entry.source { fix["source"] = src }
                storePendingFix(fix)
                notifyListeners("fenceEnter", data: fix)
            }
            // 位置が取れなかった入域は保存しない（分からなければ記録しない方針）
        }
        if let mEntry = pendingMonitorEntry {
            pendingMonitorEntry = nil
            // CLMonitor 遡及分も、直近の既知位置が新しくフェンス内なら使う
            if let cached = manager.location,
               Date().timeIntervalSince(cached.timestamp) < 600,
               isInside(cached.coordinate, fenceId: mEntry.id) {
                var fix = fixDict(from: cached, timestamp: mEntry.date, fenceId: mEntry.id)
                fix["type"] = "enter"
                fix["source"] = "clmonitor"
                storePendingFix(fix)
                notifyListeners("fenceEnter", data: fix)
            }
        }
        if !fixWaiters.isEmpty {
            let waiters = fixWaiters
            fixWaiters.removeAll()
            for call in waiters {
                if denied {
                    call.reject("denied: location permission not granted", "denied")
                } else {
                    call.reject("unavailable: \(error.localizedDescription)", "unavailable")
                }
            }
        }
        if !stateFixWaiters.isEmpty {
            // requestState の測位が失敗したら、直近の既知位置が新しく
            // フェンス内ならそれで答え、それ以外は「在域でない」として返す
            // （問い合わせ自体は失敗扱いにしない）。
            let waiters = stateFixWaiters
            stateFixWaiters.removeAll()
            for call in waiters {
                if let cached = manager.location,
                   Date().timeIntervalSince(cached.timestamp) < 600,
                   let fenceId = fenceContaining(cached.coordinate) {
                    let fix = fixDict(from: cached, timestamp: Date(), fenceId: fenceId)
                    call.resolve(["inside": true, "fenceId": fenceId, "fix": fix])
                } else {
                    call.resolve(["inside": false])
                }
            }
        }
    }

    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = statusString(manager.authorizationStatus)
        notifyListeners("fenceAuth", data: ["status": status])
        // 許可が得られたら SLC 併用監視も始める（フェンス定義がある場合）
        startSLCIfNeeded()
        if !fixWaitersAwaitingAuth.isEmpty {
            let waiting = fixWaitersAwaitingAuth
            fixWaitersAwaitingAuth.removeAll()
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                fixWaiters.append(contentsOf: waiting)
                manager.requestLocation()
            default:
                for call in waiting {
                    call.reject("denied: location permission not granted", "denied")
                }
            }
        }
    }

    public func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        // 監視に失敗したフェンスは次回 registerFences / 起動時の復元で再登録される。
        // ここでは黙って記録だけ残す（ユーザー向けエラーにはしない）。
        NSLog("CampusFence monitoring failed for %@: %@", region?.identifier ?? "?", error.localizedDescription)
    }
}

/// CLMonitor（iOS 17+）による遡及経路（master11、二層構造の上層）。
///
/// 四大学のクラッシュ回避形（master13 で監査・統一）:
/// - モニター名は新規名 "CampusFenceMonitor.v2" とし、旧名のモニター
///   には一切触らない（生成も削除もしない）。
/// - 既存の record / condition を削除しない。監視を止めるときも
///   聞き取り（events イテレーション）を止めるだけで、record と
///   自前保存状態は残す（過去に起動時のレコード削除で実害が出た）。
/// - モニターの生成は本クラス1つに限定する（single-flight。plugin 側も
///   monitorBox で単一保持し、start は started フラグで多重起動を防ぐ）。
/// - 初回読取はベースラインのみ: そのフェンスの自前保存状態がまだ
///   無い場合、record の現在状態は未処理イベントとして発火させず、
///   現在状態を基準として記録だけする。
///
/// CLMonitor は condition と record がアプリの起動をまたいで保持される。
/// 次回起動時にモニターを同じ名前で再生成し、
///   1. record(for:) の lastEvent と自前保存状態（最後に処理した状態）を
///      比較して、未処理の入域があれば拾う
///   2. monitor.events をイテレーションし、終了中に起きた変化の配信と
///      ライブの変化を受ける
/// の二重の網で、強制終了中に取りこぼした入域を「遅延記録」として
/// プラグイン本体（onMissedEntry → ワンショット測位で裏付け → 保留
/// イベント、source: "clmonitor"）へ渡す。
///
/// 制約（正直な区別）:
/// - lastEvent は「アプリが events を処理した分」までしか進まない。
///   未処理の変化は lastEvent に反映されないため、record 比較だけでは
///   拾いきれない（だから events イテレーションと併用する）。
/// - それでも、終了中に「入域→退域→再入域」のように複数回遷移すると
///   途中の遷移は1つの lastEvent に潰れてしまい、全ては復元できない。
/// - CLMonitor 自体も強制終了後の再起動を保証する仕組みではない
///   （Apple DTS の見解どおり、保証された回避方法はない）。これは
///   「次回起動時に遡って拾える範囲を広げる」経路である。
/// - iOS 17 未満では使えないため、その場合は従来経路（region
///   monitoring＋SLC＋requestState）にフォールバックする。
@available(iOS 17, *)
final class CampusFenceMonitor {
    private let monitorName = "CampusFenceMonitor.v2"
    private let stateKey = "CampusFence.monitorState.v1"
    private var monitor: CLMonitor?
    private var eventsTask: Task<Void, Never>?
    private var started = false
    /// 未処理の入域が見つかったときの通知（fenceId, 入域時刻）。
    var onMissedEntry: ((String, Date) -> Void)?
    /// 未処理の退域が見つかったときの通知（fenceId, 退域時刻）。
    /// 滞在区間 [入域, 退域] を Web 側で再構成するために使う。
    var onMissedExit: ((String, Date) -> Void)?

    private func loadState() -> [String: [String: Any]] {
        return (UserDefaults.standard.dictionary(forKey: stateKey) as? [String: [String: Any]]) ?? [:]
    }

    private func saveProcessed(id: String, satisfied: Bool, date: Date) {
        var map = loadState()
        map[id] = ["satisfied": satisfied, "date": date.timeIntervalSince1970]
        UserDefaults.standard.set(map, forKey: stateKey)
    }

    private func isProcessed(id: String, satisfied: Bool, date: Date) -> Bool {
        guard let rec = loadState()[id],
              let sat = rec["satisfied"] as? Bool,
              let d = (rec["date"] as? NSNumber)?.doubleValue else { return false }
        return sat == satisfied && abs(d - date.timeIntervalSince1970) < 1.0
    }

    private func handleSatisfied(id: String, date: Date) {
        if isProcessed(id: id, satisfied: true, date: date) { return }
        // 初回読取はベースラインのみ（四大学のクラッシュ回避形）: その
        // フェンスの自前保存状態がまだ無い場合、record の現在状態は
        // 「監視を始める前からそうだった」可能性と区別できないため、
        // 未処理の入域として発火させず、基準として記録だけする。
        // 発火は、保存状態が既にある＝前回までに処理した状態からの
        // 変化に対してだけ行う。
        let firstRead = loadState()[id] == nil
        // 先に処理済みとして記録する。裏付けが取れず記録できなかった
        // 入域を、起動のたびに再評価し続けないため。
        saveProcessed(id: id, satisfied: true, date: date)
        if firstRead { return }
        onMissedEntry?(id, date)
    }

    private func handleUnsatisfied(id: String, date: Date) {
        if isProcessed(id: id, satisfied: false, date: date) { return }
        let firstRead = loadState()[id] == nil
        saveProcessed(id: id, satisfied: false, date: date)
        if firstRead { return }
        onMissedExit?(id, date)
    }

    func start(defs: [[String: Any]]) {
        guard !started else { return }
        started = true
        eventsTask = Task { [weak self] in
            guard let self = self else { return }
            let monitor = await CLMonitor(self.monitorName)
            self.monitor = monitor
            // 保存済みフェンス定義を condition として（再）登録する。
            // 同じ名前のモニターは同時に1つだけ（本クラスが保持する）。
            for def in defs {
                guard let id = def["id"] as? String,
                      let lat = (def["lat"] as? NSNumber)?.doubleValue,
                      let lon = (def["lon"] as? NSNumber)?.doubleValue,
                      let radius = (def["radiusM"] as? NSNumber)?.doubleValue else { continue }
                let condition = CLMonitor.CircularGeographicCondition(
                    center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                    radius: radius)
                await monitor.add(condition, identifier: id)
            }
            // 遡及（第1の網）: record の lastEvent と自前保存状態を比較する。
            for def in defs {
                guard let id = def["id"] as? String else { continue }
                if let record = await monitor.record(for: id) {
                    let ev = record.lastEvent
                    if ev.state == .satisfied {
                        self.handleSatisfied(id: id, date: ev.date)
                    } else if ev.state == .unsatisfied {
                        self.handleUnsatisfied(id: id, date: ev.date)
                    }
                }
            }
            // 遡及＋ライブ（第2の網）: events のイテレーション。
            // 処理した分だけ lastEvent が進むため、イテレーション自体が必須。
            do {
                for try await event in await monitor.events {
                    if event.state == .satisfied {
                        self.handleSatisfied(id: event.identifier, date: event.date)
                    } else if event.state == .unsatisfied {
                        self.handleUnsatisfied(id: event.identifier, date: event.date)
                    }
                }
            } catch {
                // ストリームが落ちたら、次回の start で再開できるよう
                // フラグを戻す（黙って二度と受け取れなくならないため）。
                self.started = false
            }
        }
    }

    func stopAll() {
        // 聞き取り（events イテレーション）だけを止める。CLMonitor の
        // condition と record、自前保存状態は消さない（四大学の
        // クラッシュ回避形：既存レコードには触らない。過去に起動時の
        // レコード削除で実害が出たため）。record は次回起動時の
        // 照合材料として残る。
        eventsTask?.cancel()
        eventsTask = nil
        started = false
        monitor = nil
    }
}
