import Foundation

/// On-phone replacement for the server's `compute-index` (spec §5.1): Open-Meteo forecast with
/// past_days=3 plus air-quality pollen, scored with WashIndex for today, tomorrow and the day after.
struct ForecastBundle: Codable, Equatable {
    var response: IndexResponse
    var hours: [WashIndex.Hour]
    var latitude: Double
    var longitude: Double
    var savedAt: Date

    /// The same saved hours scored again for `now`: after midnight yesterday's "tomorrow" becomes today, and
    /// the current temperature and "raining now" follow the clock. nil when the hours no longer reach far enough.
    func current(now: Date = Date()) -> ForecastBundle? {
        try? ForecastService.bundle(hours: hours, cellId: response.cellId, lat: latitude, lon: longitude, now: now, savedAt: savedAt)
    }

    func snowing(at now: Date) -> Bool {
        let key = ForecastService.hourString(now)
        return hours.first { $0.time == key }.map(Weather.isSnow) ?? false
    }

    /// Hours 09…18 of a day (for the chart on screen 07).
    func dayHours(_ date: String) -> [WashIndex.Hour] {
        hours.filter { $0.time.hasPrefix(date) && (9...18).contains(WashIndex.hourOf($0.time)) }
    }

    /// SF Symbol + label key for a day (most severe weather during 09–18).
    func weather(for date: String) -> (symbol: String, labelKey: String) {
        Weather.summary(dayHours(date))
    }
}

extension IndexResponse: Equatable {
    static func == (a: IndexResponse, b: IndexResponse) -> Bool {
        a.cellId == b.cellId && a.updatedAt == b.updatedAt && a.days == b.days
    }
}

enum Weather {
    static func isSnow(_ h: WashIndex.Hour) -> Bool { h.snowfallCm > 0 || WashIndex.Rules.snowCodes.contains(h.weatherCode) }

    static func summary(_ hours: [WashIndex.Hour]) -> (symbol: String, labelKey: String) {
        guard !hours.isEmpty else { return ("cloud", "weather.cloud") }
        if hours.contains(where: isSnow) {
            return ("cloud.snow", "weather.snow")
        }
        if hours.contains(where: { $0.precipMm >= 0.1 || (51...67).contains($0.weatherCode) || (80...82).contains($0.weatherCode) }) {
            return ("cloud.rain", "weather.rain")
        }
        let cloud = hours.map(\.cloud).reduce(0, +) / Double(hours.count)
        if cloud < 30 { return ("sun.max", "weather.sun") }
        if cloud < 70 { return ("cloud.sun", "weather.cloudSun") }
        return ("cloud", "weather.cloud")
    }
}

enum ForecastError: Error { case network, decoding, empty }

struct ForecastService {
    static let riga = TimeZone(identifier: "Europe/Riga")!
    var session: URLSession = .shared
    /// Tests and screenshot runs give the hours directly instead of asking Open-Meteo.
    var stub: ((_ cell: String, _ now: Date) async throws -> [WashIndex.Hour])?

    /// Weather grid cell (spec §8): floor(lat/0.1)_floor(lon/0.15); the forecast is taken at its centre.
    static func cell(lat: Double, lon: Double) -> (id: String, lat: Double, lon: Double) {
        let a = Int((lat / 0.1).rounded(.down)), b = Int((lon / 0.15).rounded(.down))
        return ("\(a)_\(b)", (Double(a) + 0.5) * 0.1, (Double(b) + 0.5) * 0.15)
    }

    static func dayString(_ date: Date, offset: Int = 0) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = riga
        let d = cal.date(byAdding: .day, value: offset, to: date) ?? date
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 00:00 in Riga, `offset` days from `date`.
    static func midnight(_ date: Date, offset: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = riga
        let start = cal.startOfDay(for: date)
        return cal.date(byAdding: .day, value: offset, to: start) ?? start
    }

    static func hourString(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = riga
        let c = cal.dateComponents([.year, .month, .day, .hour], from: date)
        return String(format: "%04d-%02d-%02dT%02d:00", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0)
    }

    func fetch(lat: Double, lon: Double, now: Date = Date()) async throws -> ForecastBundle {
        let cell = Self.cell(lat: lat, lon: lon)
        if let stub { return try await Self.bundle(hours: stub(cell.id, now), cellId: cell.id, lat: cell.lat, lon: cell.lon, now: now) }
        var weather = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        weather.queryItems = [
            .init(name: "latitude", value: String(format: "%.3f", cell.lat)),
            .init(name: "longitude", value: String(format: "%.3f", cell.lon)),
            .init(name: "hourly", value: "temperature_2m,precipitation_probability,precipitation,snowfall,weather_code,wind_gusts_10m,cloud_cover"),
            .init(name: "past_days", value: "3"), .init(name: "forecast_days", value: "5"),
            .init(name: "wind_speed_unit", value: "ms"), .init(name: "timezone", value: "Europe/Riga"),
        ]
        var air = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        air.queryItems = [
            .init(name: "latitude", value: String(format: "%.3f", cell.lat)),
            .init(name: "longitude", value: String(format: "%.3f", cell.lon)),
            .init(name: "hourly", value: "alder_pollen,birch_pollen,grass_pollen"),
            .init(name: "past_days", value: "3"), .init(name: "forecast_days", value: "5"),
            .init(name: "timezone", value: "Europe/Riga"),
        ]
        async let w = load(weather.url!)
        async let p = try? load(air.url!)   // pollen is optional (penalty 0 when missing)
        let wData = try await w
        let pData = await p

        let hours = try Self.parse(weather: wData, pollen: pData)
        guard !hours.isEmpty else { throw ForecastError.empty }
        return try Self.bundle(hours: hours, cellId: cell.id, lat: cell.lat, lon: cell.lon, now: now)
    }

    private func load(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Spodrs-iOS", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ForecastError.network }
            return data
        } catch let e as ForecastError { throw e } catch { throw ForecastError.network }
    }

    // MARK: parsing (internal for tests)

    private struct OMWeather: Decodable {
        struct H: Decodable {
            let time: [String]
            let temperature_2m: [Double?]
            let precipitation_probability: [Double?]?
            let precipitation: [Double?]
            let snowfall: [Double?]?
            let weather_code: [Int?]?
            let wind_gusts_10m: [Double?]?
            let cloud_cover: [Double?]?
        }
        let hourly: H
    }
    private struct OMAir: Decodable {
        struct H: Decodable {
            let time: [String]
            let alder_pollen: [Double?]?
            let birch_pollen: [Double?]?
            let grass_pollen: [Double?]?
        }
        let hourly: H
    }

    static func parse(weather: Data, pollen: Data?) throws -> [WashIndex.Hour] {
        guard let w = try? JSONDecoder().decode(OMWeather.self, from: weather) else { throw ForecastError.decoding }
        var pollenAt: [String: Double] = [:]
        if let pollen, let a = try? JSONDecoder().decode(OMAir.self, from: pollen) {
            for (i, t) in a.hourly.time.enumerated() {
                let v = [a.hourly.alder_pollen, a.hourly.birch_pollen, a.hourly.grass_pollen]
                    .compactMap { $0?[safe: i] ?? nil }.max() ?? 0
                pollenAt[t] = v
            }
        }
        let h = w.hourly
        var out: [WashIndex.Hour] = []
        for (i, t) in h.time.enumerated() {
            guard let temp = h.temperature_2m[safe: i] ?? nil else { continue }
            out.append(.init(
                time: t, temp: temp,
                precipProb: (h.precipitation_probability?[safe: i] ?? nil) ?? 0,
                precipMm: (h.precipitation[safe: i] ?? nil) ?? 0,
                snowfallCm: (h.snowfall?[safe: i] ?? nil) ?? 0,
                weatherCode: (h.weather_code?[safe: i] ?? nil) ?? 0,
                gust: (h.wind_gusts_10m?[safe: i] ?? nil) ?? 0,
                cloud: (h.cloud_cover?[safe: i] ?? nil) ?? 0,
                pollen: pollenAt[t] ?? 0))
        }
        return out
    }

    static func bundle(hours: [WashIndex.Hour], cellId: String, lat: Double, lon: Double, now: Date, savedAt: Date? = nil) throws -> ForecastBundle {
        let nowKey = hourString(now)
        let nowIndex = hours.firstIndex { $0.time == nowKey }
        // A day counts only while the hours reach 48 h past its last start hour (spec §5.2). Without this an old
        // forecast would score too high: missing hours look dry.
        let days = (0..<3).filter { covers(hours, dayString(now, offset: $0)) }.compactMap { WashIndex.scoreDay(hours, date: dayString(now, offset: $0), nowIndex: $0 == 0 ? nowIndex : nil) }
        guard !days.isEmpty else { throw ForecastError.empty }
        let current = nowIndex.map { hours[$0] }
        let response = IndexResponse(
            cellId: cellId, updatedAt: savedAt ?? now,
            rainingNow: (current?.precipMm ?? 0) >= WashIndex.Rules.wetMm,
            currentTemp: current?.temp ?? days[0].tempAtBest,
            days: days)
        return ForecastBundle(response: response, hours: hours, latitude: lat, longitude: lon, savedAt: savedAt ?? now)
    }

    private static func covers(_ hours: [WashIndex.Hour], _ date: String) -> Bool {
        guard let last = hours.lastIndex(where: { $0.time.hasPrefix(date) && WashIndex.hourOf($0.time) <= WashIndex.Rules.windowLastHour }) else { return false }
        return last + 48 < hours.count
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Last good forecast on disk: shown offline (screen 21) and read by alert scheduling.
enum ForecastCache {
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("forecast.json")
    }
    static func load() -> ForecastBundle? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ForecastBundle.self, from: d)
    }
    static func save(_ b: ForecastBundle) {
        if let d = try? JSONEncoder().encode(b) { try? d.write(to: url, options: .atomic) }
    }
    static func clear() { try? FileManager.default.removeItem(at: url) }
}
