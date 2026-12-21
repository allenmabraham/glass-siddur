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
