import SwiftUI
import Observation

struct SettingsView: View {
    @Environment(ReadingSettings.self) private var settings
    @Environment(LocationService.self) private var location
    @Environment(DeviceContext.self) private var device
    @Environment(ChumashSettings.self) private var chumash
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        NavigationStack {
            CreaseReader { pages in
                Group {
                    if let pages {
                        HStack(spacing: pages.gutter) {
                            form { nusachSection; readingSection; timesSection }
                                .frame(width: pages.left)
                                .environment(\.layoutDirection, direction)
                            form { torahSection; offlineSection; aboutSection }
                                .frame(width: pages.right)
                                .environment(\.layoutDirection, direction)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    } else {
                        form { nusachSection; readingSection; timesSection; torahSection; offlineSection; aboutSection }
                    }
                }
                .navigationTitle(pages == nil ? "Settings" : "")
            }
            .background(Backdrop(style: .home))
            .inlineTitle()
            .toolbar {
                HorizontalBarOnly {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.buttonStyle(.glassProminent).tint(.brand)
                    }
                }
            }
        }
        .readerTheme()
    }

    private func form(@ViewBuilder _ content: () -> some View) -> some View {
        Form(content: content).scrollContentBackground(.hidden)
    }

    @ViewBuilder private var nusachSection: some View {
        @Bindable var settings = settings
        Section("Nusach") {
            Picker("Prayer rite", selection: $settings.nusach) {
                ForEach(Nusach.allCases) { n in
                    VStack(alignment: .leading) {
                        Text("\(n.displayName) · \(n.hebrewName)")
                        Text(n.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(n)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    @ViewBuilder private var readingSection: some View {
        @Bindable var settings = settings
        Section {
            Picker(device.isFoldable ? "Language when closed" : "Language", selection: $settings.languageMode) {
                ForEach(LanguageMode.allCases) { Text($0.label).tag($0) }
            }
            if device.isFoldable {
                Toggle("Choose separately when opened", isOn: $settings.separateOpenLanguage)
                Picker("Language when opened", selection: $settings.openLanguageMode) {
                    ForEach(LanguageMode.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!settings.separateOpenLanguage)
            }
            Picker("Bilingual layout", selection: $settings.bilingualLayout) {
                ForEach(BilingualLayout.allCases) { Text($0.label).tag($0) }
            }
            Picker("Appearance", selection: $settings.theme) {
                ForEach(ReaderTheme.allCases) { Text($0.label).tag($0) }
            }
            NavigationLink {
                HebrewTypefaceList()
            } label: {
                LabeledContent("Hebrew typeface", value: settings.hebrewFont.displayName)
            }
            Toggle("Keep screen awake while reading", isOn: $settings.keepScreenAwake)
        } header: {
            Text("Reading")
        } footer: {
            if device.isFoldable {
                Text("Closed, the siddur shows the Hebrew alone, as on paper. Opened, the two pages have room for the translation beside it. Turn the separate choice off to read the same way on both screens.")
            } else {
                Text("Hebrew alone by default, as on paper. Add the English here or with the language switch on the Today screen.")
            }
        }
    }

    @ViewBuilder private var timesSection: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Use location for sunrise & sunset", isOn: $settings.useLocation)
            if settings.useLocation {
                let m = JewishClock(location: location.coordinate).moment()
                if let rise = m.sunrise, let set = m.sunset {
                    LabeledContent("Sunrise", value: rise.formatted(date: .omitted, time: .shortened))
                    LabeledContent("Sunset", value: set.formatted(date: .omitted, time: .shortened))
                } else if !location.isAuthorized {
                    Text("Location access is off. Enable it in Settings to compute local times.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Waiting for location…").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Prayer times")
        } footer: {
            Text("Without location, the app assumes sunrise at 6:00 and sunset at 18:30 when choosing the service to suggest.")
        }
    }

    @ViewBuilder private var torahSection: some View {
        @Bindable var chumash = chumash
        Section {
            Picker("Weekly parsha", selection: $chumash.israelSchedule) {
                Text("Diaspora").tag(false)
                Text("Israel").tag(true)
            }
            Picker("Reading structure", selection: $chumash.mode) {
                ForEach(ShnayimMikraMode.allCases) { Text($0.title).tag($0) }
            }
            Picker("Parsha names", selection: $chumash.englishNames) {
                Text("עברית").tag(false)
                Text("English").tag(true)
            }
            Picker("Rashi", selection: $chumash.rashi) {
                ForEach(RashiDisplay.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Rashi in Rashi script", isOn: $chumash.rashiScript)
        } header: {
            Text("Torah reading")
        } footer: {
            Text("The Diaspora keeps an eighth day of Pesach and a second day of Shavuot, so some years its parshiyot are joined differently from Israel's until they meet again.")
        }
    }

    @ViewBuilder private var offlineSection: some View {
        Section {
            LabeledContent("Prayers included", value: "\(Nusach.allCases.reduce(0) { $0 + BundledTexts.count(for: $1) })")
            LabeledContent("Chumash", value: "54 parshiyot · \(ChumashLibrary.bundleSize.formatted(.byteCount(style: .file)))")
            ForEach(Nusach.allCases) { n in
                LabeledContent(n.displayName, value: "\(BundledTexts.count(for: n))")
            }
        } header: {
            Text("Offline")
        } footer: {
            Text("The available prayer texts and the Five Books with Onkelos, Rashi and English are built into the app. Some prayers lack text or English translations. Reading does not require a connection.")
        }
    }

    @ViewBuilder private var aboutSection: some View {
        Section("About") {
            Link("Privacy Policy", destination: URL(string: "https://raw.githubusercontent.com/allenmabraham/glass-siddur/main/docs/privacy-policy.md")!)
            Link(destination: URL(string: "https://www.sefaria.org")!) {
                LabeledContent("Texts", value: "Sefaria")
            }
            LabeledContent("Hebrew", value: "Metsudah Siddur (1981)")
            LabeledContent("Translation", value: "Based on the Metsudah linear siddur, Avrohom Davis")
            LabeledContent("Mikra", value: "Miqra according to the Masorah (CC BY-SA)")
            LabeledContent("Onkelos, Rashi, Chumash English", value: "Metsudah Publications, 2009 (CC BY, CC BY-NC)")
            LabeledContent("Hebrew fonts", value: "Ezra SIL, Noto Serif Hebrew, Noto Rashi Hebrew, Cardo, Frank Ruhl Libre, David Libre (OFL)")
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
        }
    }
}

/// Every Hebrew face set in a pasuk with its ta'amim, those that carry them all first.
struct HebrewTypefaceList: View {
    @Environment(ReadingSettings.self) private var settings

    private let sample = "בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים אֵ֥ת הַשָּׁמַ֖יִם"

    var body: some View {
        CreaseReader { pages in
            Group {
                if let pages {
                    HStack(spacing: pages.gutter) {
                        list { withCantillation }.frame(width: pages.left)
                        list { vowelsOnly }.frame(width: pages.right)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                } else {
                    list { withCantillation; vowelsOnly }
                }
            }
            .navigationTitle(pages == nil ? "Hebrew typeface" : "")
        }
        .background(Backdrop(style: .home))
        .inlineTitle()
    }

    private func list(@ViewBuilder _ content: () -> some View) -> some View {
        List(content: content).scrollContentBackground(.hidden)
    }

    private var withCantillation: some View {
        Section {
            rows(FontCatalog.hebrew.filter(\.hasCantillation))
        } header: {
            Text("Nikud and ta'amim")
        } footer: {
            Text("These faces place every vowel and cantillation mark themselves, so the Torah and the siddur read cleanly.")
        }
    }

    private var vowelsOnly: some View {
        Section {
            rows(FontCatalog.hebrew.filter { !$0.hasCantillation })
        } header: {
            Text("Nikud only")
        } footer: {
            Text("These faces have no cantillation marks. With ta'amim shown, the marks are borrowed from another font and may sit unevenly.")
        }
    }

    private func rows(_ choices: [FontChoice]) -> some View {
        ForEach(choices) { choice in
            Button {
                withAnimation(.snappy) { settings.hebrewFontID = choice.id }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: sample)
                            .font(choice.font(size: 24))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, .rightToLeft)
                        Text(choice.note.map { "\(choice.displayName) · \($0)" } ?? choice.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.brand)
                        .opacity(settings.hebrewFontID == choice.id ? 1 : 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(choice.displayName)
            .accessibilityAddTraits(settings.hebrewFontID == choice.id ? .isSelected : [])
        }
    }
}
