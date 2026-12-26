import AppKit
import SwiftUI

private let studioAccent = Color(red: 0.79, green: 0.81, blue: 1.0)

private enum StudioInspectorPane: String, CaseIterable, Identifiable {
    case prompt = "Prompt"
    case shortcuts = "Shortcuts"
    case about = "About"

    var id: String { rawValue }
}

struct SettingsView: View {
    @StateObject private var scriptManager = ScriptManager.shared
    @ObservedObject private var proStore = ProEntitlementStore.shared

    @State private var searchText = ""
    @State private var inspectorPane = StudioInspectorPane.prompt
    @State private var showDeleteConfirmation = false
    @State private var scriptToDelete: UUID?
    @State private var proMessage: String?

    @AppStorage("overlayOpacity") private var opacity = 0.85
    @AppStorage("fontSize") private var fontSize = 18.0
    @AppStorage("scrollSpeed") private var scrollSpeed = 50.0
    @AppStorage("overlayWidth") private var overlayWidth = 350.0
    @AppStorage("overlayHeight") private var overlayHeight = 150.0
    @AppStorage("textAlignment") private var textAlignment = 1
    @AppStorage("fontFamily") private var fontFamily = 0
    @AppStorage("mirrorText") private var mirrorText = false
    @AppStorage("stageDirectionStyle") private var stageDirectionStyle = 1
    @AppStorage(ScrollController.paceModeDefaultsKey) private var scrollPaceMode = ScrollPaceMode.fixedSpeed.rawValue
    @AppStorage(ScrollController.wordsPerMinuteDefaultsKey) private var wordsPerMinute = 150.0
    @AppStorage(ScrollController.targetDurationDefaultsKey) private var targetDurationSeconds = 300.0
    @AppStorage("focusModeIntensity") private var focusModeIntensity = 0
    @AppStorage("endBehavior") private var endBehavior = 0

    private var filteredScripts: [Script] {
        scriptManager.scripts(matching: searchText)
    }

    var body: some View {
        NavigationSplitView {
            scriptLibrary
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            HSplitView {
                editor
                    .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)

                inspector
                    .frame(minWidth: 280, idealWidth: 300, maxWidth: 340, maxHeight: .infinity)
            }
        }
        .navigationTitle("Kyuva")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    scriptManager.importScript()
                } label: {
                    Label(kyuvaText("Import"), systemImage: "square.and.arrow.down")
                }
                .disabled(scriptManager.loadError != nil)

                Button {
                    showPrompt()
                } label: {
                    Label(kyuvaText("Open Prompt"), systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(studioAccent)
                .foregroundStyle(.black)
                .disabled(scriptManager.selectedScript?.lines.isEmpty != false)
            }
        }
        .tint(studioAccent)
        .frame(minWidth: 920, minHeight: 580)
        .task {
            await proStore.prepare()
        }
        .alert(kyuvaText("Delete this script?"), isPresented: $showDeleteConfirmation) {
            Button(kyuvaText("Cancel"), role: .cancel) {
                scriptToDelete = nil
            }
            Button(kyuvaText("Delete"), role: .destructive) {
                deletePendingScript()
            }
        } message: {
            Text(kyuvaText("This cannot be undone."))
        }
    }

    @ViewBuilder
    private var saveStatus: some View {
        switch scriptManager.saveState {
        case .pending:
            Label(kyuvaText("Unsaved changes"), systemImage: "pencil.circle")
        case .saving:
            Label(kyuvaText("Saving…"), systemImage: "arrow.triangle.2.circlepath")
        case .saved:
            Label(kyuvaText("Saved locally"), systemImage: "checkmark.circle")
        case .failed(let message):
            HStack(spacing: 8) {
                Label(kyuvaText("Not saved"), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .help(message)
                Button(scriptManager.loadError == nil ? kyuvaText("Retry Save") : kyuvaText("Retry Opening")) {
                    scriptManager.retrySave()
                }
                    .buttonStyle(.borderless)
            }
        }
    }

    private var scriptLibrary: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kyuvaText("Scripts"))
                        .font(.title2.bold())
                    Text(kyuvaText("Stored only on this Mac"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    scriptManager.createNewScript()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("n", modifiers: .command)
                .help(kyuvaText("New script (⌘N)"))
                .accessibilityLabel(kyuvaText("New script"))
                .disabled(scriptManager.loadError != nil)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            // Filtering can deselect the sidebar row without changing the live prompt.
            List(selection: Binding<UUID?>(
                get: { scriptManager.visibleSelection(matching: searchText) },
                set: { id in
                    if let id { scriptManager.selectedScriptId = id }
                }
            )) {
                ForEach(filteredScripts) { script in
                    ScriptLibraryRow(script: script)
                        .tag(script.id)
                        .contextMenu {
                            Button(kyuvaText("Export")) {
                                scriptManager.exportScript(script)
                            }
                            Divider()
                            Button(kyuvaText("Delete"), role: .destructive) {
                                requestDelete(script.id)
                            }
                            .disabled(scriptManager.scripts.count <= 1)
                        }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $searchText, placement: .sidebar, prompt: kyuvaText("Search scripts"))
            .onChange(of: scriptManager.selectedScriptId) { _ in
                // Reveal a newly created or imported script outside the current search.
                searchText = scriptManager.searchRevealingSelection(searchText)
            }

            if scriptManager.loadError == nil && !searchText.isEmpty && filteredScripts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(kyuvaText("No matching scripts"))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Button(kyuvaText("Clear Search")) { searchText = "" }
                }
                .padding(16)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var editor: some View {
        if let script = scriptManager.selectedScript {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    TextField(
                        kyuvaText("Script title"),
                        text: nameBinding(for: script.id)
                    )
                        .textFieldStyle(.plain)
                        .font(.title2.weight(.semibold))
                        .accessibilityLabel(kyuvaText("Script title"))

                    Button {
                        scriptManager.exportScript(script)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .help(kyuvaText("Export script"))
                    .accessibilityLabel(kyuvaText("Export script"))

                    Button {
                        requestDelete(script.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(kyuvaText("Delete script"))
                    .accessibilityLabel(kyuvaText("Delete script"))
                    .disabled(scriptManager.scripts.count <= 1)
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 10)

                HStack(spacing: 16) {
                    Label(
                        kyuvaText("Words: %d", script.wordCount(excludingStageDirections: false)),
                        systemImage: "text.word.spacing"
                    )
                    if !script.lines.isEmpty {
                        Label(estimatedDuration(for: script), systemImage: "clock")
                    }
                    Spacer()
                    saveStatus
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
                .padding(.bottom, 14)

                Divider()

                TextEditor(text: contentBinding(for: script.id))
                    .font(.system(size: 16, design: .default))
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if script.content.isEmpty {
                            Text(kyuvaText("Script text"))
                                .font(.system(size: 16))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 5)
                                .accessibilityHidden(true)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .background(Color(nsColor: .textBackgroundColor))
                    .accessibilityLabel(kyuvaText("Script text"))

                Divider()

                HStack(spacing: 8) {
                    Image(systemName: "text.badge.checkmark")
                        .foregroundStyle(.secondary)
                    Text(kyuvaText("Put stage directions on their own line inside [square] or (round) brackets."))
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(kyuvaText("Open Prompt")) {
                        showPrompt()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(studioAccent)
                    .foregroundStyle(.black)
                    .disabled(script.lines.isEmpty)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Color(nsColor: .controlBackgroundColor))
        } else {
            VStack(spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                if let error = scriptManager.loadError {
                    Text(kyuvaText("Couldn't open your scripts"))
                        .font(.title2.bold())
                    Text(error)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(kyuvaText("Retry Opening")) { scriptManager.retryOpening() }
                        .buttonStyle(.borderedProminent)
                        .tint(studioAccent)
                        .foregroundStyle(.black)
                } else {
                    Text(kyuvaText("Choose a script"))
                        .font(.title2.bold())
                    Text(kyuvaText("Select a script from the library or create a new one."))
                        .foregroundStyle(.secondary)
                    Button(kyuvaText("New Script")) { scriptManager.createNewScript() }
                        .buttonStyle(.borderedProminent)
                        .tint(studioAccent)
                        .foregroundStyle(.black)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            Picker(kyuvaText("Inspector"), selection: $inspectorPane) {
                ForEach(StudioInspectorPane.allCases) { pane in
                    Text(kyuvaText(pane.rawValue)).tag(pane)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .padding(.horizontal, 8)
            .padding(.vertical, 16)

            Divider()

            ScrollView {
                Group {
                    switch inspectorPane {
                    case .prompt:
                        promptInspector
                    case .shortcuts:
                        shortcutsInspector
                    case .about:
                        aboutInspector
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var promptInspector: some View {
        VStack(alignment: .leading, spacing: 20) {
            inspectorHeader(kyuvaText("Pace"), detail: kyuvaText("Choose how the prompt advances."))

            Picker(kyuvaText("Pace mode"), selection: $scrollPaceMode) {
                ForEach(ScrollPaceMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()

            paceControl

            Divider()

            inspectorHeader(kyuvaText("Reading"), detail: kyuvaText("Tune the words, not the interface."))

            valueSlider(
                title: kyuvaText("Text size"),
                value: $fontSize,
                range: 12...36,
                step: 1,
                valueLabel: kyuvaText("%d pt", Int(fontSize))
            )

            Picker(kyuvaText("Typeface"), selection: $fontFamily) {
                Text(kyuvaText("System")).tag(0)
                Text(kyuvaText("Monospaced")).tag(1)
                Text(kyuvaText("Serif")).tag(2)
                Text(kyuvaText("Rounded")).tag(3)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(kyuvaText("Alignment"))
                Picker(kyuvaText("Alignment"), selection: $textAlignment) {
                    Text(kyuvaText("Leading")).tag(0)
                    Text(kyuvaText("Center")).tag(1)
                    Text(kyuvaText("Trailing")).tag(2)
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            Picker(kyuvaText("Stage directions"), selection: $stageDirectionStyle) {
                Text(kyuvaText("Show")).tag(0)
                Text(kyuvaText("Dim")).tag(1)
                Text(kyuvaText("Hide")).tag(2)
            }
            .pickerStyle(.menu)

            Toggle(kyuvaText("Mirror text for teleprompter glass"), isOn: $mirrorText)

            Divider()

            DisclosureGroup(kyuvaText("Overlay layout")) {
                VStack(alignment: .leading, spacing: 14) {
                    valueSlider(
                        title: kyuvaText("Width"),
                        value: $overlayWidth,
                        range: 200...600,
                        step: 10,
                        valueLabel: kyuvaText("%d px", Int(overlayWidth))
                    )
                    valueSlider(
                        title: kyuvaText("Height"),
                        value: $overlayHeight,
                        range: 80...400,
                        step: 10,
                        valueLabel: kyuvaText("%d px", Int(overlayHeight))
                    )
                    valueSlider(
                        title: kyuvaText("Opacity"),
                        value: $opacity,
                        range: 0.3...1,
                        step: 0.05,
                        valueLabel: "\(Int(opacity * 100))%"
                    )

                    Picker(kyuvaText("Focus"), selection: $focusModeIntensity) {
                        Text(kyuvaText("Off")).tag(0)
                        Text(kyuvaText("Soft")).tag(1)
                        Text(kyuvaText("Medium")).tag(2)
                        Text(kyuvaText("Strong")).tag(3)
                    }

                    Picker(kyuvaText("At the end"), selection: $endBehavior) {
                        Text(kyuvaText("Stay at end")).tag(0)
                        Text(kyuvaText("Start over")).tag(1)
                        Text(kyuvaText("Next script")).tag(2)
                    }
                }
                .padding(.top, 12)
            }

        }
    }

    @ViewBuilder
    private var paceControl: some View {
        switch ScrollPaceMode(rawValue: scrollPaceMode) ?? .fixedSpeed {
        case .fixedSpeed:
            valueSlider(
                title: kyuvaText("Scroll speed"),
                value: $scrollSpeed,
                range: ScrollController.minimumSpeed...ScrollController.maximumSpeed,
                step: 5,
                valueLabel: "\(Int(scrollSpeed))"
            )
        case .wordsPerMinute:
            valueSlider(
                title: kyuvaText("Reading pace"),
                value: $wordsPerMinute,
                range: ScrollController.minimumWordsPerMinute...ScrollController.maximumWordsPerMinute,
                step: 5,
                valueLabel: kyuvaText("%d WPM", Int(wordsPerMinute))
            )
        case .targetDuration:
            valueSlider(
                title: kyuvaText("Finish in"),
                value: $targetDurationSeconds,
                range: ScrollController.minimumTargetDuration...ScrollController.maximumTargetDuration,
                step: 30,
                valueLabel: durationText(targetDurationSeconds)
            )
        }
    }

    private var shortcutsInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            inspectorHeader(
                kyuvaText("Global shortcuts"),
                detail: kyuvaText("Fixed shortcuts work without keyboard-monitoring permission.")
            )

            shortcutRow(kyuvaText("Play or pause"), HotkeyManager.Hotkey.togglePause.shortcut.display)
            shortcutRow(kyuvaText("Faster"), HotkeyManager.Hotkey.speedUp.shortcut.display)
            shortcutRow(kyuvaText("Slower"), HotkeyManager.Hotkey.speedDown.shortcut.display)
            shortcutRow(kyuvaText("Voice Follow"), HotkeyManager.Hotkey.toggleVoiceFollow.shortcut.display)
            shortcutRow(kyuvaText("Start over"), HotkeyManager.Hotkey.reset.shortcut.display)
            shortcutRow(kyuvaText("Show or hide prompt"), HotkeyManager.Hotkey.toggleOverlay.shortcut.display)
            shortcutRow(kyuvaText("Next display"), HotkeyManager.Hotkey.nextDisplay.shortcut.display)
        }
    }

    private var aboutInspector: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 54, height: 54)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Kyuva")
                        .font(.title2.bold())
                    Text(versionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(kyuvaText("Private prompting across your Apple devices"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Label(kyuvaText("Your scripts stay on this device."), systemImage: "lock.shield")
                .font(.headline)

            Text(kyuvaText("Kyuva has no account, analytics, ads, or required cloud service. The prompt may appear in screen shares or recordings, so verify your preview before presenting."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Label(proAccessLabel, systemImage: "waveform")
                .font(.headline)

            Text(proDescription)
                .font(.caption)
                .foregroundStyle(.secondary)

            if ProEntitlementStore.commerceEnabled {
                proControls
            }

            if let proMessage {
                Text(proMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button(kyuvaText("Show Welcome Guide")) {
                NotificationCenter.default.post(name: .showOnboarding, object: nil)
            }

            Link(kyuvaText("Website"), destination: URL(string: "https://kiku-jw.github.io/kyuva-landing/")!)
            Link(kyuvaText("Rate Kyuva"), destination: ReviewPromptPolicy.appStoreReviewURL)

            Button(kyuvaText("Send Feedback")) {
                if let url = URL(string: "mailto:support@kikuai.dev") {
                    NSWorkspace.shared.open(url)
                }
            }

            Text(copyrightText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var proControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if proStore.accessState == .locked {
                Button(kyuvaText("Start 7-Day Trial")) {
                    proStore.startTrial()
                }
            }

            if proStore.accessState != .purchased {
                Button(proPurchaseLabel) {
                    guard let confirmationWindow = NSApp.keyWindow else {
                        proMessage = kyuvaText("Kyuva could not open the purchase confirmation.")
                        return
                    }
                    Task {
                        proMessage = message(
                            for: await proStore.purchaseLifetime(confirmIn: confirmationWindow)
                        )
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
    }

    private func inspectorHeader(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func valueSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        valueLabel: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(valueLabel)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(valueLabel)
        }
    }

    private func shortcutRow(_ title: String, _ shortcut: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(shortcut == "⌃⌥Space" ? kyuvaText("⌃⌥Space") : shortcut)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private func nameBinding(for id: UUID) -> Binding<String> {
        Binding(
            get: { scriptManager.scripts.first(where: { $0.id == id })?.name ?? "" },
            set: { scriptManager.updateScriptName(id, name: $0) }
        )
    }

    private func contentBinding(for id: UUID) -> Binding<String> {
        Binding(
            get: { scriptManager.scripts.first(where: { $0.id == id })?.content ?? "" },
            set: { scriptManager.updateScriptContent(id, content: $0) }
        )
    }

    private func estimatedDuration(for script: Script) -> String {
        let words = script.wordCount(excludingStageDirections: stageDirectionStyle != 0)
        let pace = max(1, wordsPerMinute)
        let seconds = max(1, Int((Double(words) / pace * 60).rounded()))
        return kyuvaText("About %@", durationText(Double(seconds)))
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let totalSeconds = Int(duration.rounded())
        if totalSeconds >= 3_600 {
            return String(
                format: "%d:%02d:%02d",
                totalSeconds / 3_600,
                (totalSeconds % 3_600) / 60,
                totalSeconds % 60
            )
        }
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func showPrompt() {
        scriptManager.flushPendingSave()
        NotificationCenter.default.post(name: .showOverlay, object: nil)
    }

    private func requestDelete(_ id: UUID) {
        scriptToDelete = id
        showDeleteConfirmation = true
    }

    private func deletePendingScript() {
        guard scriptManager.scripts.count > 1,
              let id = scriptToDelete,
              let index = scriptManager.scripts.firstIndex(where: { $0.id == id }) else {
            scriptToDelete = nil
            return
        }
        scriptManager.deleteScripts(at: IndexSet(integer: index), matching: searchText)
        scriptToDelete = nil
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let build, !build.isEmpty {
            return kyuvaText("Version %@ (%@)", version, build)
        }
        return kyuvaText("Version %@", version)
    }

    private var copyrightText: String {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? ""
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
        if ProEntitlementStore.commerceEnabled {
            return kyuvaText("Voice Follow is the first Pro feature. Unlock it with a one-time purchase or try it free for seven days.")
        }
        return kyuvaText("Kyuva follows your spoken position using on-device speech recognition. Your script and speech stay on this Mac.")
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

private struct ScriptLibraryRow: View {
    let script: Script

    private var preview: String {
        script.lines.first ?? kyuvaText("Empty script")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(script.name)
                .font(.headline)
                .lineLimit(1)

            Text(preview)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Text(kyuvaText("Words: %d", script.wordCount(excludingStageDirections: false)))
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
