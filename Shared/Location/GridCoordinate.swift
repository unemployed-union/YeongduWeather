import Foundation

/// WGS84 위도·경도 좌표 (단위: 도)
public struct Coordinate2D: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) throws {
        guard latitude.isFinite, longitude.isFinite else {
            throw KMAGridConversionError.nonFiniteCoordinate
        }
        guard (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else {
            throw KMAGridConversionError.outOfCoordinateBounds(latitude: latitude, longitude: longitude)
        }
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// 기상청 동네예보 5km 격자 좌표 (`nx = 1...149`, `ny = 1...253`)
public struct GridCoordinate: Codable, Hashable, Sendable, CustomStringConvertible {
    public static let nxRange: ClosedRange<Int> = 1...149
    public static let nyRange: ClosedRange<Int> = 1...253

    public let nx: Int
    public let ny: Int

    public init?(nx: Int, ny: Int) {
        guard Self.nxRange.contains(nx), Self.nyRange.contains(ny) else {
            return nil
        }
        self.nx = nx
        self.ny = ny
    }

    public static func validated(nx: Int, ny: Int) throws -> GridCoordinate {
        guard let grid = GridCoordinate(nx: nx, ny: ny) else {
            throw KMAGridConversionError.outsideKMAGridDomain(nx: nx, ny: ny)
        }
        return grid
    }

    public var description: String {
        "(\(nx), \(ny))"
    }
}

/// 표시 이름과 분리된 안정적인 저장 지역 식별자
public struct LocationID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.rawValue = value
    }
}

/// 앱과 위젯에서 공통 참조하는 지역 메타데이터.
/// 같은 `grid`를 가진 여러 지역은 예보 요청과 스냅샷을 공유하며 표시 이름은 개별 보존한다.
public struct WeatherLocation: Codable, Hashable, Sendable, Identifiable {
    public let id: LocationID
    public let displayName: String
    public let administrativeCode: String?
    public let grid: GridCoordinate
    public let midTermRegion: MidTermRegionCode?

    public init(
        id: LocationID,
        displayName: String,
        administrativeCode: String? = nil,
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.administrativeCode = administrativeCode
        self.grid = grid
        self.midTermRegion = midTermRegion
    }
}

public enum KMAGridConversionError: Error, Equatable, Sendable {
    case nonFiniteCoordinate
    case outOfCoordinateBounds(latitude: Double, longitude: Double)
    case projectionSingularity(latitude: Double)
    case outsideKMAGridDomain(nx: Int, ny: Int)
}

/// 기상청 동네예보 DFS Lambert Conformal Conic 투영 변환기.
///
/// 파라미터 (기상청 동네예보 격자영역 명세 기준):
/// - 지구 반경: 6371.00877 km
/// - 격자 간격: 5.0 km
/// - 표준위선: 30.0°N, 60.0°N
/// - 기준점: 38.0°N, 126.0°E → `(xo, yo) = (43, 136)`
public enum KMAGridConverter {
    private static let earthRadiusKm: Double = 6371.00877
    private static let gridSpacingKm: Double = 5.0
    private static let standardLatitude1Deg: Double = 30.0
    private static let standardLatitude2Deg: Double = 60.0
    private static let originLongitudeDeg: Double = 126.0
    private static let originLatitudeDeg: Double = 38.0
    private static let originGridX: Double = 43.0
    private static let originGridY: Double = 136.0

    private static let degToRad: Double = .pi / 180.0
    private static let radToDeg: Double = 180.0 / .pi

    private struct ProjectionConstants: Sendable {
        let re: Double
        let olon: Double
        let sn: Double
        let sf: Double
        let ro: Double
    }

    private static let constants: ProjectionConstants = {
        let re = earthRadiusKm / gridSpacingKm
        let slat1 = standardLatitude1Deg * degToRad
        let slat2 = standardLatitude2Deg * degToRad
        let olon = originLongitudeDeg * degToRad
        let olat = originLatitudeDeg * degToRad

        let t1 = tan(.pi * 0.25 + slat1 * 0.5)
        let t2 = tan(.pi * 0.25 + slat2 * 0.5)
        let sn = log(cos(slat1) / cos(slat2)) / log(t2 / t1)
        let sf = (pow(t1, sn) * cos(slat1)) / sn
        let to = tan(.pi * 0.25 + olat * 0.5)
        let ro = (re * sf) / pow(to, sn)

        return ProjectionConstants(re: re, olon: olon, sn: sn, sf: sf, ro: ro)
    }()

    /// WGS84 위도·경도(도)를 기상청 동네예보 격자 좌표로 변환한다.
    public static func grid(latitude: Double, longitude: Double) throws -> GridCoordinate {
        let coordinate = try Coordinate2D(latitude: latitude, longitude: longitude)
        return try grid(for: coordinate)
    }

    /// 검증된 `Coordinate2D`를 기상청 격자 좌표로 변환한다.
    public static func grid(for coordinate: Coordinate2D) throws -> GridCoordinate {
        let phi = coordinate.latitude * degToRad
        let halfPiCheck = .pi * 0.25 + phi * 0.5
        guard halfPiCheck > 1e-9, halfPiCheck < (.pi * 0.5 - 1e-9) else {
            throw KMAGridConversionError.projectionSingularity(latitude: coordinate.latitude)
        }

        let t = tan(halfPiCheck)
        guard t > 0, t.isFinite else {
            throw KMAGridConversionError.projectionSingularity(latitude: coordinate.latitude)
        }

        let c = constants
        let ra = (c.re * c.sf) / pow(t, c.sn)
        let deltaLambda = wrapRadians(coordinate.longitude * degToRad - c.olon)
        let theta = deltaLambda * c.sn

        let rawX = ra * sin(theta) + originGridX + 0.5
        let rawY = c.ro - ra * cos(theta) + originGridY + 0.5

        guard rawX.isFinite, rawY.isFinite else {
            throw KMAGridConversionError.projectionSingularity(latitude: coordinate.latitude)
        }

        let nx = Int(floor(rawX))
        let ny = Int(floor(rawY))
        return try GridCoordinate.validated(nx: nx, ny: ny)
    }

    /// 기상청 격자 중심점을 WGS84 위도·경도(도)로 역변환한다.
    public static func coordinate(for grid: GridCoordinate) throws -> Coordinate2D {
        let c = constants
        let xn = Double(grid.nx) - originGridX
        let yn = c.ro - Double(grid.ny) + originGridY
        let distance = hypot(xn, yn)
        let ra = c.sn < 0 ? -distance : distance

        let alat: Double
        if abs(ra) < 1e-12 {
            alat = .pi * 0.5
        } else {
            alat = 2.0 * atan(pow((c.re * c.sf) / ra, 1.0 / c.sn)) - .pi * 0.5
        }

        let theta: Double
        if abs(xn) < 1e-12 {
            theta = 0.0
        } else if abs(yn) < 1e-12 {
            theta = xn < 0 ? -(.pi * 0.5) : (.pi * 0.5)
        } else {
            theta = atan2(xn, yn)
        }

        let alon = wrapRadians(theta / c.sn + c.olon)
        return try Coordinate2D(
            latitude: alat * radToDeg,
            longitude: alon * radToDeg
        )
    }

    private static func wrapRadians(_ angle: Double) -> Double {
        var wrapped = angle.truncatingRemainder(dividingBy: 2.0 * .pi)
        if wrapped > .pi {
            wrapped -= 2.0 * .pi
        } else if wrapped < -.pi {
            wrapped += 2.0 * .pi
        }
        return wrapped
    }
}
