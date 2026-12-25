import WidgetKit
import SwiftUI
#if SPODRS_TESTS
@testable import Spodrs
#endif

// MARK: - Views

/// One widget's content, without the widget background.
struct IndexContent: View {
    let share: WidgetShare?
    let now: Date
    let medium: Bool

    var body: some View {
        Group {
            if let share, let today = share.current(now: now).first {
                if medium { MediumIndex(share: share, today: today, now: now) }
                else { SmallIndex(share: share, today: today, now: now) }
            } else {
                EmptyIndex()
            }
        }
        .foregroundStyle(Theme.ink)
    }
}

/// Header: place name and today's weather symbol.
private struct PlaceLine: View {
    let share: WidgetShare
    let showSymbol: Bool
    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: share.label).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            if showSymbol, let s = share.symbol {
                Image(systemName: s).font(.subheadline).accessibilityHidden(true)
            }
        }
    }
}

private struct ScoreText: View {
    let score: Int
    let size: CGFloat
    var body: some View {
        Text(verbatim: String(score))
            .font(.system(size: size, weight: .medium))
            .tracking(-size * 0.04)
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .widgetAccentable()
    }
}

/// The magnitude bar keeps the score readable when the system tints the widget.
private struct ScoreBar: View {
    let score: Int
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.muted.opacity(0.25))
                Capsule().fill(Tier(index: score).fill)
                    .frame(width: max(6, geo.size.width * CGFloat(min(max(score, 0), 100)) / 100))
                    .widgetAccentable()
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private func bestLine(_ share: WidgetShare, today: WidgetShare.Day) -> String? {
    guard today.date == share.days.first?.date, let a = share.bestStart, let b = share.bestEnd else { return nil }
    return L("widget.best", hourOnly(a), hourOnly(b))
}

private func hourOnly(_ hhmm: String) -> String { String(Int(hhmm.prefix(2)) ?? 0) }

private struct SmallIndex: View {
    let share: WidgetShare
    let today: WidgetShare.Day
    let now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlaceLine(share: share, showSymbol: today.date == share.days.first?.date)
            Spacer(minLength: 0)
            ScoreText(score: today.index, size: 50)
            Text(verbatim: L(Tier(index: today.index).shortKey)).font(.subheadline).lineLimit(1)
            Spacer(minLength: 8)
            ScoreBar(score: today.index)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(share.label), \(L("today.index")) \(today.index), \(L(Tier(index: today.index).key))"))
    }
}

private struct MediumIndex: View {
    let share: WidgetShare
    let today: WidgetShare.Day
    let now: Date
    var body: some View {
        let days = Array(share.current(now: now).prefix(3))
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: share.label).font(.subheadline.weight(.semibold)).lineLimit(1)
                ScoreText(score: today.index, size: 50)
                Text(verbatim: bestLine(share, today: today) ?? L(Tier(index: today.index).shortKey))
                    .font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 10) {
                ForEach(days.indices, id: \.self) { i in
                    HStack {
                        Text(verbatim: L(i == 0 ? "day.today" : i == 1 ? "day.tomorrow" : "day.after"))
                        Spacer(minLength: 8)
                        Text(verbatim: String(days[i].index)).fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
            .frame(maxWidth: 150)
        }
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            // Strip in today's tier colour along the bottom edge (design 24).
            Rectangle().fill(Tier(index: today.index).fill)
                .frame(height: 6)
                .padding(.horizontal, -40).padding(.bottom, -16)
                .widgetAccentable()
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: days.enumerated().map { i, d in
            "\(L(i == 0 ? "day.today" : i == 1 ? "day.tomorrow" : "day.after")) \(d.index)"
        }.joined(separator: ", ")))
    }
}

private struct EmptyIndex: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "drop.fill").font(.title2).foregroundStyle(Theme.blue).widgetAccentable()
            Spacer(minLength: 0)
            Text(verbatim: L("widget.empty")).font(.subheadline.weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
