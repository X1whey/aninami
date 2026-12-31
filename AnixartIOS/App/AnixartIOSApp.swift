import SwiftUI

@main
struct AnixartIOSApp: App {
    @StateObject private var session = SessionStore()
    @StateObject private var settings = SettingsStore()

    init() {
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024,
                                   diskCapacity: 512 * 1024 * 1024,
                                   diskPath: "anixart_images")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .tint(settings.theme.accent)
        }
    }
}
