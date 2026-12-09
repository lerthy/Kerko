import SwiftUI

/// The app targets iOS. These wrappers keep the project compiling on macOS too, so the unit-test suite can run
/// on "My Mac" when no iOS Simulator runtime is installed.
extension View {
    func kInlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    func kEmailInput() -> some View {
        #if os(iOS)
        self.keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.emailAddress)
        #else
        self.autocorrectionDisabled()
        #endif
    }

    func kDecimalKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    func kNoAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }

    func kFullScreenCover<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, content: content)
        #else
        sheet(item: item, content: content)
        #endif
    }
}

enum Pasteboard {
    static func copy(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }

    static func string() -> String? {
        #if os(iOS)
        UIPasteboard.general.string
        #else
        NSPasteboard.general.string(forType: .string)
        #endif
    }
}

extension Image {
    init(cgImage: CGImage, label: String) {
        self.init(decorative: cgImage, scale: 1)
    }
}

/// Animations that switch off when the user turns on Reduce Motion in Settings → Accessibility.
private struct MotionAwareAnimation<V: Equatable>: ViewModifier {
    let animation: Animation?
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// Like `.animation(_:value:)`, but does nothing when Reduce Motion is on.
    func kAnimation<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(MotionAwareAnimation(animation: animation, value: value))
    }

    /// Slide-and-fade transitions become a plain fade under Reduce Motion.
    func kTransition(_ transition: AnyTransition, reduceMotion: Bool) -> some View {
        self.transition(reduceMotion ? .opacity : transition)
    }
}

/// `withAnimation`, skipped when Reduce Motion is on.
func kWithAnimation(reduceMotion: Bool, _ body: () -> Void) {
    if reduceMotion { body() } else { withAnimation { body() } }
}
