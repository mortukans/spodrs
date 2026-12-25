import SwiftUI

/// Full-width black capsule action (54 pt).
struct PrimaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var trailingArrow = false
    var inverted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
                if trailingArrow { Spacer(minLength: 0); Image(systemName: "arrow.right") }
            }
            .font(.headline)
            .padding(.horizontal, trailingArrow ? 24 : 12)
            .frame(maxWidth: .infinity, minHeight: Theme.primaryAction)
            .foregroundStyle(inverted ? Theme.inkLight : Theme.paper)
            .background(inverted ? Color.white : Theme.ink, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct SecondaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: Theme.primaryAction)
            .foregroundStyle(Theme.ink)
            .background(Theme.soft, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// 44 pt round icon button on a soft or material background.
struct RoundIconButton: View {
    let systemImage: String
    var label: LocalizedStringKey
    var material = false
    var filled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .frame(width: Theme.minTarget, height: Theme.minTarget)
                .foregroundStyle(Theme.ink)
                .background {
                    if material { Circle().fill(.regularMaterial) } else { Circle().fill(Theme.soft) }
                }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(label))
    }
}

/// Screen header: round back button, centred title, optional trailing text action.
struct ScreenHeader: View {
    let title: LocalizedStringKey
    var back: (() -> Void)? = nil
    var trailingTitle: LocalizedStringKey? = nil
    var trailing: (() -> Void)? = nil
    var body: some View {
        ZStack {
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            HStack {
                if let back { RoundIconButton(systemImage: "chevron.left", label: "common.back", action: back) }
                Spacer()
                if let trailingTitle, let trailing {
                    Button(trailingTitle, action: trailing).foregroundStyle(Theme.link).frame(minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .frame(minHeight: 56)
    }
}

/// Onboarding step header: back chevron, 5 progress segments, "n / 5".
struct StepHeader: View {
    let step: Int
    var back: (() -> Void)?
    var onMap = false      // 02: readable over the map
    var body: some View {
        HStack {
            Button { back?() } label: {
                Image(systemName: "chevron.left").font(.system(size: 20, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background { if onMap { Circle().fill(.regularMaterial) } }
            }
            .opacity(back == nil ? 0 : 1)
            .accessibilityLabel(Text("common.back"))
            Spacer()
            SetupStepProgress(step: step)
            Spacer()
            Text(verbatim: L("common.stepShort", Int64(step)))
                .font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit()
                .frame(width: 44, height: onMap ? 34 : nil, alignment: onMap ? .center : .trailing)
                .background { if onMap { Capsule().fill(.regularMaterial) } }
                .accessibilityHidden(true)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16)
        .frame(height: 52)
    }
}

struct SectionLabel: View {
    let title: LocalizedStringKey
    var body: some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 22).padding(.bottom, 6)
    }
}

/// A row with leading icon, title, optional subtitle and value, and a chevron.
struct NavRow: View {
    var icon: String? = nil
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var showsChevron = true
    var tint: Color = Theme.ink
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 19)).foregroundStyle(Theme.muted).frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(subtitle == nil ? .body : .body.weight(.semibold)).foregroundStyle(tint)
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.muted) }
                }
                Spacer(minLength: 8)
                if let value { Text(value).foregroundStyle(Theme.muted).lineLimit(1) }
                if showsChevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted.opacity(0.7)) }
            }
            .frame(minHeight: subtitle == nil ? 56 : 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RowDivider: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

/// Wash type row with photo thumbnail and a round check (screens 26, 11).
struct TypeCheckRow: View {
    let title: String
    let photo: String
    let checked: Bool
    var bold = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(photo).resizable().scaledToFill().frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(title).font(checked || bold ? .body.weight(.semibold) : .body).foregroundStyle(Theme.ink)
                Spacer()
                CheckCircle(on: checked)
            }
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

struct CheckCircle: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(Theme.line, lineWidth: 1.5).opacity(on ? 0 : 1)
            if on {
                Circle().fill(Theme.ink)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.paper)
            }
        }
        .frame(width: 26, height: 26)
        .animation(.easeOut(duration: Theme.selection), value: on)
    }
}

/// Filter chip on the map (08, 10).
struct Chip: View {
    let title: String
    let on: Bool
    var onMap = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)) }
                Text(title).font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 16).frame(height: 40)
            .foregroundStyle(on ? Theme.paper : Theme.ink)
            .background(on ? AnyShapeStyle(Theme.ink) : (onMap ? AnyShapeStyle(Theme.paper) : AnyShapeStyle(Theme.soft)), in: Capsule())
            .shadow(color: onMap && !on ? .black.opacity(0.08) : .clear, radius: 6, y: 2)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Segmented control drawn like the design (soft track, white thumb).
struct PillSegments<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                Button { selection = item.0 } label: {
                    Text(item.1).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if selection == item.0 {
                                Capsule().fill(Theme.paper).shadow(color: .black.opacity(0.08), radius: 4, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: ns)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == item.0 ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.soft, in: Capsule())
        .animation(reduce ? nil : .easeOut(duration: Theme.selection), value: selection)
    }
}

/// Green dot + "Atvērts līdz 22:00" / grey "Slēgts".
struct OpenLabel: View {
    let state: OpenState
    var body: some View {
        if state != .unknown {
            HStack(spacing: 6) {
                Circle().fill(state.isOpen ? Theme.green : Theme.muted).frame(width: 7, height: 7)
                Text(Format.open(state)).foregroundStyle(state.isOpen ? Theme.green : Theme.muted)
            }
            .font(.subheadline)
        }
    }
}

/// Wash-type map pin (never the Spodrs droplet; spec §6).
struct WashPin: View {
    let type: WashType
    var selected = false
    var suitable = true
    var body: some View {
        ZStack {
            if selected { Circle().fill(Theme.blue.opacity(0.18)).frame(width: 58, height: 58) }
            Circle()
                .fill(suitable ? (selected ? Theme.blue : Theme.rgb(0x13253a)) : Color.gray.opacity(0.55))
                .overlay(Circle().strokeBorder(.white, style: StrokeStyle(lineWidth: 2.5, dash: suitable ? [] : [3, 3])))
                .frame(width: selected ? 42 : 36, height: selected ? 42 : 36)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            Image(type.iconAsset).renderingMode(.template).resizable().scaledToFit()
                .frame(width: selected ? 22 : 19, height: selected ? 22 : 19)
                .foregroundStyle(.white)
        }
        .animation(.easeOut(duration: Theme.selection), value: selected)
    }
}

struct EmptyState: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var action: LocalizedStringKey? = nil
    var perform: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(Theme.muted)
                .frame(width: 76, height: 76).background(Theme.soft, in: Circle())
            Text(title).font(.title3.bold()).multilineTextAlignment(.center)
            Text(message).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            if let action, let perform {
                PrimaryButton(title: action, action: perform).padding(.top, 8)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.inset)
        .frame(maxWidth: .infinity)
    }
}
