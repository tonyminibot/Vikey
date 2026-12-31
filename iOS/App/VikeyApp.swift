import SwiftUI
import Security

@main
struct VikeyApp: App {
    init() {
        VKSettings.register()
        Self.forgetVoiceKey()
    }

    /// Voice input is gone (D79), and with it the only way to delete the OpenAI key it kept: delete it here.
    /// Only that one Keychain item; nothing happens when there is none.
    static func forgetVoiceKey() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "com.devuap.vikey.openai", kSecAttrAccount as String: "api-key"]
        SecItemDelete(q as CFDictionary)
    }
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

struct RootView: View {
    @AppStorage("didOnboard") private var didOnboard = false
    @Environment(\.openURL) private var openURL
    var body: some View {
        Group {
            if didOnboard || ProcessInfo.processInfo.arguments.contains("-SkipOnboarding") {
                MainView()
            } else {
                OnboardingView { didOnboard = true }
            }
        }
        // The keyboard's nudge: vikey://review (the App Store's review page).
        .onOpenURL { url in ReviewPrompt.handle(url, openURL: openURL) }
    }
}
