import SwiftUI

// MARK: 15 / 16 Favourites

struct FavouritesScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var favourites: Favourites
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            let items = model.nearby.filter { favourites.contains($0.id) }
            VStack(alignment: .leading, spacing: 0) {
                Text("fav.title").font(.system(size: 30, weight: .bold)).padding(.horizontal, Theme.inset).padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                if items.isEmpty {
                    Spacer()
                    EmptyState(icon: "heart", title: "fav.empty.title", message: "fav.empty.body", action: "fav.empty.cta") {
                        model.openMap(day: 0)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { l in
                                PlaceRow(place: l, status: AnyView(status(l))) { path.append(l) }
                                RowDivider()
                            }
                        }
                        .padding(.horizontal, Theme.inset)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Theme.ink)
            .background(Theme.paper)
            .navigationDestination(for: WashLocation.self) { PlaceScreen(place: $0, day: 0) }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    /// Every row: Der šodien, closed, or the reason it is unsuitable (R-20).
    @ViewBuilder private func status(_ l: WashLocation) -> some View {
        let open = l.openState()
        if open == .closed {
            OpenLabel(state: .closed)
        } else if model.suitable(l, offset: 0, types: []) {
            Label("fav.recommended", systemImage: "checkmark").font(.subheadline).foregroundStyle(Theme.green)
        } else {
            Text("fav.outdoor").font(.subheadline).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: 17 Settings

struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var setup: WashSetup
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 0
    @State private var path = NavigationPath()

    /// The language the app runs in, in its own words ("Latviešu", "English").
    static var languageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "lv"
        return code == "lv" ? L("settings.latvian") : (Locale(identifier: code).localizedString(forLanguageCode: code) ?? code).sentenceCased
    }

    enum Route: Hashable { case preferences, alerts, city, guide, privacy, reset }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                ScreenHeader(title: "settings.title", back: { dismiss() })
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(title: "settings.personal")
                        NavRow(icon: "slider.horizontal.3", title: L("settings.preferences")) { path.append(Route.preferences) }
                        RowDivider()
                        NavRow(icon: "bell", title: L("settings.push"), value: setup.current.alerts ? Summary.alerts(setup.current) : L("settings.off")) { path.append(Route.alerts) }
                        RowDivider()
                        NavRow(icon: "mappin.and.ellipse", title: L("settings.location"), value: model.cityLabel) { path.append(Route.city) }

                        SectionLabel(title: "settings.general")
                        Text("settings.appearance").frame(minHeight: 44)
                        PillSegments(items: [(0, L("settings.system")), (1, L("settings.light")), (2, L("settings.dark"))], selection: $appearance)
                            .padding(.bottom, 12)
                        RowDivider()
                        NavRow(title: L("settings.language"), value: Self.languageName) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        RowDivider()
                        NavRow(title: L("settings.units"), value: L("settings.metric"), showsChevron: false) {}
                        RowDivider()
                        NavRow(title: L("settings.guide")) { path.append(Route.guide) }
                        RowDivider()
                        NavRow(title: L("settings.intro")) {
                            dismiss()
                            model.showOnboardingAgain = true
                        }
                        RowDivider()
                        NavRow(title: L("settings.privacy")) { path.append(Route.privacy) }
                        RowDivider()
                        NavRow(title: L("reset.title"), tint: Tier.poor.fill) { path.append(Route.reset) }
                        Text("settings.attribution").font(.footnote).foregroundStyle(Theme.muted).padding(.top, 22)
                        Text(verbatim: "Spodrs \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                            .font(.footnote).foregroundStyle(Theme.muted).padding(.top, 6)
                    }
                    .padding(.horizontal, Theme.inset).padding(.bottom, 30)
                }
            }
            .foregroundStyle(Theme.ink)
            .background(Theme.paper)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { r in
                Group {
                    switch r {
                    case .preferences: PreferencesScreen()
                    case .alerts: AlertsSettingsScreen()
                    case .city: CityScreen(pushed: true) { c in model.choose(c); try? setup.finish(); path.removeLast(); Task { await model.refresh(force: true) } }
                    case .guide: GuideScreen()
                    case .privacy: PrivacyScreen()
                    case .reset: ResetScreen()
                    }
                }
                .toolbar(.hidden, for: .navigationBar)
            }
        }
    }
}

// MARK: 29 Preferences

struct PreferencesScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var setup: WashSetup
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "preferences.title", back: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("preferences.body").foregroundStyle(Theme.muted).padding(.bottom, 6)
                    SectionLabel(title: "review.methods")
                    TypeCheckRow(title: L("filter.all"), photo: "photo_all", checked: setup.draft.methods.isEmpty, bold: true) { setup.draft.methods = [] }
                    ForEach(WashType.onboardingOrder) { t in
                        RowDivider()
                        TypeCheckRow(title: L(t.titleKey), photo: t.photoAsset, checked: setup.draft.methods.contains(t)) {
                            if setup.draft.methods.contains(t) { setup.draft.methods.remove(t) } else { setup.draft.methods.insert(t) }
                            if setup.draft.methods.count == WashType.allCases.count { setup.draft.methods = [] }
                        }
                    }
                    SectionLabel(title: "review.range")
                    RadiusPicker(radius: $setup.draft.radiusKm).padding(.vertical, 6)
                    Toggle("distance.open", isOn: $setup.draft.openNow).frame(minHeight: 56)
                    RowDivider()
                    Toggle(L("chip.underbody").sentenceCased, isOn: $setup.draft.underbody).frame(minHeight: 56)
                }
                .tint(Theme.green)
                .padding(.horizontal, Theme.inset).padding(.bottom, 20)
            }
            PrimaryButton(title: saved ? "preferences.saved" : "common.save", systemImage: saved ? "checkmark" : nil) {
                model.saveSetup()
                withAnimation { saved = true }
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, 12)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .onAppear { setup.begin() }
    }
}

struct AlertsSettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var setup: WashSetup
    @Environment(\.dismiss) private var dismiss
    @State private var refused = false

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "settings.push", back: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("ob3.body").foregroundStyle(Theme.muted).padding(.bottom, 16)
                    AlertPreviewCard(city: model.cityLabel, time: setup.draft.reminderHour, minute: setup.draft.reminderMinute)
                    Toggle("settings.push", isOn: Binding(get: { setup.draft.alerts }, set: { on in
                        if on {
                            Task {
                                let ok = await AlertScheduler.requestPermission()
                                setup.draft.alerts = ok; refused = !ok
                            }
                        } else { setup.draft.alerts = false }
                    }))
                    .frame(minHeight: 56).padding(.top, 12).tint(Theme.green)
                    if refused {
                        // iOS asks only once; after a "no" the switch can only be turned on in iOS Settings.
                        Button("city.openSettings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .foregroundStyle(Theme.link).frame(minHeight: 44)
                    }
                    if setup.draft.alerts { AlertControls(prefs: $setup.draft) }
                }
                .padding(.horizontal, Theme.inset)
            }
            PrimaryButton(title: "common.save") { model.saveSetup(); dismiss() }
                .padding(.horizontal, Theme.inset).padding(.vertical, 12)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .onAppear { setup.begin() }
    }
}

// MARK: 30 Reset

struct ResetScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreenHeader(title: "reset.title", back: { dismiss() })
            VStack(alignment: .leading, spacing: 12) {
                Text("reset.question").font(.title.bold())
                Text("reset.body").foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, Theme.inset).padding(.top, 12)
            Spacer()
            PrimaryButton(title: "reset.action", systemImage: "arrow.counterclockwise") { confirm = true }
                .padding(Theme.inset)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .confirmationDialog("reset.question", isPresented: $confirm, titleVisibility: .visible) {
            Button("reset.action", role: .destructive) { model.resetPreferences(); dismiss() }
            Button("common.cancel", role: .cancel) {}
        }
    }
}

// MARK: 35 Privacy

struct PrivacyScreen: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreenHeader(title: "privacy.title", back: { dismiss() })
            ScrollView {
                Text("privacy.body").foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.inset).padding(.top, 12)
            }
        }
        .background(Theme.paper)
    }
}

// MARK: 20 City

struct CityScreen: View {
    var pushed = false
    let choose: (City) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let list = City.all.filter { $0.matches(query) }
        VStack(spacing: 0) {
            ScreenHeader(title: "city.heading", back: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    StepTitle(title: "city.title", text: "city.body")
                    TextField("city.search", text: $query).autocorrectionDisabled()
                        .padding(.horizontal, 16).frame(height: 52)
                        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    if model.location.allowed || model.location.status == .notDetermined {
                        Button {
                            Task { if await model.useGPS() { dismiss(); await model.refresh(force: true) } }
                        } label: {
                            Label("settings.myLocation", systemImage: "location").frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        }
                        .foregroundStyle(Theme.link)
                        RowDivider()
                    }
                    if list.isEmpty {
                        Text("city.missing").foregroundStyle(Theme.muted).padding(.top, 20)
                    }
                    ForEach(list) { c in
                        Button { choose(c) } label: {
                            HStack {
                                Text(c.name)
                                Spacer()
                                if model.point?.label == c.name { Image(systemName: "checkmark") }
                            }
                            .frame(minHeight: 56).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        RowDivider()
                    }
                }
                .padding(.horizontal, Theme.inset).padding(.bottom, 30)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }
}

// MARK: 33 Location unavailable

struct LocationDeniedScreen: View {
    let chooseCity: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            EmptyState(icon: "location.slash", title: "location.denied", message: "location.fallback")
            Spacer()
            PrimaryButton(title: "ob2.alt", systemImage: "list.bullet", action: chooseCity)
            Button("city.openSettings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .foregroundStyle(Theme.link).frame(minHeight: 44)
        }
        .padding(Theme.inset)
        .background(Theme.paper)
    }
}
