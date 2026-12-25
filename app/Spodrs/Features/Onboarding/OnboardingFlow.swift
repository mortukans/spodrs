import SwiftUI
import MapKit

/// First run (spec §4): 01 → 26 → 27 → 02 → 03 → 28 → Today. Changes stay in `WashSetup.draft`
/// until 28 confirms. Skip goes straight to Today.
struct OnboardingFlow: View {
    enum Step: Int { case welcome, methods, distance, location, alerts, review }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var setup: WashSetup
    @State private var step: Step = .welcome
    @State private var forward = true
    @State private var citySheet = false
    @State private var deniedSheet = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ZStack {
            switch step {
            case .welcome: WelcomeStep(start: { go(.methods) }, skip: skip).transition(move)
            case .methods: MethodsStep(next: { go(.distance) }, back: { go(.welcome) }).transition(move)
            case .distance: DistanceStep(next: { go(.location) }, back: { go(.methods) }).transition(move)
            case .location:
                LocationStep(next: { if step == .location { go(.alerts) } }, back: { go(.distance) },
                             chooseCity: { citySheet = true }, denied: { if step == .location { deniedSheet = true } }).transition(move)
            case .alerts: AlertsStep(next: { go(.review) }, back: { go(.location) }).transition(move)
            case .review: ReviewStep(edit: { go($0) }, back: { go(.alerts) }, finish: finish).transition(move)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .onAppear { setup.begin() }
        .sheet(isPresented: $citySheet) {
            CityScreen { city in
                model.choose(city); citySheet = false
                if step == .location { go(.alerts) }
            }
        }
        .sheet(isPresented: $deniedSheet) {
            LocationDeniedScreen(chooseCity: { deniedSheet = false; citySheet = true })
        }
    }

    private var move: AnyTransition {
        reduce ? .opacity : .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(_ s: Step) {
        forward = s.rawValue > step.rawValue
        withAnimation(reduce ? nil : .easeInOut(duration: Theme.onboarding)) { step = s }
    }

    private func skip() {
        if model.point == nil { model.choose(City.all[0]) }
        finish()
    }

    private func finish() {
        if model.point == nil { model.choose(City.all[0]) }
        model.showOnboardingAgain = false
        model.saveSetup()
        model.tab = .today
    }
}

// MARK: 01 Welcome

struct WelcomeStep: View {
    let start: () -> Void
    let skip: () -> Void
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { g in
                Image("intro").resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height).clipped()
                    .scaleEffect(shown || reduce ? 1 : 1.06)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Image("mark").renderingMode(.template).resizable().scaledToFit().frame(width: 24, height: 28)
                        Text("common.app").font(.title2.bold())
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("ob.skip", action: skip).font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .padding(.top, 8)
                Spacer()
                VStack(alignment: .leading, spacing: 14) {
                    Text("ob1.title").font(.system(size: 45, weight: .bold)).tracking(-1)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("ob1.body").font(.body).opacity(0.85)
                }
                .opacity(shown || reduce ? 1 : 0).offset(y: shown || reduce ? 0 : 16)
                PrimaryButton(title: "ob1.start", trailingArrow: true, inverted: true, action: start)
                    .padding(.top, 32).padding(.bottom, 12)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.inset)
        }
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { shown = true } }
    }
}

// MARK: 26 Methods (1/5)

struct MethodsStep: View {
    let next: () -> Void
    let back: () -> Void
    @EnvironmentObject private var setup: WashSetup

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(step: 1, back: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    StepTitle(title: "methods.title", text: "methods.body")
                    TypeCheckRow(title: L("filter.all"), photo: "photo_all", checked: setup.draft.methods.isEmpty, bold: true) {
                        setup.draft.methods = []
                    }
                    ForEach(WashType.onboardingOrder) { t in
                        RowDivider()
                        TypeCheckRow(title: L(t.titleKey), photo: t.photoAsset, checked: setup.draft.methods.contains(t)) {
                            if setup.draft.methods.contains(t) { setup.draft.methods.remove(t) } else { setup.draft.methods.insert(t) }
                            if setup.draft.methods.count == WashType.allCases.count { setup.draft.methods = [] }
                        }
                    }
                }
                .padding(.horizontal, Theme.inset)
            }
            PrimaryButton(title: "ob.continue", action: next).padding(.horizontal, Theme.inset).padding(.vertical, 12)
        }
    }
}

extension WashType {
    /// Order used in onboarding (26) and filters (11).
    static let onboardingOrder: [WashType] = [.selfService, .touchless, .tunnel, .portal, .hand, .detailing, .mobile]
}

struct StepTitle: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 30, weight: .bold)).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            Text(text).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 18).padding(.bottom, 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: 27 Distance (2/5)

struct DistanceStep: View {
    let next: () -> Void
    let back: () -> Void
    @EnvironmentObject private var setup: WashSetup
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(step: 2, back: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    StepTitle(title: "distance.title", text: "distance.body")
                    RadiusPreview(radiusKm: setup.draft.radiusKm, center: model.coordinate ?? CLLocationCoordinate2D(latitude: 56.9496, longitude: 24.1052))
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    RadiusPicker(radius: $setup.draft.radiusKm).padding(.top, 14)
                    Text("distance.only").font(.title3.bold()).padding(.top, 28).padding(.bottom, 4)
                    Toggle("distance.open", isOn: $setup.draft.openNow).frame(minHeight: 56).tint(Theme.green)
                    RowDivider()
                    Toggle(L("chip.underbody").sentenceCased, isOn: $setup.draft.underbody).frame(minHeight: 56).tint(Theme.green)
                    Text("distance.note").font(.footnote).foregroundStyle(Theme.muted).padding(.top, 18)
                }
                .padding(.horizontal, Theme.inset)
            }
            PrimaryButton(title: "ob.continue", action: next).padding(.horizontal, Theme.inset).padding(.vertical, 12)
        }
    }
}

struct RadiusPicker: View {
    @Binding var radius: Int?
    var body: some View {
        PillSegments(items: [(5, "5 km"), (10, "10 km"), (25, "25 km"), (0, L("common.all"))],
                     selection: Binding(get: { radius ?? 0 }, set: { radius = $0 == 0 ? nil : $0 }))
    }
}

struct RadiusPreview: View {
    let radiusKm: Int?
    let center: CLLocationCoordinate2D
    var body: some View {
        let km = Double(radiusKm ?? 25)
        let span = km / 111 * 2.6
        Map(position: .constant(.region(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * 1.8)))),
            interactionModes: []) {
            if radiusKm != nil {
                MapCircle(center: center, radius: km * 1000).foregroundStyle(Theme.blue.opacity(0.15)).stroke(Theme.blue, lineWidth: 1.5)
            }
            Annotation("", coordinate: center) {
                Circle().fill(Theme.rgb(0x1a73e8)).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2.5))
            }
        }
        .overlay(alignment: .bottom) {
            Text(radiusKm.map { L("distance.limit", Int64($0)) } ?? L("distance.any"))
                .font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule()).padding(.bottom, 10)
        }
        .accessibilityHidden(true)
    }
}

// MARK: 02 Location (3/5)

struct LocationStep: View {
    let next: () -> Void
    let back: () -> Void
    let chooseCity: () -> Void
    let denied: () -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var places: PlaceStore
    @State private var busy = false

    private let riga = CLLocationCoordinate2D(latitude: 56.9620, longitude: 24.1500)

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Map(initialPosition: .region(MKCoordinateRegion(center: riga, span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.1))),
                    interactionModes: []) {
                    ForEach(places.all.filter { abs($0.latitude - riga.latitude) < 0.04 && abs($0.longitude - riga.longitude) < 0.07 }.prefix(12)) { l in
                        Annotation("", coordinate: l.coordinate) { WashPin(type: l.offers.first?.type ?? .portal) }
                    }
                    MapCircle(center: riga, radius: 900).foregroundStyle(Theme.blue.opacity(0.35))
                    Annotation("", coordinate: riga) {
                        Circle().fill(Theme.rgb(0x1a73e8)).frame(width: 16, height: 16).overlay(Circle().stroke(.white, lineWidth: 3))
                    }
                }
                .ignoresSafeArea(edges: .top)
                .accessibilityHidden(true)
                StepHeader(step: 3, back: back, onMap: true)
                    .background(alignment: .center) { Capsule().fill(.regularMaterial).frame(width: 170, height: 34) }
            }
            .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 0) {
                StepTitle(title: "ob2.title", text: "ob2.body")
                RowDivider()
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "checkmark.shield").font(.title3).foregroundStyle(Theme.muted)
                    Text("ob2.privacy").font(.subheadline).foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 16)
                PrimaryButton(title: "ob2.cta", systemImage: "location") {
                    busy = true
                    Task {
                        let ok = await model.useGPS()
                        busy = false
                        if ok == true { next() } else if ok == false { denied() }   // nil: a city was chosen meanwhile
                    }
                }
                .disabled(busy)
                .overlay { if busy { ProgressView().tint(Theme.paper) } }
                Button("ob2.alt", action: chooseCity).foregroundStyle(Theme.link)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .padding(.horizontal, Theme.inset)
            .padding(.bottom, 8)
            .background(Theme.paper, in: UnevenRoundedRectangle(topLeadingRadius: Theme.panelRadius, topTrailingRadius: Theme.panelRadius, style: .continuous))
            .padding(.top, -Theme.panelRadius)
        }
    }
}

// MARK: 03 Alerts (4/5)

struct AlertsStep: View {
    let next: () -> Void
    let back: () -> Void
    @EnvironmentObject private var setup: WashSetup
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(step: 4, back: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    StepTitle(title: "ob3.title", text: "ob3.body")
                    AlertPreviewCard(city: model.cityLabel, time: setup.draft.reminderHour, minute: setup.draft.reminderMinute)
                    AlertControls(prefs: $setup.draft).padding(.top, 18)
                }
                .padding(.horizontal, Theme.inset)
            }
            VStack(spacing: 4) {
                if setup.draft.alerts {
                    PrimaryButton(title: "ob.continue", action: next)
                    Button("ob3.disable") { setup.draft.alerts = false }.foregroundStyle(Theme.link).frame(minHeight: 44)
                } else {
                    PrimaryButton(title: "ob3.cta", systemImage: "bell") {
                        Task {
                            setup.draft.alerts = await AlertScheduler.requestPermission()
                            next()
                        }
                    }
                    Button("ob3.alt") { setup.draft.alerts = false; next() }.foregroundStyle(Theme.link).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, 8)
        }
    }
}

/// Lock-screen style preview of tomorrow's alert over the clear scene (03, 24).
struct AlertPreviewCard: View {
    let city: String
    let time: Int
    let minute: Int
    var body: some View {
        let text = WashCopy.tomorrow(score: 78, city: city.components(separatedBy: ",").first ?? city, start: "12", end: "16")
        ZStack {
            Color.clear.overlay { Image("car").resizable().scaledToFill() }.clipped()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image("mark").renderingMode(.template).resizable().scaledToFit().frame(width: 14, height: 16)
                    Text("common.app").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%02d:%02d", time, minute)).font(.footnote).foregroundStyle(Theme.mutedLight)
                }
                Text(text.title).font(.subheadline.weight(.semibold))
                Text(text.body).font(.footnote)
            }
            .foregroundStyle(Theme.inkLight)
            .padding(14)
            .background(.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(text.title). \(text.body)"))
    }
}

/// Time (24 h in Latvian) and minimum score 60–100 (default 19:00, 75).
struct AlertControls: View {
    @Binding var prefs: WashPreferences
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("ob3.time")
                Spacer()
                DatePicker("ob3.time", selection: Binding(get: {
                    Calendar.current.date(bySettingHour: prefs.reminderHour, minute: prefs.reminderMinute, second: 0, of: Date()) ?? Date()
                }, set: { d in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                    prefs.reminderHour = c.hour ?? 19; prefs.reminderMinute = c.minute ?? 0
                }), displayedComponents: .hourAndMinute)
                .labelsHidden()
            }
            .frame(minHeight: 56)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("ob3.minimum")
                    Spacer()
                    Text(String(prefs.minimumScore)).font(.headline).monospacedDigit()
                }
                Slider(value: Binding(get: { Double(prefs.minimumScore) }, set: { prefs.minimumScore = Int($0.rounded()) }),
                       in: 60...100, step: 1)
                    .tint(Theme.blue)
                    .accessibilityLabel(Text("ob3.minimum"))
                HStack { Text("60"); Spacer(); Text("100") }.font(.footnote).foregroundStyle(Theme.muted)
            }
            .padding(.top, 12)
        }
    }
}

// MARK: 28 Review (5/5) and 28b

struct ReviewStep: View {
    let edit: (OnboardingFlow.Step) -> Void
    let back: () -> Void
    let finish: () -> Void
    @EnvironmentObject private var setup: WashSetup
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let count = model.matchCount(setup.draft)
        VStack(spacing: 0) {
            StepHeader(step: 5, back: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    StepTitle(title: "review.title", text: "review.body")
                    NavRow(icon: "drop", title: L("review.methods"), subtitle: Summary.methods(setup.draft)) { edit(.methods) }
                    RowDivider()
                    NavRow(icon: "point.topleft.down.to.point.bottomright.curvepath", title: L("review.range"), subtitle: Summary.range(setup.draft)) { edit(.distance) }
                    RowDivider()
                    NavRow(icon: "mappin.and.ellipse", title: L("settings.location"), subtitle: model.cityLabel) { edit(.location) }
                    RowDivider()
                    NavRow(icon: "bell", title: L("settings.push"), subtitle: Summary.alerts(setup.draft)) { edit(.alerts) }
                    RowDivider()
                    if model.bundle == nil || count > 0 {
                        if model.bundle != nil {
                            Label { Text(verbatim: WashCopy.matches(count)) } icon: { Image(systemName: "checkmark.circle") }
                                .foregroundStyle(Theme.green).font(.body.weight(.medium)).padding(.top, 18)
                        }
                    } else {
                        // 28b: nothing matches today
                        VStack(alignment: .leading, spacing: 8) {
                            Label { Text(verbatim: WashCopy.matches(0)) } icon: { Image(systemName: "exclamationmark.circle") }
                                .foregroundStyle(Tier.mid.fill).font(.body.weight(.medium))
                            Text("review.change").font(.subheadline).foregroundStyle(Theme.muted)
                            Button("review.broaden") {
                                setup.draft.methods = []; setup.draft.radiusKm = nil; setup.draft.openNow = false; setup.draft.underbody = false
                            }
                            .foregroundStyle(Theme.link).frame(minHeight: 44)
                        }
                        .padding(.top, 18)
                    }
                }
                .padding(.horizontal, Theme.inset)
            }
            PrimaryButton(title: "review.cta", systemImage: "arrow.right", action: finish)
                .padding(.horizontal, Theme.inset).padding(.vertical, 12)
        }
        .task { await model.refresh() }
    }
}

enum Summary {
    static func methods(_ p: WashPreferences) -> String {
        p.methods.isEmpty ? L("filter.all") : WashType.onboardingOrder.filter { p.methods.contains($0) }.map { L($0.titleKey) }.joined(separator: ", ")
    }
    static func range(_ p: WashPreferences) -> String {
        var parts = [p.radiusKm.map { L("distance.limit", Int64($0)) } ?? L("review.unlimited")]
        if p.openNow { parts.append(L("distance.open")) }
        if p.underbody { parts.append(L("chip.underbody")) }
        return parts.joined(separator: " · ")
    }
    static func alerts(_ p: WashPreferences) -> String {
        p.alerts ? L("settings.alertSummary", String(format: "%02d:%02d", p.reminderHour, p.reminderMinute), Int64(p.minimumScore)) : L("settings.off")
    }
}
