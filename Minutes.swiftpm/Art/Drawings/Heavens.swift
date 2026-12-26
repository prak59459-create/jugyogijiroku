import CoreGraphics
import Foundation

/// その時の、本物の空。太陽と月と惑星の場所を、日付と時刻から計算する。
public struct Heavens: Sendable {
    /// 空の中の場所。赤経と赤緯（度）。
    public struct Spot: Sendable {
        public var ra: Double
        public var dec: Double
    }

    public struct Planet: Identifiable, Sendable {
        /// 色の名前
        public var color: String
        public var spot: Spot
        public var id: String { color }
    }

    /// 空を見る所の緯度。日本のまん中あたり。
    public static let latitude = 35.0

    /// 今、真南にある赤経（度）
    public let turn: Double
    /// 時計の時刻（0 から 24）
    public let hour: Double
    public let sun: Spot
    public let moon: Spot
    public let planets: [Planet]
    /// 月齢
    public let age: Double
    /// 太陽の黄経（度）。春分が 0。
    public let sunPlace: Double
    /// 太陽と月がある星座
    public let sunSign: String
    public let moonSign: String

    public init(_ date: Date, zone: TimeZone = .current) {
        // 2000 年 1 月 1 日の正午（世界時）からの日数
        let days = date.timeIntervalSince1970 / 86400 - 10957.5, shift = Double(zone.secondsFromGMT(for: date))
        turn = Heavens.wrap(280.46061837 + 360.98564736629 * days + shift / 240)
        let clock = (date.timeIntervalSince1970 + shift) / 3600
        hour = clock - (clock / 24).rounded(.down) * 24

        let sunLong = Heavens.sunLongitude(days), moonPlace = Heavens.moonPlace(days)
        sunPlace = sunLong
        sun = Heavens.spot(long: sunLong, lat: 0)
        moon = Heavens.spot(long: moonPlace.long, lat: moonPlace.lat)
        age = Heavens.wrap(moonPlace.long - sunLong) / 360 * 29.53
        sunSign = Heavens.sign(at: sunLong)
        moonSign = Heavens.sign(at: moonPlace.long)
        planets = Orbit.planets(days / 36525)
    }

    /// 日付と、0 時からの分から。年は今年。
    public init(month: Int, day: Int, minutes: Int) {
        let calendar = Calendar(identifier: .gregorian), year = calendar.component(.year, from: Date())
        let parts = DateComponents(year: year, month: month, day: day, hour: minutes / 60, minute: minutes % 60)
        self.init(calendar.date(from: parts) ?? Date())
    }

    /// 時計を hours 時間進めた時の、太陽の高さ（度）
    public func sunHeight(after hours: Double = 0) -> Double {
        let angle = (hour + hours - 12) * 15
        let up = Heavens.sin(Heavens.latitude) * Heavens.sin(sun.dec) + Heavens.cos(Heavens.latitude) * Heavens.cos(sun.dec) * Heavens.cos(angle)
        return asin(up) * 180 / .pi
    }

    /// 時計を hours 時間進めた時に、南に見える星座
    public func southern(after hours: Double = 0) -> String {
        let here = Heavens.wrap(turn + hours * 15.041)
        func gap(_ ra: Double) -> Double {
            let away = Heavens.wrap(ra - here)
            return min(away, 360 - away)
        }
        return Heavens.famous.min { gap($0.ra) < gap($1.ra) }?.name ?? ""
    }

    /// 地図の中の場所。まん中が北極星で、赤緯 -52° が端。赤経 0 が下。
    public static func place(_ spot: Spot, radius: CGFloat) -> CGSize {
        let far = distance(spot.dec) * Double(radius)
        return CGSize(width: -far * sin(spot.ra), height: far * cos(spot.ra))
    }

    /// まん中からの遠さ。端が 1。
    public static func distance(_ dec: Double) -> Double { min((90 - dec) / 142, 1) }

    // MARK: 計算

    private static func sin(_ degrees: Double) -> Double { Foundation.sin(degrees * .pi / 180) }
    private static func cos(_ degrees: Double) -> Double { Foundation.cos(degrees * .pi / 180) }

    /// 0 から 360 に直す
    private static func wrap(_ degrees: Double) -> Double { degrees - (degrees / 360).rounded(.down) * 360 }

    private static func sunLongitude(_ days: Double) -> Double {
        let far = 357.528 + 0.9856003 * days
        return wrap(280.46 + 0.9856474 * days + 1.915 * sin(far) + 0.02 * sin(2 * far))
    }

    /// 月の黄経と黄緯。大きい揺れだけを足す。
    private static func moonPlace(_ days: Double) -> (long: Double, lat: Double) {
        let near = 134.963 + 13.064993 * days, high = 93.272 + 13.22935 * days, from = 297.85 + 12.190749 * days, sun = 357.528 + 0.9856003 * days
        let main = 6.289 * sin(near) + 1.274 * sin(2 * from - near)
        let rest = 0.658 * sin(2 * from) - 0.186 * sin(sun)
        return (long: wrap(218.316 + 13.176396 * days + main + rest), lat: 5.128 * sin(high))
    }

    /// 黄道の上の場所を、赤道から計った場所に直す
    private static func spot(long: Double, lat: Double) -> Spot {
        let tilt = 23.4393
        let x = cos(long) * cos(lat)
        let y = sin(long) * cos(lat) * cos(tilt) - sin(lat) * sin(tilt)
        let z = sin(long) * cos(lat) * sin(tilt) + sin(lat) * cos(tilt)
        return Spot(ra: wrap(atan2(y, x) * 180 / .pi), dec: asin(min(max(z, -1), 1)) * 180 / .pi)
    }

    /// 黄道が通る星座と、その始まりの黄経
    private static func sign(at long: Double) -> String {
        let signs: [(name: String, start: Double)] = [
            ("うお座", 0), ("おひつじ座", 28.7), ("おうし座", 53.4), ("ふたご座", 90.1), ("かに座", 118), ("しし座", 138), ("おとめ座", 174),
            ("てんびん座", 217.8), ("さそり座", 241), ("へびつかい座", 247.6), ("いて座", 266.2), ("やぎ座", 299.7), ("みずがめ座", 327.5), ("うお座", 351.6),
        ]
        return signs.last { long >= $0.start }?.name ?? "うお座"
    }

    /// 南に見える時に、名前を出す星座
    private static let famous: [(name: String, ra: Double)] = [
        ("アンドロメダ座", 10), ("おひつじ座", 38), ("ペルセウス座", 54), ("おうし座", 68), ("オリオン座", 84), ("おおいぬ座", 104), ("ふたご座", 114), ("かに座", 130),
        ("しし座", 160), ("おおぐま座", 180), ("おとめ座", 201), ("うしかい座", 217), ("てんびん座", 230), ("さそり座", 250), ("へびつかい座", 262), ("いて座", 278),
        ("わし座", 296), ("はくちょう座", 309), ("みずがめ座", 334), ("ペガスス座", 348),
    ]

    /// 惑星の軌道。2000 年の値と、100 年に進む角度。
    private struct Orbit {
        /// 太陽からの遠さと、つぶれ方
        var size: Double
        var squash: Double
        var tilt: Double
        var place: Double
        /// 太陽にいちばん近い所と、北へ昇る所の向き
        var near: Double
        var rise: Double
        var speed: Double

        /// 太陽から見た場所
        func point(_ centuries: Double) -> (x: Double, y: Double, z: Double) {
            let mean = Heavens.wrap(place + speed * centuries - near) * .pi / 180
            var angle = mean
            for _ in 0..<8 { angle = mean + squash * Foundation.sin(angle) }
            let along = size * (Foundation.cos(angle) - squash), across = size * (1 - squash * squash).squareRoot() * Foundation.sin(angle)
            let turn = near - rise, a = Heavens.cos(turn), b = Heavens.sin(turn), c = Heavens.cos(rise), d = Heavens.sin(rise), e = Heavens.cos(tilt)
            let x = (a * c - b * d * e) * along + (-b * c - a * d * e) * across
            let y = (a * d + b * c * e) * along + (-b * d + a * c * e) * across
            let z = (b * along + a * across) * Heavens.sin(tilt)
            return (x: x, y: y, z: z)
        }

        static let earth = Orbit(size: 1.00000261, squash: 0.01671123, tilt: 0, place: 100.46457166, near: 102.93768193, rise: 0, speed: 35999.37244981)
        static let all: [(color: String, orbit: Orbit)] = [
            ("brassLight", Orbit(size: 0.38709927, squash: 0.20563593, tilt: 7.00497902, place: 252.2503235, near: 77.45779628, rise: 48.33076593, speed: 149472.67411175)),
            ("white", Orbit(size: 0.72333566, squash: 0.00677672, tilt: 3.39467605, place: 181.9790995, near: 131.60246718, rise: 76.67984255, speed: 58517.81538729)),
            ("mars", Orbit(size: 1.52371034, squash: 0.0933941, tilt: 1.84969142, place: -4.55343205, near: -23.94362959, rise: 49.55953891, speed: 19140.30268499)),
            ("sunLight", Orbit(size: 5.202887, squash: 0.04838624, tilt: 1.30439695, place: 34.39644051, near: 14.72847983, rise: 100.47390909, speed: 3034.74612775)),
            ("sun", Orbit(size: 9.53667594, squash: 0.05386179, tilt: 2.48599187, place: 49.95424423, near: 92.59887831, rise: 113.66242448, speed: 1222.49362201)),
        ]

        /// 地球から見た、水星、金星、火星、木星、土星
        static func planets(_ centuries: Double) -> [Planet] {
            let here = earth.point(centuries)
            return all.map { planet in
                let there = planet.orbit.point(centuries)
                let x = there.x - here.x, y = there.y - here.y, z = there.z - here.z
                let long = Heavens.wrap(atan2(y, x) * 180 / .pi), lat = atan2(z, hypot(x, y)) * 180 / .pi
                return Planet(color: planet.color, spot: Heavens.spot(long: long, lat: lat))
            }
        }
    }
}
