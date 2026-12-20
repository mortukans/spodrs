import SwiftUI

/// 11 / 11b: toggles, "Visi veidi" when no types are selected, saved types pre-checked, live count.
struct FiltersScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = MapFilterState()

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "filter.title", back: { dismiss() }, trailingTitle: "filter.clear") {
                draft = MapFilterState(suitableOnly: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Toggle(L(model.mapDay == 0 ? "filter.recommended" : model.mapDay == 1 ? "filter.tomorrow" : "filter.after"),
                           isOn: $draft.suitableOnly).frame(minHeight: 60)
                    RowDivider()
                    if model.mapDay == 0 && !model.mapFromAlert {
                        Toggle("filter.openNow", isOn: $draft.openNow).frame(minHeight: 60)
                        RowDivider()
                    }
                    Toggle("filter.247", isOn: $draft.alwaysOpen).frame(minHeight: 60)
                    RowDivider()
                    Toggle("filter.underbody", isOn: $draft.underbody).frame(minHeight: 60)
                    SectionLabel(title: "filter.kind")
                    TypeCheckRow(title: L("filter.all"), photo: "photo_all", checked: draft.types.isEmpty, bold: true) { draft.types = [] }
                    ForEach(WashType.filterOrder) { t in
                        RowDivider()
                        TypeCheckRow(title: L(t.titleKey), photo: t.photoAsset, checked: draft.types.contains(t)) {
                            if draft.types.contains(t) { draft.types.remove(t) } else { draft.types.insert(t) }
                            if draft.types.count == WashType.allCases.count { draft.types = [] }
                        }
                    }
                }
                .tint(Theme.green)
                .padding(.horizontal, Theme.inset)
                .padding(.bottom, 20)
            }
            PrimaryButton(title: LocalizedStringKey(L("filter.results", Int64(model.results(filters: draft).count)))) {
                model.filters = draft
                dismiss()
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, 12)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .onAppear { draft = model.filters }
    }
}

extension WashType {
    static let filterOrder: [WashType] = [.tunnel, .touchless, .selfService, .portal, .hand, .detailing, .mobile]
}

/// 32: search active results; recover from no matches.
struct SearchScreen: View {
    let open: (WashLocation) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "search.title", back: { dismiss() })
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("search.placeholder", text: $query).focused($focused).submitLabel(.search)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                        .accessibilityLabel(Text("filter.clear"))
                }
            }
            .padding(.horizontal, 16).frame(height: 50)
            .background(Theme.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, Theme.inset)

            let results = search(query)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !query.isEmpty && results.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("search.empty").font(.title3.bold())
                            Text("search.retry").foregroundStyle(Theme.muted)
                            Button("search.all") {
                                model.filters = MapFilterState(suitableOnly: false, query: query)
                                dismiss()
                            }
                            .foregroundStyle(Theme.link).frame(minHeight: 44)
                        }
                        .padding(.top, 24)
                    }
                    ForEach(results.prefix(60)) { l in
                        PlaceRow(place: l) { open(l) }
                        RowDivider()
                    }
                }
                .padding(.horizontal, Theme.inset)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .onAppear { focused = true }
    }

    private func search(_ q: String) -> [WashLocation] {
        var f = model.filters; f.query = q
        let active = model.results(filters: f)
        if q.trimmingCharacters(in: .whitespaces).isEmpty { return active }
        return active
    }
}
