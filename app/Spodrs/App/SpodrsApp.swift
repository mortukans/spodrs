import SwiftUI
import UserNotifications
import BackgroundTasks

@main
struct SpodrsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel(setup: UITestSupport.setup())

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
    weak var model: AppModel?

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
        let route = response.notification.request.content.userInfo["route"] as? String
        await MainActor.run { self.model?.handleNotification(route: route) }
    }
}

/// Launch arguments used by UI tests and screenshot runs (never set in normal use).
enum UITestSupport {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static var isUITest: Bool { args.contains("-spUITest") }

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
            await model.refresh()
        }
        .onOpenURL { url in
            // Widget tap (spodrs://today) opens Today.
            if url.host == "today", setup.current.completed { model.returnToToday() }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await model.refresh() } }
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
