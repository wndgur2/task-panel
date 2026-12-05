import AppKit
import SwiftUI

/// Shared tokens for the panel and the sheets: translucent material, soft fills,
/// no bezels, one corner radius per size.
enum Theme {
    static let fieldFill = Color.primary.opacity(0.055)
    static let fieldHover = Color.primary.opacity(0.085)
    static let rowHover = Color.primary.opacity(0.06)
    static let hairline = Color.primary.opacity(0.07)
    static let radius: CGFloat = 7
    static let smallRadius: CGFloat = 5

    static let hoverAnimation = Animation.easeOut(duration: 0.14)
    static let pressAnimation = Animation.spring(response: 0.22, dampingFraction: 0.7)
}

struct SoftField: ViewModifier {
    var focused = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.fieldFill))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor.opacity(0.6) : Theme.hairline, lineWidth: focused ? 1 : 0.5)
            )
            .animation(Theme.hoverAnimation, value: focused)
    }
}

extension View {
    func softField(focused: Bool = false) -> some View { modifier(SoftField(focused: focused)) }

    /// Keeps the view's space in the layout while hidden, so showing it moves nothing else.
    func reserved(visible: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .disabled(!visible) // and out of the Tab order
            .accessibilityHidden(!visible)
            .animation(Theme.hoverAnimation, value: visible)
    }
}

// MARK: Buttons

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet, destructive }
    enum Size { case regular, small }
    var kind: Kind = .secondary
    var size: Size = .regular
    /// Set where SwiftUI hover can't be trusted (the non-activating panel).
    var hovering: Bool?

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, kind: kind, size: size, externalHover: hovering)
    }
}

private struct PillBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: PillButtonStyle.Kind
    let size: PillButtonStyle.Size
    let externalHover: Bool?

    @Environment(\.isEnabled) private var isEnabled
    @State private var over = false

    private var hovering: Bool { externalHover ?? over }
    private var pressed: Bool { configuration.isPressed }
    private var small: Bool { size == .small }

    var body: some View {
        configuration.label
            .font(.system(size: small ? 10.5 : 12.5, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, small ? 8 : 13)
            .padding(.vertical, small ? 3 : 6)
            .background(
                RoundedRectangle(cornerRadius: small ? Theme.smallRadius : Theme.radius, style: .continuous)
                    .fill(background)
            )
            .contentShape(Rectangle())
            .scaleEffect(pressed ? 0.95 : 1)
            .opacity(isEnabled ? 1 : 0.5)
            .onHover { over = $0 }
            .animation(Theme.hoverAnimation, value: hovering)
            .animation(Theme.pressAnimation, value: pressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Color(nsColor: .windowBackgroundColor)
        case .secondary: return .primary
        case .quiet: return hovering ? .primary : .secondary
        case .destructive: return .red
        }
    }

    private var background: Color {
        switch kind {
        case .primary: return Color.primary.opacity(pressed ? 0.65 : hovering ? 0.95 : 0.82)
        case .secondary: return Color.primary.opacity(pressed ? 0.13 : hovering ? 0.09 : 0.055)
        case .quiet: return Color.primary.opacity(pressed ? 0.1 : hovering ? 0.06 : 0)
        case .destructive: return Color.red.opacity(pressed ? 0.16 : hovering ? 0.09 : 0)
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovering ? .primary : .secondary)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hovering ? 0.08 : 0))
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(Theme.hoverAnimation, value: hovering)
            .animation(Theme.pressAnimation, value: configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var hovering: Bool?
    let action: () -> Void
    @State private var over = false

    init(symbol: String, help: String, hovering: Bool? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.hovering = hovering
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(IconButtonStyle(hovering: hovering ?? over))
        .onHover { over = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Sheets

struct SheetHeader: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            IconButton(symbol: "xmark", help: L("닫기"), action: onClose)
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
    }
}

/// Lets any empty part of a window drag the window, including a panel that never
/// becomes key.
struct WindowDragArea: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}

/// Root wrapper for a sheet window: material fills the whole (title-bar-less) window.
struct SheetContainer<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: width)
            .font(.system(size: 12.5))
            .background {
                ZStack {
                    VisualEffect(material: .popover)
                    WindowDragArea()
                }
                .ignoresSafeArea()
            }
    }
}
