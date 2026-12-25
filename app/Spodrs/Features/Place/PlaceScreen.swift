import SwiftUI
import PhotosUI

/// 12 / 12b: save, directions, per-offer suitability, hours (today bold), payments, source.
struct PlaceScreen: View {
    let place: WashLocation
    let day: Int
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var favourites: Favourites
    @EnvironmentObject private var places: PlaceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showReport = false
    @State private var showNetwork = false
    @State private var toast: String?

    var body: some View {
        let advice = model.advice(day)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .top) {
                    // The photo fills a box of the screen's width; sized by itself it would widen the whole page.
                    Color.clear.frame(height: 300)
                        .overlay { Image(place.offers.first?.type == .selfService ? "photo_bays" : "bay").resizable().scaledToFill() }
                        .clipped().allowsHitTesting(false)
                        .accessibilityHidden(true)
                    HStack {
                        RoundIconButton(systemImage: "chevron.left", label: "common.back", material: true) { dismiss() }
                        Spacer()
                        RoundIconButton(systemImage: favourites.contains(place.id) ? "heart.fill" : "heart", label: "fav.title", material: true) {
                            favourites.toggle(place.id)
                            flash(favourites.contains(place.id) ? L("fav.added") : L("fav.removed"))
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 54)
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(place.name).font(.system(size: 30, weight: .bold)).tracking(-0.5)
                        .accessibilityAddTraits(.isHeader)
                    Text(PlaceText.addressLine(place)).foregroundStyle(Theme.muted).padding(.top, 4)
                    OpenLabel(state: place.openState()).padding(.top, 4)

                    HStack(spacing: 12) {
                        DirectionsButton(coordinate: place.coordinate, address: PlaceText.addressLine(place, distance: false))
                        if let phone = place.phone, let url = URL(string: "tel:" + phone.filter { "+0123456789".contains($0) }) {
                            RoundIconButton(systemImage: "phone", label: "place.call") { openURL(url) }
                        }
                        ShareLink(item: shareText) {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .medium))
                                .frame(width: 44, height: 44).background(Theme.soft, in: Circle())
                        }
                        .accessibilityLabel(Text("place.share"))
                    }
                    .padding(.top, 18)

                    Text(LocalizedStringKey(day == 0 ? "place.today" : day == 1 ? "place.tomorrow" : "place.after"))
                        .font(.title3.bold()).padding(.top, 28).padding(.bottom, 6)
                    ForEach(Array(place.offers.enumerated()), id: \.offset) { i, o in
                        if i > 0 { RowDivider() }
                        OfferRow(offer: o, ok: advice?.allows(o) ?? true)
                    }
                    if place.hasUnderbody {
                        RowDivider()
                        HStack { Text("filter.underbody"); Spacer(); Image(systemName: "checkmark") }.frame(minHeight: 52)
                    }

                    Text("place.hours").font(.title3.bold()).padding(.top, 28).padding(.bottom, 6)
                    HoursList(place: place)

                    if !place.payments.isEmpty {
                        Text("place.payments").font(.title3.bold()).padding(.top, 28).padding(.bottom, 6)
                        HStack {
                            Text(verbatim: paymentsText).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Image(systemName: "wallet.pass")
                        }
                        .frame(minHeight: 52)
                    }
                    if let site = place.website, let url = URL(string: site.hasPrefix("http") ? site : "https://" + site) {
                        RowDivider()
                        NavRow(title: L("brand.website"), tint: Theme.link) { openURL(url) }
                    }
                    if let brand = place.brandName, places.network(of: place).count > 1 {
                        RowDivider()
                        NavRow(title: L("place.network", brand), tint: Theme.link) { showNetwork = true }
                    }
                    RowDivider()
                    NavRow(title: L("place.report"), tint: Theme.link) { showReport = true }

                    Text(verbatim: sourceText).font(.footnote).foregroundStyle(Theme.muted).padding(.top, 18)
                }
                .padding(.horizontal, Theme.inset).padding(.top, 26).padding(.bottom, 40)
                .background(Theme.paper, in: UnevenRoundedRectangle(topLeadingRadius: Theme.panelRadius, topTrailingRadius: Theme.panelRadius, style: .continuous))
                .padding(.top, -Theme.panelRadius)
            }
        }
        .ignoresSafeArea(edges: .top)
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.paper)
                    .padding(.horizontal, 18).padding(.vertical, 12).background(Theme.ink, in: Capsule())
                    .padding(.bottom, 24).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showReport) { ReportScreen(place: place) }
        .sheet(isPresented: $showNetwork) { NavigationStack { NetworkScreen(brand: place.brandName ?? "", day: day) } }
    }

    private func flash(_ s: String) {
        withAnimation { toast = s }
        UIAccessibility.post(notification: .announcement, argument: s)
        Task { try? await Task.sleep(nanoseconds: 1_600_000_000); withAnimation { toast = nil } }
    }

    private var paymentsText: String {
        let p = Set(place.payments)
        if p.contains(.card) && p.contains(.cash) { return L("place.both") }
        return place.payments.map { m in
            switch m {
            case .card: L("place.card"); case .cash: L("place.cash")
            case .coins: L("place.cash"); default: L("place.mobile")
            }
        }.joined(separator: ", ")
    }

    private var shareText: String {
        "\(place.name), \(PlaceText.addressLine(place, distance: false))\nhttps://maps.apple.com/?q=\(place.latitude),\(place.longitude)"
    }

    /// OSM attribution is required when source = osm (spec §8). Unverified data: no check date.
    private var sourceText: String {
        if place.source == .osm { return L("place.sourceOsm") }
        if let d = place.verifiedAt { return L("place.source", Format.shortDate(d)) }
        return place.verified ? "" : L("place.unverified")
    }
}

struct OfferRow: View {
    let offer: Offer
    let ok: Bool
    var body: some View {
        HStack(spacing: 14) {
            Image(offer.type.photoAsset).resizable().scaledToFill().frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(offer.type.titleKey)).font(.body.weight(.medium))
                Text(LocalizedStringKey(offer.indoor ? "place.indoor" : "place.outdoor")).font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            if ok {
                Label("place.recommended", systemImage: "checkmark").foregroundStyle(Theme.green)
            } else {
                Text("place.notToday").foregroundStyle(Theme.muted)
            }
        }
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }
}

/// Hours grouped Mon–Fri / Sat / Sun like the design; today's group bold.
struct HoursList: View {
    let place: WashLocation
    var body: some View {
        let groups = HoursText.groups(place)
        VStack(spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { i, g in
                if i > 0 { RowDivider() }
                HStack {
                    Text(g.label).fontWeight(g.today ? .semibold : .regular)
                    Spacer()
                    Text(g.value).fontWeight(g.today ? .semibold : .regular).monospacedDigit()
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

enum HoursText {
    struct Group { let label: String; let value: String; let today: Bool }

    static func groups(_ l: WashLocation, now: Date = Date()) -> [Group] {
        if l.hours.alwaysOpen { return [Group(label: L("place.allDay"), value: L("place.open.247"), today: true)] }
        if l.hoursUnknown == true || l.hours.days.values.allSatisfy(\.isEmpty) {
            return [Group(label: L("place.hours"), value: "—", today: false)]
        }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ForecastService.riga
        let iso = ((cal.component(.weekday, from: now)) + 5) % 7 + 1
        func value(_ d: Int) -> String {
            let xs = l.hours.intervals(isoWeekday: d)
            if xs.isEmpty { return L("place.closed") }
            return xs.map { L("common.hours", Format.clock($0.open), Format.clock($0.close)) }.joined(separator: ", ")
        }
        let wk = (1...5).map(value)
        if Set(wk).count == 1 {
            return [Group(label: L("place.weekdays"), value: wk[0], today: iso <= 5),
                    Group(label: L("place.saturday"), value: value(6), today: iso == 6),
                    Group(label: L("place.sunday"), value: value(7), today: iso == 7)]
        }
        let f = DateFormatter(); f.locale = Locale.current
        let names = f.standaloneWeekdaySymbols ?? []   // Sunday first
        return (1...7).map { d in
            Group(label: names[safe: d % 7]?.capitalized ?? "\(d)", value: value(d), today: d == iso)
        }
    }
}

/// 14: the network's sites with type pins.
struct NetworkScreen: View {
    let brand: String
    let day: Int
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let sites = model.nearby.filter { $0.brandName == brand }
        VStack(spacing: 0) {
            ScreenHeader(title: LocalizedStringKey(brand), back: { dismiss() })
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: L("brand.count", Int64(sites.count))).font(.title3.bold()).padding(.bottom, 6)
                    ForEach(sites) { l in
                        NavigationLink(value: l) {
                            HStack(spacing: 14) {
                                WashPin(type: l.offers.first?.type ?? .portal, suitable: model.suitable(l, offset: day, types: []))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(l.name).font(.headline)
                                    Text(PlaceText.addressLine(l)).font(.subheadline).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        RowDivider()
                    }
                }
                .padding(.horizontal, Theme.inset)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .navigationDestination(for: WashLocation.self) { PlaceScreen(place: $0, day: day) }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// 18 report and 19 confirmation. On-phone phase: saved locally (ReportOutbox) until the server exists.
struct ReportScreen: View {
    let place: WashLocation?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var kind: ReportKind = .wrongData
    @State private var fields: Set<ReportField> = []
    @State private var comment = ""
    @State private var photo: PhotosPickerItem?
    @State private var sent = false

    var body: some View {
        VStack(spacing: 0) {
            if sent {
                Spacer()
                EmptyState(icon: "checkmark", title: "report.thanks", message: "report.thanks.body")
                Spacer()
                PrimaryButton(title: "common.close") {
                    dismiss()
                    model.tab = .map
                }
                .padding(Theme.inset)
            } else {
                ScreenHeader(title: "report.title", back: { dismiss() })
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let place { Text(place.name).font(.title2.bold()).padding(.bottom, 4) }
                        SectionLabel(title: "report.what")
                        ForEach([ReportKind.closed, .wrongData, .newPlace], id: \.self) { k in
                            Button { kind = k } label: {
                                HStack { Text(LocalizedStringKey(k.key)); Spacer(); CheckCircle(on: kind == k) }.frame(minHeight: 54).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            RowDivider()
                        }
                        if kind == .wrongData {
                            SectionLabel(title: "report.which")
                            ForEach(ReportField.allCases, id: \.self) { f in
                                Button {
                                    if fields.contains(f) { fields.remove(f) } else { fields.insert(f) }
                                } label: {
                                    HStack { Text(LocalizedStringKey(f.key)); Spacer(); CheckCircle(on: fields.contains(f)) }.frame(minHeight: 54).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                RowDivider()
                            }
                        }
                        SectionLabel(title: "report.comment")
                        TextField("report.comment", text: $comment, axis: .vertical)
                            .lineLimit(3...6)
                            .padding(14).background(Theme.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        ReportPhotoField(item: $photo).padding(.top, 16).tint(Theme.ink)
                    }
                    .padding(.horizontal, Theme.inset).padding(.bottom, 20)
                }
                PrimaryButton(title: "report.send") {
                    Task {
                        let data = try? await photo?.loadTransferable(type: Data.self)
                        ReportOutbox.add(StoredReport(locationId: place?.id, kind: kind, fields: Array(fields), comment: comment, hasPhoto: data != nil), photo: data)
                        withAnimation { sent = true }
                    }
                }
                .padding(.horizontal, Theme.inset).padding(.vertical, 12)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }
}

extension ReportKind {
    var key: String {
        switch self { case .closed: "report.closed"; case .wrongData: "report.wrong"; case .newPlace: "report.new" }
    }
}
extension ReportField {
    var key: String {
        switch self {
        case .hours: "place.hours"; case .types: "report.types"; case .payments: "place.payments"
        case .address: "report.address"; case .other: "factor.other"
        }
    }
}
