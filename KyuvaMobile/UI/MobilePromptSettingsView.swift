import SwiftUI

struct MobilePromptSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let runtime: MobileRuntime
    private let controller: ScrollController?
    @ObservedObject private var proStore: ProEntitlementStore
    @AppStorage private var fontSize: Double
    @AppStorage private var textAlignment: Int
    @AppStorage private var fontFamily: Int
    @AppStorage private var mirrorText: Bool
    @AppStorage private var stageDirectionStyle: Int
    @AppStorage private var paceMode: Int
    @AppStorage private var fixedSpeed: Double
    @AppStorage private var wordsPerMinute: Double
    @AppStorage private var targetDuration: Double
    @State private var proMessage: String?

    init(runtime: MobileRuntime, controller: ScrollController? = nil) {
        self.controller = controller
        self.runtime = runtime
        _proStore = ObservedObject(wrappedValue: runtime.proStore)
        _fontSize = AppStorage(wrappedValue: 34.0, "fontSize", store: runtime.userDefaults)
        _textAlignment = AppStorage(wrappedValue: 1, "textAlignment", store: runtime.userDefaults)
        _fontFamily = AppStorage(wrappedValue: 0, "fontFamily", store: runtime.userDefaults)
        _mirrorText = AppStorage(wrappedValue: false, "mirrorText", store: runtime.userDefaults)
        _stageDirectionStyle = AppStorage(wrappedValue: 1, "stageDirectionStyle", store: runtime.userDefaults)
        _paceMode = AppStorage(wrappedValue: ScrollPaceMode.fixedSpeed.rawValue, ScrollController.paceModeDefaultsKey, store: runtime.userDefaults)
        _fixedSpeed = AppStorage(wrappedValue: 50.0, ScrollController.speedDefaultsKey, store: runtime.userDefaults)
        _wordsPerMinute = AppStorage(wrappedValue: 150.0, ScrollController.wordsPerMinuteDefaultsKey, store: runtime.userDefaults)
        _targetDuration = AppStorage(wrappedValue: 300.0, ScrollController.targetDurationDefaultsKey, store: runtime.userDefaults)
    }

    var body: some View {
        Form {
            Section(kyuvaText("Reading")) {
                LabeledContent(kyuvaText("Text size"), value: kyuvaText("%d pt", Int(fontSize)))
                Slider(value: $fontSize, in: 22...72, step: 1)
                    .accessibilityLabel(kyuvaText("Text size"))
                    .accessibilityValue(kyuvaText("%d points", Int(fontSize)))

                Picker(kyuvaText("Typeface"), selection: $fontFamily) {
                    Text(kyuvaText("System")).tag(0)
                    Text(kyuvaText("Monospaced")).tag(1)
                    Text(kyuvaText("Serif")).tag(2)
                    Text(kyuvaText("Rounded")).tag(3)
                }
                .pickerStyle(.navigationLink)

                Picker(kyuvaText("Alignment"), selection: $textAlignment) {
                    Text(kyuvaText("Leading")).tag(0)
                    Text(kyuvaText("Center")).tag(1)
                    Text(kyuvaText("Trailing")).tag(2)
                }
                .pickerStyle(.navigationLink)

                Toggle(kyuvaText("Mirror for teleprompter glass"), isOn: $mirrorText)

                Picker(kyuvaText("Stage directions"), selection: $stageDirectionStyle) {
                    Text(kyuvaText("Normal")).tag(0)
                    Text(kyuvaText("Dimmed")).tag(1)
                    Text(kyuvaText("Hidden")).tag(2)
                }
            }

            if let controller {
                SessionPaceSection(controller: controller)
            } else {
                PaceSection(paceMode: $paceMode, fixedSpeed: $fixedSpeed,
                            wordsPerMinute: $wordsPerMinute, targetDuration: $targetDuration)
            }

            Section(runtime.commerceEnabled ? "Kyuva Pro" : kyuvaText("Voice Follow")) {
                Label(
                    proAccessLabel,
                    systemImage: runtime.commerceEnabled ? "sparkles" : "waveform"
                )

                Text(proDescription)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if runtime.commerceEnabled {
                    if proStore.accessState == .locked {
                        Button(kyuvaText("Start 7-Day Trial")) {
                            proStore.startTrial()
                        }
                    }

                    if proStore.accessState != .purchased {
                        Button(proPurchaseLabel) {
                            Task {
                                proMessage = message(for: await proStore.purchaseLifetime())
                            }
                        }
                        .disabled(
                            proStore.lifetimeProduct == nil ||
                            proStore.isLoading ||
                            proStore.isProcessingTransaction
                        )
                    }

                    Button(kyuvaText("Restore Purchase")) {
                        Task {
                            proMessage = await proStore.restorePurchases()
                                ? kyuvaText("Your lifetime purchase was restored.")
                                : kyuvaText("No verified lifetime purchase was found.")
                        }
                    }
                    .disabled(proStore.isLoading || proStore.isProcessingTransaction)
                }

                if let proMessage {
                    Text(proMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Text(kyuvaText("Scripts and settings stay on this device. Kyuva has no account, analytics, ads, or required cloud service."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Kyuva") {
                Link(
                    kyuvaText("Website"),
                    destination: URL(string: "https://kiku-jw.github.io/kyuva-landing/")!
                )
                Link(kyuvaText("Rate Kyuva"), destination: ReviewPromptPolicy.appStoreReviewURL)
                Link(
                    kyuvaText("Send Feedback"),
                    destination: URL(string: "mailto:support@kikuai.dev")!
                )
            }
            .disabled(runtime.isQA)
        }
        .navigationTitle(kyuvaText("Prompt Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(kyuvaText("Done")) { dismiss() }
            }
        }
        .task {
            await proStore.prepare()
        }
    }

    private var proAccessLabel: String {
        switch proStore.accessState {
        case .openPreview:
            return kyuvaText("Voice Follow")
        case .purchased:
            return kyuvaText("Lifetime Pro Unlocked")
        case .trial(let daysRemaining):
            return kyuvaText("Pro Trial · Days left: %d", daysRemaining)
        case .locked:
            return "Kyuva Pro"
        }
    }

    private var proPurchaseLabel: String {
        if let displayPrice = proStore.displayPrice {
            return kyuvaText("Unlock Forever · %@", displayPrice)
        }
        return kyuvaText("Unlock Forever")
    }

    private var proDescription: String {
        if runtime.commerceEnabled {
            return kyuvaText("Voice Follow is the first Pro feature. Unlock it with a one-time purchase or try it free for seven days.")
        }
        return kyuvaText("Kyuva follows your spoken position using on-device speech recognition. Your script and speech stay on this device.")
    }

    private func message(for outcome: ProPurchaseOutcome) -> String {
        switch outcome {
        case .purchased:
            return kyuvaText("Lifetime Pro is unlocked.")
        case .pending:
            return kyuvaText("The purchase is pending Apple approval.")
        case .cancelled:
            return kyuvaText("Purchase cancelled.")
        case .unavailable:
            return kyuvaText("The lifetime product is not available.")
        case .failed:
            return kyuvaText("Apple could not complete the purchase.")
        }
    }
}

private struct SessionPaceSection: View {
    @ObservedObject var controller: ScrollController

    var body: some View {
        PaceSection(
            paceMode: Binding(
                get: { controller.paceMode.rawValue },
                set: { rawValue in
                    if let mode = ScrollPaceMode(rawValue: rawValue) {
                        controller.setPaceMode(mode)
                    }
                }
            ),
            fixedSpeed: Binding(
                get: { controller.fixedScrollSpeed },
                set: { controller.setPaceValue($0, for: .fixedSpeed) }
            ),
            wordsPerMinute: Binding(
                get: { controller.wordsPerMinute },
                set: { controller.setPaceValue($0, for: .wordsPerMinute) }
            ),
            targetDuration: Binding(
                get: { controller.targetDurationSeconds },
                set: { controller.setPaceValue($0, for: .targetDuration) }
            )
        )
    }
}

private struct PaceSection: View {
    @Binding var paceMode: Int
    @Binding var fixedSpeed: Double
    @Binding var wordsPerMinute: Double
    @Binding var targetDuration: Double

    var body: some View {
        Section(kyuvaText("Pace")) {
            Picker(kyuvaText("Pace mode"), selection: $paceMode) {
                Text(kyuvaText("Fixed")).tag(ScrollPaceMode.fixedSpeed.rawValue)
                Text(kyuvaText("Words/min")).tag(ScrollPaceMode.wordsPerMinute.rawValue)
                Text(kyuvaText("Finish time")).tag(ScrollPaceMode.targetDuration.rawValue)
            }
            .pickerStyle(.navigationLink)
            switch ScrollPaceMode(rawValue: paceMode) ?? .fixedSpeed {
            case .fixedSpeed:
                LabeledContent(kyuvaText("Speed"), value: "\(Int(fixedSpeed))")
                Slider(value: $fixedSpeed, in: 10...200, step: 5)
                    .accessibilityLabel(kyuvaText("Scroll speed"))
                    .accessibilityValue(kyuvaText("%d pixels per second", Int(fixedSpeed)))
            case .wordsPerMinute:
                LabeledContent(kyuvaText("Words per minute"), value: "\(Int(wordsPerMinute))")
                Slider(value: $wordsPerMinute, in: 60...240, step: 5)
                    .accessibilityLabel(kyuvaText("Reading pace"))
                    .accessibilityValue(kyuvaText("%d words per minute", Int(wordsPerMinute)))
            case .targetDuration:
                LabeledContent(kyuvaText("Finish in"), value: durationLabel)
                Slider(value: $targetDuration, in: 30...3_600, step: 30)
                    .accessibilityLabel(kyuvaText("Finish time"))
                    .accessibilityValue(durationLabel)
            }
        }
    }

    private var durationLabel: String {
        let seconds = Int(targetDuration.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
