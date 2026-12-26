import SwiftUI

@main
struct KyuvaApp: App {
#if DEBUG
    // Validate explicit QA routing before SwiftUI can create any Settings model.
    private let automationConfiguration = try! QAAutomationConfiguration.current()
#endif
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            SettingsView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(kyuvaText("Open Kyuva…")) {
                    NotificationCenter.default.post(name: .showSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu(kyuvaText("Teleprompter")) {
                Button(kyuvaText("Open Prompt")) {
                    NotificationCenter.default.post(name: .showOverlay, object: nil)
                }

                Divider()

                Button(kyuvaText("Toggle Voice Follow")) {
                    NotificationCenter.default.post(name: .toggleVoiceFollow, object: nil)
                }

                Button(kyuvaText("Move to Next Display")) {
                    appDelegate.moveOverlayToNextDisplay()
                }
            }
        }
    }
}
