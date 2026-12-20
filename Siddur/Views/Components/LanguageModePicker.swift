import SwiftUI

/// Keep the system's selection, keyboard and VoiceOver behavior. At large
/// text sizes, a menu can show the full labels without shrinking the type.
struct LanguageModePicker: View {
    @Binding var mode: LanguageMode
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let picker = Picker("Language", selection: $mode) {
            ForEach(LanguageMode.allCases) { candidate in
                Text(candidate.label).tag(candidate)
                    .accessibilityLabel(candidate == .hebrew ? "Hebrew only" : candidate == .english ? "English only" : "Hebrew and English")
            }
        }
        Group {
            if typeSize.isAccessibilitySize {
                picker.pickerStyle(.menu)
            } else {
                picker.pickerStyle(.segmented)
            }
        }
        .sensoryFeedback(.selection, trigger: mode)
    }
}

/// The selected rite stays legible even on a single page of an open Duo.
struct NusachPicker: View {
    @Binding var nusach: Nusach

    var body: some View {
        Menu {
            Picker("Nusach", selection: $nusach) {
                ForEach(Nusach.allCases) { candidate in
                    Text("\(candidate.displayName) · \(candidate.hebrewName)").tag(candidate)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "books.vertical").foregroundStyle(Color.brand)
                Text(nusach.displayName).fontWeight(.medium)
                Spacer(minLength: 0)
                Text(nusach.hebrewName).foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Nusach")
        .accessibilityValue(nusach.displayName)
        .sensoryFeedback(.selection, trigger: nusach)
    }
}
