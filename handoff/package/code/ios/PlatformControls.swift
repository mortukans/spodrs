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

struct DirectionsButton: View {
    let coordinate: CLLocationCoordinate2D
    @State private var presenting = false
    @Environment(\.openURL) private var openURL

    private var point: String { "\(coordinate.latitude),\(coordinate.longitude)" }

    var body: some View {
        Button("place.navigate") { presenting = true }
            .confirmationDialog("place.navigate", isPresented: $presenting, titleVisibility: .visible) {
                if let apple = URL(string: "maps://?daddr=\(point)&dirflg=d"),
                   UIApplication.shared.canOpenURL(apple) {
                    Button("nav.apple") { openURL(apple) }
                }
                if let google = URL(string: "comgooglemaps://?daddr=\(point)&directionsmode=driving"),
                   UIApplication.shared.canOpenURL(google) {
                    Button("nav.google") { openURL(google) }
                }
                if let waze = URL(string: "waze://?ll=\(point)&navigate=yes"),
                   UIApplication.shared.canOpenURL(waze) {
                    Button("nav.waze") { openURL(waze) }
                }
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
