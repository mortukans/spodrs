import SwiftUI

/// 07: switch days, hourly temperature and rain chance, deductions that add up to the score.
struct DayDetailScreen: View {
    @State var offset: Int
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    init(offset: Int) { _offset = State(initialValue: offset) }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "today.index", back: { dismiss() })
            if let bundle = model.bundle, let day = model.day(offset) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        PillSegments(items: model.days.indices.map { ($0, L("common.dayScore", Format.dayLabel($0), Int64(model.days[$0].index))) },
                                     selection: $offset)
                            .padding(.top, 4)

                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            Text(String(day.index)).font(.system(size: 92, weight: .semibold)).tracking(-4)
                                .contentTransition(.numericText())
                            Text("/ 100").font(.title2).foregroundStyle(Theme.muted)
                        }
                        .padding(.top, 28)
                        .accessibilityElement(children: .combine)
                        Text(LocalizedStringKey(day.tier.key)).font(.title2.bold())
                        Text(TodayCopy.reason(day, bundle: bundle, offset: offset)).foregroundStyle(Theme.muted).padding(.top, 2)

                        RowDivider().padding(.vertical, 22)

                        HStack {
                            Text("detail.best").font(.title3.bold())
                            Spacer()
                            Text(verbatim: "\(day.bestWindow.start)–\(day.bestWindow.end)").font(.headline).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                        HourlyChart(hours: bundle.dayHours(day.date), window: day.bestWindow)
                            .padding(.top, 18)
                        HStack {
                            Label("detail.temperature", systemImage: "cloud.sun").foregroundStyle(Theme.muted)
                            Spacer()
                            Label("detail.rain", systemImage: "drop").foregroundStyle(Theme.blue)
                        }
                        .font(.subheadline).padding(.top, 14)

                        RowDivider().padding(.vertical, 22)

                        Text(verbatim: L("detail.why", Int64(day.index))).font(.title2.bold()).padding(.bottom, 6)
                        DeductionRow(title: L("detail.start"), value: "100")
                        ForEach(day.penalties, id: \.id) { p in
                            RowDivider()
                            DeductionRow(title: L("factor.\(p.id)"), value: "−\(p.value)")
                        }
                        RowDivider()
                        DeductionRow(title: L("detail.result"), value: String(day.index), bold: true)

                        if !(model.advice(offset)?.recommendWash ?? true) {
                            Text("detail.fallback").font(.headline).padding(.top, 24)
                            Text("today.fallback.body").foregroundStyle(Theme.muted).padding(.top, 4)
                        }
                        PrimaryButton(title: offset == 0 ? "place.today" : offset == 1 ? "place.tomorrow" : "place.after", systemImage: "map") {
                            dismiss()
                            model.openMap(day: offset)
                        }
                        .padding(.top, 28)
                    }
                    .padding(.horizontal, Theme.inset).padding(.bottom, 30)
                }
                .animation(.easeOut(duration: Theme.selection), value: offset)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }
}

struct DeductionRow: View {
    let title: String
    let value: String
    var bold = false
    var body: some View {
        HStack {
            Text(title).font(bold ? .body.weight(.semibold) : .body)
            Spacer()
            Text(value).font(bold ? .headline : .body).monospacedDigit()
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

/// Temperature line with point labels, hour axis and rain chance row. Best window shaded (end exclusive).
struct HourlyChart: View {
    let hours: [WashIndex.Hour]
    let window: DayIndex.Window
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var drawn = false

    var body: some View {
        let temps = hours.map(\.temp)
        let lo = (temps.min() ?? 0) - 1, hi = (temps.max() ?? 1) + 1
        let startH = hours.first?.time ?? window.start
        let ws = Int(window.start.prefix(2)) ?? 0, we = Int(window.end.prefix(2)) ?? 0
        GeometryReader { g in
            let n = max(hours.count, 1)
            let step = g.size.width / CGFloat(n)
            let chartTop: CGFloat = 30, chartH: CGFloat = 70
            let y: (Double) -> CGFloat = { t in chartTop + chartH * CGFloat(1 - (t - lo) / max(hi - lo, 1)) }
            let x: (Int) -> CGFloat = { i in step * (CGFloat(i) + 0.5) }
            ZStack(alignment: .topLeading) {
                // best window
                if let a = hours.firstIndex(where: { WashIndex.hourOf($0.time) == ws }) {
                    let b = hours.lastIndex(where: { WashIndex.hourOf($0.time) < we }) ?? a
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.soft)
                        .frame(width: step * CGFloat(b - a + 1), height: g.size.height)
                        .offset(x: step * CGFloat(a))
                }
                Path { p in
                    for (i, h) in hours.enumerated() {
                        let pt = CGPoint(x: x(i), y: y(h.temp))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                .trim(from: 0, to: drawn || reduce ? 1 : 0)
                .stroke(Theme.blue, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                ForEach(Array(hours.enumerated()), id: \.offset) { i, h in
                    Circle().fill(Theme.paper).overlay(Circle().stroke(Theme.blue, lineWidth: 2))
                        .frame(width: 9, height: 9).position(x: x(i), y: y(h.temp))
                    Text(verbatim: "\(Int(h.temp.rounded()))°").font(.caption.weight(.semibold))
                        .position(x: x(i), y: y(h.temp) - 16)
                    Text(String(WashIndex.hourOf(h.time))).font(.footnote).foregroundStyle(Theme.muted)
                        .position(x: x(i), y: chartTop + chartH + 24)
                    Text(verbatim: "\(Int(h.precipProb))%").font(.caption).foregroundStyle(Theme.blue)
                        .position(x: x(i), y: chartTop + chartH + 48)
                }
            }
            .accessibilityElement(children: .ignore)
        }
        .frame(height: 170)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("detail.chart"))
        .overlay {
            // VoiceOver: one element per hour
            HStack(spacing: 0) {
                ForEach(hours, id: \.time) { h in
                    Color.clear.accessibilityElement()
                        .accessibilityLabel(Text(verbatim: "\(WashIndex.hourOf(h.time)):00, \(Format.degrees(h.temp)), \(L("detail.rain")) \(Int(h.precipProb))%"))
                }
            }
        }
        .onAppear { withAnimation(.easeOut(duration: Theme.forecastFill)) { drawn = true } }
        .id(startH)
    }
}

// MARK: 31 Guide

struct GuideScreen: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "guide.title", back: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("guide.read").font(.title.bold()).padding(.top, 8)
                    Text("guide.body").foregroundStyle(Theme.muted).padding(.top, 8)
                    VStack(spacing: 0) {
                        GuideTier(range: "80–100", tier: .excellent)
                        RowDivider()
                        GuideTier(range: "60–79", tier: .good)
                        RowDivider()
                        GuideTier(range: "40–59", tier: .mid)
                        RowDivider()
                        GuideTier(range: "1–39", tier: .poor)
                    }
                    .padding(.top, 18)
                    Text("guide.note").font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 18)
                    Text("settings.attribution").font(.footnote).foregroundStyle(Theme.muted).padding(.top, 18)
                    PrimaryButton(title: "guide.done") { dismiss() }.padding(.top, 24)
                }
                .padding(.horizontal, Theme.inset).padding(.bottom, 24)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }
}

struct GuideTier: View {
    let range: String
    let tier: Tier
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 4).fill(tier.fill).frame(width: 8, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(tier.key)).font(.body.weight(.semibold))
                Text(verbatim: range).font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit()
            }
            Spacer()
            Text(LocalizedStringKey(tier.shortKey)).font(.subheadline).foregroundStyle(tier.fill)
        }
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }
}
