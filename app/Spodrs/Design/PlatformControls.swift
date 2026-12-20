import SwiftUI
import PhotosUI
import MapKit
import UIKit

struct AlertTimeField: View {
    @Binding var time: Date
    var body: some View {
        DatePicker("ob3.time", selection: $time, displayedComponents: .hourAndMinute)
    }
}

struct ReportPhotoField: View {
    @Binding var item: PhotosPickerItem?
    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            Label(item == nil ? LocalizedStringKey("report.photo") : LocalizedStringKey("report.photoAdded"),
                  systemImage: "camera")
        }.buttonStyle(.bordered)
    }
}

struct AppearanceField: View {
    @AppStorage("appearance") private var appearance = 0
    var body: some View {
        Picker("settings.appearance", selection: $appearance) {
            Text("settings.system").tag(0)
            Text("settings.light").tag(1)
            Text("settings.dark").tag(2)
        }.pickerStyle(.segmented)
    }
}

/// Apply to the root view. A nil override follows iOS.
struct AppearancePreference: ViewModifier {
    @AppStorage("appearance") private var appearance = 0
    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
    }
}

/// 13: system confirmation dialog with installed navigation apps only; copy-address fallback.
/// Needs `maps`, `comgooglemaps`, `waze` in LSApplicationQueriesSchemes (project.yml).
struct DirectionsButton: View {
    let coordinate: CLLocationCoordinate2D
    var address: String = ""
    @State private var presenting = false
    @Environment(\.openURL) private var openURL

    private var point: String { "\(coordinate.latitude),\(coordinate.longitude)" }

    var body: some View {
        Button { presenting = true } label: {
            Label("place.navigate", systemImage: "location.north")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: Theme.primaryAction)
                .foregroundStyle(Theme.paper)
                .background(Theme.ink, in: Capsule())
        }
        .buttonStyle(PressStyle())
        .confirmationDialog("place.navigate", isPresented: $presenting, titleVisibility: .visible) {
            let apple = URL(string: "maps://?daddr=\(point)&dirflg=d")
            let google = URL(string: "comgooglemaps://?daddr=\(point)&directionsmode=driving")
            let waze = URL(string: "waze://?ll=\(point)&navigate=yes")
            let any = [apple, google, waze].contains { $0.map { UIApplication.shared.canOpenURL($0) } ?? false }
            if let apple, UIApplication.shared.canOpenURL(apple) { Button("nav.apple") { openURL(apple) } }
            if let google, UIApplication.shared.canOpenURL(google) { Button("nav.google") { openURL(google) } }
            if let waze, UIApplication.shared.canOpenURL(waze) { Button("nav.waze") { openURL(waze) } }
            if !any { Button("report.address") { UIPasteboard.general.string = address.isEmpty ? point : address } }
            Button("common.cancel", role: .cancel) {}
        }
    }
}

enum WashCopy {
    static func matches(_ count: Int) -> String {
        String.localizedStringWithFormat(NSLocalizedString("review.matches", comment: ""), Int64(count))
    }
    static func tomorrow(score: Int, city: String, start: String, end: String) -> (title: String, body: String) {
        (String.localizedStringWithFormat(NSLocalizedString("push.title", comment: ""), Int64(score)),
         String.localizedStringWithFormat(NSLocalizedString("push.body", comment: ""), city, start, end))
    }
}
