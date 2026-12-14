// CoreLocation スタブ（型検査専用・出荷物には含めない）
// 実 API の利用面だけを再現したもの。挙動は再現しない（空実装）。
import Foundation

public typealias CLLocationDegrees = Double
public typealias CLLocationDistance = Double
public typealias CLLocationAccuracy = Double
public let kCLLocationAccuracyBest: CLLocationAccuracy = -1

public struct CLLocationCoordinate2D {
    public var latitude: CLLocationDegrees
    public var longitude: CLLocationDegrees
    public init(latitude: CLLocationDegrees, longitude: CLLocationDegrees) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

open class CLLocation: NSObject {
    public var coordinate: CLLocationCoordinate2D
    public var horizontalAccuracy: CLLocationAccuracy
    public var timestamp: Date
    public init(latitude: CLLocationDegrees, longitude: CLLocationDegrees) {
        self.coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        self.horizontalAccuracy = 0
        self.timestamp = Date()
        super.init()
    }
    public func distance(from location: CLLocation) -> CLLocationDistance { return 0 }
}

public enum CLAuthorizationStatus: Int {
    case notDetermined = 0, restricted, denied, authorizedAlways, authorizedWhenInUse
}

public enum CLRegionState: Int {
    case unknown = 0, inside, outside
}

open class CLRegion: NSObject {
    public var identifier: String
    public init(identifier: String) {
        self.identifier = identifier
        super.init()
    }
}

open class CLCircularRegion: CLRegion {
    public var center: CLLocationCoordinate2D
    public var radius: CLLocationDistance
    public var notifyOnEntry: Bool = false
    public var notifyOnExit: Bool = false
    public init(center: CLLocationCoordinate2D, radius: CLLocationDistance, identifier: String) {
        self.center = center
        self.radius = radius
        super.init(identifier: identifier)
    }
}

public struct CLError: Error {
    public enum Code: Int {
        case locationUnknown = 0, denied, network, headingFailure, regionMonitoringDenied,
             regionMonitoringFailure, regionMonitoringSetupDelayed, regionMonitoringResponseDelayed,
             geocodeFoundNoResult, geocodeFoundPartialResult, geocodeCanceled, deferredNotUpdatingLocation,
             deferredAccuracyTooLow, deferredDistanceFiltered, deferredFailed, rangedBeaconConstraint,
             promptDeclined, backgroundLocationDenied
    }
    public var code: Code = .locationUnknown
    public init(code: Code) { self.code = code }
}

public protocol CLLocationManagerDelegate: AnyObject {
    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion)
    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion)
    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion)
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation])
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error)
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager)
    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error)
}

open class CLLocationManager: NSObject {
    public weak var delegate: CLLocationManagerDelegate?
    public var desiredAccuracy: CLLocationAccuracy = 0
    public var authorizationStatus: CLAuthorizationStatus = .notDetermined
    public var monitoredRegions: Set<CLRegion> = []
    public var location: CLLocation?
    public func startMonitoring(for region: CLRegion) {}
    public func stopMonitoring(for region: CLRegion) {}
    public func requestState(for region: CLRegion) {}
    public func requestLocation() {}
    public func startMonitoringSignificantLocationChanges() {}
    public func stopMonitoringSignificantLocationChanges() {}
    public func requestAlwaysAuthorization() {}
    public func requestWhenInUseAuthorization() {}
}

// MARK: - CLMonitor スタブ（iOS 17+ の利用面のみ）

@available(iOS 17, *)
public final class CLMonitor: NSObject {
    public struct CircularGeographicCondition {
        public var center: CLLocationCoordinate2D
        public var radius: CLLocationDistance
        public init(center: CLLocationCoordinate2D, radius: CLLocationDistance) {
            self.center = center
            self.radius = radius
        }
    }
    public enum EventState: Int {
        case unknown = 0, satisfied, unsatisfied
    }
    public struct Event {
        public var identifier: String = ""
        public var state: EventState = .unknown
        public var date: Date = Date()
        public init() {}
    }
    public struct Record {
        public var lastEvent: Event
        public var lastSeen: Date?
        public init(lastEvent: Event, lastSeen: Date?) {
            self.lastEvent = lastEvent
            self.lastSeen = lastSeen
        }
    }
    public struct Events: AsyncSequence {
        public typealias Element = Event
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async throws -> Event? { return nil }
        }
        public func makeAsyncIterator() -> Iterator { return Iterator() }
    }
    public init(_ name: String) async { super.init() }
    public var events: Events {
        get async { return Events() }
    }
    public var identifiers: [String] {
        get async { return [] }
    }
    public func add(_ condition: CircularGeographicCondition, identifier: String) async {}
    public func remove(_ identifier: String) async {}
    public func record(for identifier: String) async -> Record? { return nil }
}
