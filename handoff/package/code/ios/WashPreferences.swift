import SwiftUI

/// Add alongside Models.swift and its Tier dependency from Reference/code/ios.
/// Empty methods means any method. Distance is a straight-line search radius.
struct WashPreferences: Codable, Equatable {
    var methods: Set<WashType> = []
    var radiusKm: Int? = nil
    var openNow = false
    var underbody = false
    var manualCity: String? = nil
    var alerts = false
    var minimumScore = 75
    var reminderHour = 19
    var reminderMinute = 0
    var completed = false

    func matches(_ place: WashLocation, advice: Advice, isOpen: Bool, isToday: Bool) -> Bool {
        if isToday && openNow && !isOpen { return false }
        if let radiusKm {
            guard let metres = place.distanceM, metres <= Double(radiusKm) * 1000 else { return false }
        }
        if (underbody || !advice.recommendWash) && !place.services.contains(.underbody) {
            return false
        }
        return place.offers.contains { offer in
            (methods.isEmpty || methods.contains(offer.type)) && advice.allows(offer)
        }
    }
}

@MainActor
final class WashSetup: ObservableObject {
    @Published private(set) var current: WashPreferences
    @Published var draft: WashPreferences
    private let store: UserDefaults
    private let key = "spodrs.setup.v2"

    init(store: UserDefaults = .standard) {
        self.store = store
        let restored = store.data(forKey: "spodrs.setup.v2").flatMap {
            try? JSONDecoder().decode(WashPreferences.self, from: $0)
        } ?? WashPreferences()
        current = restored
        draft = restored
    }

    func begin() { draft = current }

    func finish() throws {
        var next = draft
        next.completed = true
        let data = try JSONEncoder().encode(next)
        store.set(data, forKey: key)
        current = next
        draft = next
    }

    func resetFiltersAndAlerts() throws {
        draft = WashPreferences()
        draft.manualCity = current.manualCity
        try finish()
    }
}

struct SetupStepProgress: View {
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...5, id: \.self) { i in
                Capsule().fill(.primary.opacity(0.10))
                    .overlay {
                        Capsule().fill(.primary)
                            .scaleEffect(x: i <= step ? 1 : 0, y: 1, anchor: .leading)
                    }
            }
        }
        .frame(width: 146, height: 4)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String.localizedStringWithFormat(
            NSLocalizedString("common.step", comment: ""), Int64(step))))
    }
}
