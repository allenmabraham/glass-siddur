import SwiftUI
import Observation

struct SettingsView: View {
    @Environment(ReadingSettings.self) private var settings
    @Environment(LocationService.self) private var location
    @Environment(DeviceContext.self) private var device
    @Environment(ChumashSettings.self) private var chumash
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = settings
        @Bindable var chumash = chumash
        NavigationStack {
            Form {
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

                Section {
                    Toggle("Use location for sunrise & sunset", isOn: $settings.useLocation)
                        .onChange(of: settings.useLocation) { _, on in if on { location.requestIfNeeded() } }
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

                Section {
                    Picker("Weekly parsha", selection: $chumash.israelSchedule) {
                        Text("Diaspora").tag(false)
                        Text("Israel").tag(true)
                    }
                    Picker("Reading structure", selection: $chumash.mode) {
                        ForEach(ShnayimMikraMode.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Rashi", selection: $chumash.rashi) {
                        ForEach(RashiDisplay.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Torah reading")
                } footer: {
                    Text("The Diaspora keeps an eighth day of Pesach and a second day of Shavuot, so some years its parshiyot are joined differently from Israel's until they meet again.")
                }

                Section {
                    LabeledContent("Prayers included", value: "\(Nusach.allCases.reduce(0) { $0 + BundledTexts.count(for: $1) })")
                    LabeledContent("Chumash", value: "54 parshiyot · \(ChumashLibrary.bundleSize.formatted(.byteCount(style: .file)))")
                    ForEach(Nusach.allCases) { n in
                        LabeledContent(n.displayName, value: "\(BundledTexts.count(for: n))")
                    }
                } header: {
                    Text("Offline")
                } footer: {
                    Text("Every prayer of every nusach, and the Five Books with Onkelos, Rashi and English, are built into the app. Nothing needs to be downloaded, and no connection is required.")
                }

                Section("About") {
                    Link(destination: URL(string: "https://www.sefaria.org")!) {
                        LabeledContent("Texts", value: "Sefaria")
                    }
                    LabeledContent("Hebrew", value: "Metsudah Siddur (1981)")
                    LabeledContent("Translation", value: "Based on the Metsudah linear siddur, Avrohom Davis")
                    LabeledContent("Mikra", value: "Miqra according to the Masorah (CC BY-SA)")
                    LabeledContent("Onkelos, Rashi, Chumash English", value: "Metsudah Publications, 2009 (CC BY, CC BY-NC)")
                    LabeledContent("Hebrew fonts", value: "Frank Ruhl Libre, David Libre, Noto Serif Hebrew (OFL)")
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop(style: .home))
            .navigationTitle("Settings")
            .inlineTitle()
            .toolbar {
                HorizontalBarOnly {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.buttonStyle(.glassProminent).tint(.brand)
                    }
                }
            }
        }
    }
}
