import SwiftUI
import UserNotifications
import BackgroundTasks

@main
struct SpodrsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = UITestSupport.model()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.setup)
                .environmentObject(model.places)
                .environmentObject(model.favourites)
                .environmentObject(model.location)
                .modifier(AppearancePreference())
                .onAppear { delegate.model = model }
        }
    }
}

/// Notification taps and the background refresh that keeps the tomorrow alert current.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    weak var model: AppModel? { didSet { deliver() } }
    /// A tapped alert can arrive before the first screen exists (cold start): kept until the model is there.
    private var tapped: (route: String?, date: String?)?

    private func deliver() {
        guard let model, let t = tapped else { return }
        tapped = nil
        Task { @MainActor in model.handleNotification(route: t.route, date: t.date) }
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: AlertScheduler.taskId, using: nil) { task in
            Self.handleRefresh(task as! BGAppRefreshTask)
        }
        return true
    }

    static func handleRefresh(_ task: BGAppRefreshTask) {
        let work = Task { @MainActor in
            let setup = WashSetup()
            if let d = UserDefaults.standard.data(forKey: "spodrs.point"),
               let p = try? JSONDecoder().decode(UserPoint.self, from: d),
               let b = try? await ForecastService().fetch(lat: p.lat, lon: p.lon) {
                ForecastCache.save(b)
                // The widget and the alert get the same new forecast.
                WidgetShare.save(WidgetShare(bundle: b, lat: p.lat, lon: p.lon, label: p.label))
                await AlertScheduler.reschedule(prefs: setup.current, bundle: b, city: p.label)
            }
            AlertScheduler.scheduleRefresh(prefs: setup.current)
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let tap = (route: info["route"] as? String, date: info["date"] as? String)
        await MainActor.run { self.tapped = tap; self.deliver() }
    }
}

/// Launch arguments used by UI tests and screenshot runs (never set in normal use).
enum UITestSupport {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static var isUITest: Bool { args.contains("-spUITest") }

    /// `-spScenario clear|rain|winter|snowing|cold|fail` gives fixed weather, `-spOffline` a three-hour-old
    /// saved forecast without a connection, `-spCity <name>` the place. Debug builds only.
    @MainActor static func model() -> AppModel {
        #if DEBUG
        if isUITest, let name = value("-spScenario") {
            let city = City.all.first { $0.name == value("-spCity") } ?? City.all[0]
            let point = UserPoint(lat: city.lat, lon: city.lon, label: city.name, isGPS: false)
            UserDefaults.standard.set(try? JSONEncoder().encode(point), forKey: "spodrs.point")
            ForecastCache.clear()
            let now = Date(), offline = args.contains("-spOffline"), hours = Scenario.hours(name, now: now)
            if offline, let hours {
                let c = ForecastService.cell(lat: city.lat, lon: city.lon)
                if let b = try? ForecastService.bundle(hours: hours, cellId: c.id, lat: c.lat, lon: c.lon, now: now, savedAt: now.addingTimeInterval(-3 * 3600)) { ForecastCache.save(b) }
            }
            var service = ForecastService()
            service.stub = { _, _ in
                guard !offline, let hours else { throw ForecastError.network }
                return hours
            }
            return AppModel(setup: setup(), service: service, online: !offline)
        }
        #endif
        return AppModel(setup: setup())
    }

    static func value(_ key: String) -> String? { args.firstIndex(of: key).flatMap { args[safe: $0 + 1] } }

    @MainActor static func setup() -> WashSetup {
        guard isUITest else { return WashSetup() }
        let defaults = UserDefaults(suiteName: "spodrs.uitest")!
        defaults.removePersistentDomain(forName: "spodrs.uitest")
        let s = WashSetup(store: defaults)
        if args.contains("-spOnboarded") {
            s.draft.completed = true
            try? s.finish()
        }
        return s
    }
}

#if DEBUG
/// Made-up weather with the scores of the design screens: 04 = 86, 05 = 52, 06 = 24, 25 = 68.
enum Scenario {
    static func hours(_ name: String, now: Date) -> [WashIndex.Hour]? {
        // temperature 09–18, rain chance for 24 h and after, rain/snow today, wet at 0 °C two days ago (salt), snow tomorrow
        let s: (temp: Double, p1: Double, p2: Double, code: Int, mm: Double, salt: Bool, snow: Bool)
        switch name {
        case "clear": s = (14, 20, 25, 0, 0, false, false)
        case "rain": s = (7, 40, 0, 61, 0.4, true, false)
        case "winter": s = (-6, 30, 35, 3, 0, true, true)
        case "snowing": s = (-3, 60, 40, 73, 0.4, true, true)
        case "cold": s = (1, 20, 40, 1, 0, true, false)
        default: return nil
        }
        let start = ForecastService.midnight(now, offset: -3)
        return (0..<8 * 24).map { i in
            let day = i / 24 - 3, h = i % 24, t = day * 24 + h - 9
            let salted = s.salt && day == -2 && h == 12
            let snows = s.snow && day == 1 && (8...12).contains(h)
            let wetToday = s.mm > 0 && day == 0
            return .init(time: "\(ForecastService.dayString(start, offset: i / 24))T\(String(format: "%02d", h)):00",
                         temp: salted ? 0 : s.temp, precipProb: t <= 24 ? s.p1 : s.p2,
                         precipMm: salted ? 0.5 : wetToday ? s.mm : snows ? 0.3 : 0,
                         snowfallCm: (snows || (wetToday && s.code > 70)) ? 0.4 : 0,
                         weatherCode: snows ? 73 : wetToday || s.mm == 0 ? s.code : 3, gust: 5, cloud: s.code == 0 ? 10 : 60, pollen: 0)
        }
    }
}
#endif

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var setup: WashSetup
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if !setup.current.completed || model.showOnboardingAgain {
                OnboardingFlow()
                    .transition(.opacity)
            } else {
                MainTabs()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Theme.onboarding), value: setup.current.completed)
        .animation(.easeInOut(duration: Theme.onboarding), value: model.showOnboardingAgain)
        .task {
            if UITestSupport.isUITest, model.point == nil { model.choose(City.all[0]) }
            await model.activate()
        }
        // Midnight or a new time zone while the app stays open.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await model.refresh() }
        }
        .onOpenURL { url in
            // Widget tap (spodrs://today) opens Today.
            if url.host == "today", setup.current.completed { model.returnToToday() }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await model.activate() } }
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView(selection: Binding(get: { model.tab }, set: { t in
            if t == .today, model.tab != .today { model.returnToToday() } else { model.tab = t }
        })) {
            TodayScreen()
                .tabItem { Label { Text("tab.today") } icon: { Image(uiImage: TabIcon.mark) } }
                .tag(AppTab.today)
            MapScreen()
                .tabItem { Label("tab.map", systemImage: "map") }
                .tag(AppTab.map)
            FavouritesScreen()
                .tabItem { Label("tab.favourites", systemImage: "heart") }
                .tag(AppTab.favourites)
        }
        .tint(Theme.ink)
    }
}

/// The split droplet sized for the tab bar (the SVG is 34 × 40 pt).
enum TabIcon {
    static let mark: UIImage = {
        guard let src = UIImage(named: "mark") else { return UIImage(systemName: "drop.fill")! }
        let size = CGSize(width: 21, height: 25)
        return UIGraphicsImageRenderer(size: size).image { _ in src.draw(in: CGRect(origin: .zero, size: size)) }
            .withRenderingMode(.alwaysTemplate)
    }()
}
