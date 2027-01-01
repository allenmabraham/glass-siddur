import SwiftUI

@main
struct SiddurApp: App {
    @State private var settings = ReadingSettings.shared
    @State private var library = UserLibrary.shared
    @State private var location = LocationService.shared
    @State private var device = DeviceContext.shared
    @State private var chumash = ChumashSettings.shared
    @State private var progress = ShnayimMikraProgress.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
                .environment(chumash)
                .environment(progress)
                .environment(location)
                .environment(device)
                .modifier(HingeObserver())
                .modifier(AppColorSchemeReader())
                .preferredColorScheme(settings.theme.colorScheme)
                .tint(.brand)
                .onChange(of: settings.useLocation, initial: true) { _, enabled in
                    location.setEnabled(enabled)
                }
        }
        #if os(macOS)
        .defaultSize(width: 420, height: 880)
        #endif
    }
}

extension ReaderTheme {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light, .sepia: .light
        case .dark: .dark
        }
    }
}

extension View {
    /// Light, sepia or dark, for the root of a sheet: a presented sheet otherwise keeps
    /// the scheme it was presented with until it is dismissed.
    func readerTheme() -> some View { modifier(ReaderThemeModifier()) }
}

private struct ReaderThemeModifier: ViewModifier {
    @Environment(ReadingSettings.self) private var settings
    @Environment(\.appColorScheme) private var appColorScheme
    func body(content: Content) -> some View {
        // Once given a scheme, a sheet keeps it when the preference becomes nil, so
        // System is passed on as the scheme the app's window resolved.
        content.preferredColorScheme(settings.theme.colorScheme ?? appColorScheme)
    }
}

/// The app window's color scheme, for sheets: under System it is the device's, and it
/// follows the device while a sheet is open.
private struct AppColorSchemeReader: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        content.environment(\.appColorScheme, colorScheme)
    }
}

extension EnvironmentValues {
    @Entry var appColorScheme: ColorScheme? = nil
}
