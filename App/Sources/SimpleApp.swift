import SwiftUI

@main
struct SimpleApp: App {
    @State private var progressStore = ProgressStore()
    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(progressStore)
                .environment(settings)
                .preferredColorScheme(settings.appearance.colorScheme)
                .onAppear {
                    syncFeedbackSettings()
                }
                .onChange(of: settings.soundEnabled) { _, _ in
                    syncFeedbackSettings()
                }
                .onChange(of: settings.hapticsConfig) { _, _ in
                    syncFeedbackSettings()
                }
        }
    }

    private func syncFeedbackSettings() {
        SoundEngine.shared.isEnabled = settings.soundEnabled
        Haptics.shared.config = settings.hapticsConfig
    }
}
