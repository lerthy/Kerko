import SwiftUI

/// Kërko brand mark: a rounded tile with a bold "K".
struct KMark: View {
    var size: CGFloat = 36

    var body: some View {
        Text("K")
            .font(.system(size: size * 0.58, weight: .heavy, design: .rounded))
            .foregroundStyle(KColor.textOnAccent)
            .frame(width: size, height: size)
            .background(KColor.accent, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct KWordmark: View {
    var body: some View {
        HStack(spacing: KSpacing.s) {
            KMark(size: 32)
            Text("Kërko").font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(KColor.textPrimary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kërko")
    }
}

/// Initials in a soft circle.
struct Avatar: View {
    let name: String
    var size: CGFloat = 40

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
            .foregroundStyle(KColor.accent)
            .frame(width: size, height: size)
            .background(KColor.accentSoft, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Language switcher. Shown on the welcome screen and (as a full picker) in Profile.
struct LanguageMenu: View {
    @Environment(LanguageStore.self) private var language

    var body: some View {
        @Bindable var language = language
        Menu {
            Picker("Language", selection: $language.choice) {
                ForEach(LanguageChoice.allCases) { LanguageChoiceLabel(choice: $0).tag($0) }
            }
        } label: {
            Label("Language", systemImage: "globe")
        }
        .accessibilityHint(Text(verbatim: language.choice.endonym ?? ""))
    }
}

/// "English", "Shqip" (each language in its own name), or "System default".
struct LanguageChoiceLabel: View {
    let choice: LanguageChoice
    var body: some View {
        if let name = choice.endonym { Text(verbatim: name) } else { Text("System default") }
    }
}
