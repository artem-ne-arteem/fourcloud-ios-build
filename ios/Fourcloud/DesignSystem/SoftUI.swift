import SwiftUI

struct SoftUI {
    let appearance: ColorScheme

    private func tone(_ light: UInt32, _ dark: UInt32) -> Color {
        let rgb = appearance == .dark ? dark : light
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    var paper: Color { tone(0xFFFFFF, 0x0C1426) }
    var secondaryPaper: Color { tone(0xF7F7F8, 0x102039) }
    var surface: Color { tone(0xF5FAFC, 0x152840) }
    var panel: Color { tone(0xEFEFF1, 0x1C334D) }
    var blue: Color { tone(0x08766F, 0x78F7DE) }
    var blueStrong: Color { tone(0x006C67, 0x78F7DE) }
    var lavender: Color { tone(0x6943A4, 0xC2B2FF) }
    var lavenderFill: Color { tone(0xA990ED, 0xC2B2FF) }
    var ink: Color { tone(0x17181A, 0xF2F6FF) }
    var muted: Color { tone(0x56595E, 0xB2C6D9) }
    var border: Color { tone(0xDEDFE3, 0x39536B) }
    var composerAction: Color { tone(0x006C67, 0x78F7DE) }
    var composerActionInk: Color { tone(0xFFFFFF, 0x062729) }
    var signInPaper: Color { tone(0xFFFFFF, 0x0C1426) }
    var signInPanel: Color { tone(0xEDF3FA, 0x141E2E) }
    var signInCard: Color { tone(0xF6F9FD, 0x1D2B40) }
    var signInRule: Color { tone(0xCCDAED, 0x30445E) }
    var signInInk: Color { tone(0x15243F, 0xEFF3FE) }
    var signInMuted: Color { tone(0x4A607D, 0xA7B8D1) }
    var signInActionInk: Color { tone(0xFFFFFF, 0x111C33) }
    var success: Color { tone(0x16735D, 0x4AC6A2) }
    var warning: Color { tone(0x8A5020, 0xF0B66C) }
    var error: Color { tone(0xA33545, 0xF07178) }

    static let spacing: CGFloat = 12
    static let panelRadius: CGFloat = 22
    static let featureRadius: CGFloat = 24
    static let touch: CGFloat = 44
    static let motion = Animation.easeOut(duration: 0.18)
}

struct ComposerActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var appearance
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let palette = SoftUI(appearance: appearance)
        configuration.label
            .font(.body.weight(.semibold))
            .frame(width: SoftUI.touch, height: SoftUI.touch)
            .foregroundStyle(palette.composerActionInk)
            .background(palette.composerAction, in: Circle())
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

struct WorkspaceLoading: View {
    @Environment(\.colorScheme) private var appearance
    let title: LocalizedStringKey
    var body: some View {
        let palette = SoftUI(appearance: appearance)
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(palette.muted)
            RoundedRectangle(cornerRadius: 4).fill(palette.border).frame(height: 8)
            RoundedRectangle(cornerRadius: 4).fill(palette.border).frame(maxWidth: 140).frame(height: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SoftUI.spacing)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: SoftUI.panelRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
    }
}

struct WorkspacePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("lessMotion") private var lessMotion = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced && !lessMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.76 : 1)
            .animation(reduced || lessMotion ? nil : SoftUI.motion, value: configuration.isPressed)
    }
}

struct Paper: View {
    @AppStorage("planktonLights") private var particles = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) var appearance

    var body: some View {
        let ui = SoftUI(appearance: appearance)
        ZStack {
            ui.paper
            if !reduceTransparency {
                Canvas { context, size in
                    let w = size.width, h = size.height
                    let dark = appearance == .dark
                    let sources: [(CGFloat, CGFloat, Color)] = [(0.92, 0.02, ui.blue), (0.03, 0.94, .blue), (0.98, 0.87, ui.lavender)]
                    for (x, y, color) in sources {
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                            Gradient(colors: [color.opacity(dark ? 0.29 : 0.14), color.opacity(0)]),
                            center: CGPoint(x: x*w, y: y*h), startRadius: 0, endRadius: w*0.68))
                    }
                    guard particles else { return }
                    for i in 0..<104 {
                        let x = w * CGFloat((i * 193 + 23) % 521) / 521
                        let edge = CGFloat((i * i * 19 + 17) % 431) / 431
                        let y = h * (i.isMultiple(of: 2) ? edge * 0.18 : 1 - edge * 0.23)
                        let radius: CGFloat = i.isMultiple(of: 11) ? 2.3 : 0.9
                        let shade = i.isMultiple(of: 3) ? ui.lavender : ui.blue
                        if radius > 2 {
                            context.fill(Path(ellipseIn: CGRect(x: x-11, y: y-11, width: 22, height: 22)),
                                with: .radialGradient(Gradient(colors: [shade.opacity(0.42), shade.opacity(0)]),
                                    center: CGPoint(x: x,y: y), startRadius: 0, endRadius: 11))
                        }
                        context.fill(Path(ellipseIn: CGRect(x: x-radius,y: y-radius,width: radius*2,height: radius*2)),
                                     with: .color(shade.opacity(dark ? 0.48 : 0.23)))
                    }
                }
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PlanktonRow: View {
    @Environment(\.colorScheme) var appearance
    @Environment(\.accessibilityReduceTransparency) var solid
    let selected: Bool
    var body: some View {
        let palette = SoftUI(appearance: appearance)
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        shape.fill(palette.surface.opacity(solid ? 1 : 0.81))
            .overlay(shape.fill(palette.blue.opacity(selected ? 0.14 : 0)))
            .overlay(shape.strokeBorder(selected ? palette.blue : palette.border.opacity(0.65), lineWidth: 0.7))
            .padding(.vertical, 3)
    }
}

private struct PlanktonPanel: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var reduce
    @Environment(\.colorScheme) var appearance
    var radius: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let ui = SoftUI(appearance: appearance)
        if reduce {
            content.background(ui.panel, in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(ui.blue.opacity(0.055)), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(ui.border.opacity(0.7), lineWidth: 0.7).allowsHitTesting(false))
        }
    }
}

extension View {
    func plankton(_ radius: CGFloat = 22) -> some View { modifier(PlanktonPanel(radius: radius)) }
}
