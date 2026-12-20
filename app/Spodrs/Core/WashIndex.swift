import Foundation

/// Wash index engine. Line-for-line port of handoff/package/code/server/washIndex.ts (spec §5).
/// Pure functions, no I/O. Verified by SpodrsTests/WashIndexTests against index-fixtures.json.
enum WashIndex {
    struct Hour: Codable, Hashable {
        var time: String          // "2026-04-18T09:00", local Europe/Riga
        var temp: Double
        var precipProb: Double
        var precipMm: Double
        var snowfallCm: Double
        var weatherCode: Int
        var gust: Double
        var cloud: Double
        var pollen: Double
    }

    struct HourIndex: Hashable { let time: String; let index: Int; let penalties: [Penalty] }

    enum Rules {
        static let rain24Factor = 0.45, rain48Factor = 0.2
        static let snowPenalty = 30, saltPenalty = 15, dayRainPenalty = 15
        static let frostMild = 10, frostHard = 20, windPenalty = 10
        static let windGustLimit = 10.0, pollenPenalty = 10, pollenHigh = 100.0
        static let heatPenalty = 5, heatTemp = 25.0, heatMaxCloud = 30.0
        static let saltTempMin = -5.0, saltTempMax = 3.0, wetMm = 0.1
        static let windowFirstHour = 9, windowLastHour = 18, bestWindowTolerance = 5
        static let snowCodes: Set<Int> = [56, 57, 66, 67, 71, 73, 75, 77, 85, 86]
        static let outdoorSelfServiceMinTemp = 2.0
    }

    /// Round half up: 4.5 → 5, 4.05 → 4 (each penalty on its own).
    static func r(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }
    static func clamp(_ x: Int) -> Int { max(1, min(100, x)) }
    static func hourOf(_ iso: String) -> Int { Int(iso.dropFirst(11).prefix(2)) ?? 0 }

    /// Formats like JS `${n}` for the penalty detail ("14", "1.5").
    static func js(_ x: Double) -> String {
        x == x.rounded() ? String(Int(x)) : String(x)
    }

    static func scoreHour(_ hours: [Hour], _ h: Int) -> HourIndex {
        let at = hours[h]
        func slice(_ a: Int, _ b: Int) -> ArraySlice<Hour> {
            let lo = max(0, h + a), hi = min(hours.count, h + b)
            return lo < hi ? hours[lo..<hi] : []
        }
        let next24 = slice(1, 25), next24to48 = slice(25, 49), next48 = slice(1, 49), past72 = slice(-72, 1)
        let dayStart = h - (hourOf(at.time) - Rules.windowFirstHour)
        let dayLen = Rules.windowLastHour - Rules.windowFirstHour + 1
        let washDay = hours[max(0, dayStart)..<max(max(0, dayStart), min(hours.count, dayStart + dayLen))]
        func mx(_ xs: ArraySlice<Hour>, _ f: (Hour) -> Double) -> Double { xs.reduce(0) { max($0, f($1)) } }

        var p: [Penalty] = []
        func add(_ id: String, _ value: Int, _ detail: String) { if value > 0 { p.append(Penalty(id: id, value: value, detail: detail)) } }

        let p24 = mx(next24) { $0.precipProb }
        add("rain24", r(p24 * Rules.rain24Factor), "\(js(p24))%")
        let p48 = mx(next24to48) { $0.precipProb }
        add("rain48", r(p48 * Rules.rain48Factor), "\(js(p48))%")
        let snow = next48.contains { $0.snowfallCm > 0 || Rules.snowCodes.contains($0.weatherCode) }
        add("snow", snow ? Rules.snowPenalty : 0, "")
        let salt = past72.contains { $0.temp >= Rules.saltTempMin && $0.temp <= Rules.saltTempMax && $0.precipMm >= Rules.wetMm }
        add("salt", salt ? Rules.saltPenalty : 0, "")
        let dayRain = washDay.contains { $0.precipMm >= Rules.wetMm }
        add("dayRain", dayRain ? Rules.dayRainPenalty : 0, "")
        add("frost", at.temp < -10 ? Rules.frostHard : at.temp < 0 ? Rules.frostMild : 0, js(at.temp))
        let gust = mx(next24) { $0.gust }
        add("wind", gust > Rules.windGustLimit ? Rules.windPenalty : 0, js(gust))
        let pol = mx(next24) { $0.pollen }
        add("pollen", pol >= Rules.pollenHigh ? Rules.pollenPenalty : 0, js(pol))
        add("heat", at.temp > Rules.heatTemp && at.cloud < Rules.heatMaxCloud ? Rules.heatPenalty : 0, "")

        return HourIndex(time: at.time, index: clamp(100 - p.reduce(0) { $0 + $1.value }), penalties: p)
    }

    /// Scores one calendar day (start hours 09:00–18:00); day index = best hour. nil if the day has no such hours.
    static func scoreDay(_ hours: [Hour], date: String, nowIndex: Int? = nil) -> DayIndex? {
        let idx = hours.indices.filter {
            hours[$0].time.hasPrefix(date) && (Rules.windowFirstHour...Rules.windowLastHour).contains(hourOf(hours[$0].time))
        }
        guard !idx.isEmpty else { return nil }
        let scored = idx.map { scoreHour(hours, $0) }
        var bi = 0
        for (i, x) in scored.enumerated() where x.index > scored[bi].index { bi = i }
        let best = scored[bi]
        var a = bi, z = bi
        while a > 0 && scored[a - 1].index >= best.index - Rules.bestWindowTolerance { a -= 1 }
        while z < scored.count - 1 && scored[z + 1].index >= best.index - Rules.bestWindowTolerance { z += 1 }
        let endHour = hourOf(scored[z].time) + 1
        let tier = Tier(index: best.index)
        let raining = nowIndex.map { hours[$0].precipMm >= Rules.wetMm } ?? false
        return DayIndex(
            date: date, index: best.index, tier: tier,
            bestWindow: .init(start: String(scored[a].time.dropFirst(11).prefix(5)), end: String(format: "%02d:00", endHour)),
            penalties: best.penalties,
            reasonKeys: reasonKeys(best.penalties, tier: tier, rainingNow: raining),
            saltyRoads: best.penalties.contains { $0.id == "salt" },
            tempAtBest: hours[idx[bi]].temp,
            hourly: scored.map { .init(time: $0.time, index: $0.index) })
    }

    static let order = ["rain24", "rain48", "snow", "salt", "dayRain", "frost", "wind", "pollen", "heat"]
    static let precip: Set<String> = ["rain24", "rain48", "snow", "dayRain"]

    static func reasonKeys(_ p: [Penalty], tier: Tier, rainingNow: Bool = false) -> [String] {
        let sorted = p.sorted {
            $0.value != $1.value ? $0.value > $1.value
                : (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99)
        }
        let first: String
        if rainingNow { first = "reason.rainingNow" }
        else if tier == .excellent || p.isEmpty { return ["reason.dry48"] }
        else { first = "reason.\(sorted[0].id)" }
        if let second = sorted.first(where: { !precip.contains($0.id) && $0.value >= 10 && "reason.\($0.id)" != first }) {
            return [first, "reason.\(second.id)"]
        }
        return [first]
    }
}
