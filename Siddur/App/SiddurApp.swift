import SwiftUI

@main
struct SiddurApp: App {
    @State private var settings = ReadingSettings.shared
    @State private var library = UserLibrary.shared
    @State private var location = LocationService.shared
    @State private var device = DeviceContext.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
                .environment(location)
                .environment(device)
                .modifier(HingeObserver())
                .preferredColorScheme(settings.theme.colorScheme)
                .tint(.brand)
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
    func body(content: Content) -> some View {
        content.preferredColorScheme(settings.theme.colorScheme)
    }
}
