import SwiftUI
import UIKit

private struct PromptContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct MobilePromptView: View {
    let script: Script

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var scrollController: ScrollController
    @StateObject private var speechRecognizer: OnDeviceSpeechRecognizer
    let runtime: MobileRuntime
    @ObservedObject private var proStore: ProEntitlementStore
    @State private var isShowingSettings = false
    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @State private var voiceMatcher: VoicePositionMatcher?
    @State private var hasRecordedCurrentCompletion = false

    @AppStorage private var fontSize: Double
    @AppStorage private var textAlignment: Int
    @AppStorage private var fontFamily: Int
    @AppStorage private var mirrorText: Bool
    @AppStorage private var stageDirectionStyle: Int

    init(script: Script, runtime: MobileRuntime = .current) {
        self.script = script
        self.runtime = runtime
        _proStore = ObservedObject(wrappedValue: runtime.proStore)
        _scrollController = StateObject(wrappedValue: runtime.makeScrollController())
        _speechRecognizer = StateObject(wrappedValue: runtime.makeSpeechRecognizer())
        _fontSize = AppStorage(wrappedValue: 34.0, "fontSize", store: runtime.userDefaults)
        _textAlignment = AppStorage(wrappedValue: 1, "textAlignment", store: runtime.userDefaults)
        _fontFamily = AppStorage(wrappedValue: 0, "fontFamily", store: runtime.userDefaults)
        _mirrorText = AppStorage(wrappedValue: false, "mirrorText", store: runtime.userDefaults)
        _stageDirectionStyle = AppStorage(wrappedValue: 1, "stageDirectionStyle", store: runtime.userDefaults)
    }

    private let promptAccent = Color(red: 0.79, green: 0.81, blue: 1.0)

    private var displayedLines: [PromptLine] {
        if stageDirectionStyle == 2 {
            return script.promptLines.filter { !$0.isStageDirection }
        }
        return script.promptLines
    }

    private var pacedWordCount: Int {
        script.wordCount(excludingStageDirections: stageDirectionStyle != 0)
    }

    private var isChromeVisible: Bool {
        scrollController.isPaused || speechRecognizer.state.isEngaged
    }

    private var promptAlignment: Alignment {
        switch textAlignment {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var promptTextAlignment: TextAlignment {
        switch textAlignment {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var promptFontDesign: Font.Design {
        switch fontFamily {
        case 1: return .monospaced
        case 2: return .serif
        case 3: return .rounded
        default: return .default
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Color.black
                    .ignoresSafeArea()

                promptContent(in: geometry.size)
                    .frame(
                        width: geometry.size.width,
                        height: geometry.size.height,
                        alignment: .top
                    )
                    .clipped()

                readingCue

                if isChromeVisible {
                    chrome
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    compactStatus
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isChromeVisible)
            .onAppear {
                viewportHeight = geometry.size.height
                updateContentMetrics()
            }
            .onChange(of: geometry.size.height) { _, newHeight in
                viewportHeight = newHeight
                updateContentMetrics()
            }
        }
        .foregroundStyle(.white)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                MobilePromptSettingsView(runtime: runtime)
            }
            .presentationDetents(
                dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large]
            )
        }
        .onPreferenceChange(PromptContentHeightKey.self) { newHeight in
            contentHeight = newHeight
            updateContentMetrics()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            scrollController.applyPersistedScrollSpeed()
            updateContentMetrics()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && !scrollController.isPaused {
                scrollController.manualPause()
            }
            if phase == .background && speechRecognizer.state.isEngaged {
                speechRecognizer.stop()
                voiceMatcher = nil
            }
        }
        .onChange(of: scrollController.isPaused) { _, isPaused in
            if speechRecognizer.state.isEngaged && !isPaused {
                scrollController.pause()
            }
            if !runtime.isQA { PhoneWatchSession.shared.publishSnapshot() }
        }
        .onChange(of: scrollController.paceControlLabel) {
            if !runtime.isQA { PhoneWatchSession.shared.publishSnapshot() }
        }
        .onChange(of: Int(scrollController.progress * 100)) { _, progressPercent in
            if !runtime.isQA { PhoneWatchSession.shared.publishSnapshot() }
            recordCompletedPromptIfNeeded(progressPercent: progressPercent)
        }
        .onAppear {
            if !runtime.isQA { UIApplication.shared.isIdleTimerDisabled = true }
            hasRecordedCurrentCompletion = false
            scrollController.reset()
            scrollController.applyPersistedScrollSpeed()
            if !runtime.isQA {
                PhoneWatchSession.shared.bind(
                    scrollController: scrollController,
                    scriptTitle: script.name,
                    commandHandler: handleWatchCommand
                )
            }
        }
        .onDisappear {
            if !runtime.isQA { UIApplication.shared.isIdleTimerDisabled = false }
            speechRecognizer.stop()
            voiceMatcher = nil
            scrollController.pause()
            if !runtime.isQA { PhoneWatchSession.shared.unbind(scrollController: scrollController) }
        }
        .onChange(of: speechRecognizer.latestTranscript) { _, transcript in
            consumeVoiceTranscript(transcript)
        }
        .task {
            await proStore.prepare()
        }
    }

    private func promptContent(in size: CGSize) -> some View {
        VStack(spacing: max(12, fontSize * 0.35)) {
            Color.clear
                .frame(height: max(0, size.height / 2 - fontSize))

            ForEach(displayedLines) { line in
                Text(line.text)
                    .font(.system(size: fontSize, weight: .medium, design: promptFontDesign))
                    .multilineTextAlignment(promptTextAlignment)
                    .foregroundStyle(
                        .white.opacity(
                            line.isStageDirection && stageDirectionStyle == 1 ? 0.5 : 1
                        )
                    )
                    .frame(maxWidth: .infinity, alignment: promptAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(line.text)
            }

            Color.clear
                .frame(height: max(0, size.height / 2 - fontSize))
        }
        .padding(.horizontal, max(24, size.width * 0.08))
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GeometryReader { contentGeometry in
                Color.clear.preference(
                    key: PromptContentHeightKey.self,
                    value: contentGeometry.size.height
                )
            }
        }
        .offset(y: -scrollController.scrollOffset)
        .scaleEffect(x: mirrorText ? -1 : 1, y: 1)
        .contentShape(Rectangle())
        .onTapGesture {
            handlePromptTap()
        }
    }

    private var readingCue: some View {
        GeometryReader { geometry in
            HStack(spacing: 10) {
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.caption)
                    .foregroundStyle(promptAccent.opacity(0.9))

                Spacer()

                Image(systemName: "arrowtriangle.left.fill")
                    .font(.caption)
                    .foregroundStyle(promptAccent.opacity(0.9))
            }
            .padding(.horizontal, 12)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            .accessibilityHidden(true)
        }
        .allowsHitTesting(false)
    }

    private var chrome: some View {
        VStack(spacing: 8) {
            promptHeader

            Spacer(minLength: 0)

            playbackDock
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var promptHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    dismiss()
                } label: {
                    controlGlyph("xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close prompt")

                if dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                } else {
                    scriptStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    toggleVoiceFollow()
                } label: {
                    controlGlyph(
                        speechRecognizer.state.isListening
                            ? "waveform.circle.fill"
                            : "waveform.circle"
                    )
                    .foregroundStyle(speechRecognizer.state.isListening ? promptAccent : .white)
                }
                .buttonStyle(.plain)
                .disabled(!runtime.allowsVoiceFollow || speechRecognizer.state == .requestingPermission)
                .accessibilityLabel(
                    speechRecognizer.state.isListening
                        ? "Stop Voice Follow"
                        : "Start Voice Follow"
                )
                .accessibilityValue(voiceStatusLabel)

                Button {
                    isShowingSettings = true
                } label: {
                    controlGlyph("textformat.size")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Prompt settings")
            }

            if dynamicTypeSize.isAccessibilitySize {
                scriptStatus
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .modifier(PromptGlassSurface(shape: RoundedRectangle(cornerRadius: 22)))
    }

    private var scriptStatus: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(script.name)
                .font(.headline)
                .lineLimit(1)
            Text(progressLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(2)
        }
    }

    private var playbackDock: some View {
        VStack(spacing: 6) {
            ProgressView(value: scrollController.progress)
                .tint(promptAccent)
                .accessibilityLabel("Prompt progress")
                .accessibilityValue("\(Int(scrollController.progress * 100)) percent")

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    resetButton
                    Spacer(minLength: 0)
                    playbackButton
                    Spacer(minLength: 0)
                    paceControls
                }

                VStack(spacing: 2) {
                    HStack(spacing: 12) {
                        resetButton
                        playbackButton
                    }
                    paceControls
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .modifier(PromptGlassSurface(shape: RoundedRectangle(cornerRadius: 22)))
    }

    private var resetButton: some View {
        Button {
            resetPromptPosition()
        } label: {
            controlGlyph("backward.end.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start over")
    }

    private var playbackButton: some View {
        Button {
            scrollController.togglePause()
        } label: {
            Image(systemName: scrollController.isPaused ? "play.fill" : "pause.fill")
                .font(.title3.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(.black)
                .frame(width: 56, height: 44)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(promptAccent)
        .disabled(speechRecognizer.state.isEngaged)
        .accessibilityLabel(scrollController.isPaused ? "Play" : "Pause")
    }

    private var paceControls: some View {
        HStack(spacing: 0) {
            paceButton("minus", label: "Slower", steps: -1)

            Text(scrollController.paceControlLabel)
                .font(.callout.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Current pace")
                .accessibilityValue(scrollController.paceControlLabel)

            paceButton("plus", label: "Faster", steps: 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func paceButton(_ symbol: String, label: LocalizedStringKey, steps: Double) -> some View {
        Button {
            scrollController.adjustPace(steps: steps)
        } label: {
            controlGlyph(symbol)
        }
        .buttonStyle(.plain)
        .disabled(speechRecognizer.state.isEngaged)
        .accessibilityLabel(label)
    }

    private func controlGlyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private var compactStatus: some View {
        HStack {
            Spacer()
            Label(compactProgressLabel, systemImage: "clock")
                .font(.caption.monospacedDigit().weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .modifier(PromptGlassSurface(shape: Capsule()))
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prompt progress")
        .accessibilityValue(compactProgressLabel)
    }

    private var compactProgressLabel: String {
        guard let remaining = scrollController.remainingTime else {
            return "\(Int(scrollController.progress * 100))%"
        }
        let seconds = max(0, Int(remaining.rounded()))
        return "\(Int(scrollController.progress * 100))% · \(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    private var progressLabel: String {
        switch speechRecognizer.state {
        case .requestingPermission:
            return "Preparing Voice Follow…"
        case .listening:
            return "Voice Follow · \(Int(scrollController.progress * 100))%"
        case .permissionDenied:
            return "Voice Follow needs microphone and Speech access"
        case .unsupported(let localeIdentifier):
            return "On-device speech unavailable for \(localeIdentifier)"
        case .failed:
            return "Voice Follow stopped · tap to retry"
        case .idle:
            break
        }

        guard let remaining = scrollController.remainingTime else {
            return "Paused at the start"
        }
        let seconds = max(0, Int(remaining.rounded()))
        return "\(Int(scrollController.progress * 100))% · \(seconds / 60):\(String(format: "%02d", seconds % 60)) left"
    }

    private func updateContentMetrics() {
        guard viewportHeight > 0, contentHeight > 0 else { return }
        scrollController.updateContentMetrics(
            contentHeight: contentHeight,
            visibleHeight: viewportHeight,
            wordCount: pacedWordCount
        )
    }

    private var voiceStatusLabel: String {
        switch speechRecognizer.state {
        case .idle:
            return proStore.accessState.hasAccess ? "Off" : "Requires Kyuva Pro"
        case .requestingPermission:
            return "Requesting permission"
        case .listening(let localeIdentifier):
            return "Listening on device in \(localeIdentifier)"
        case .permissionDenied:
            return "Permission denied"
        case .unsupported(let localeIdentifier):
            return "On-device recognition unavailable for \(localeIdentifier)"
        case .failed:
            return "Stopped after a recognition error"
        }
    }

    private func toggleVoiceFollow() {
        guard runtime.allowsVoiceFollow else { return }
        if speechRecognizer.state.isEngaged {
            speechRecognizer.stop()
            voiceMatcher = nil
            return
        }

        guard proStore.accessState.hasAccess else {
            isShowingSettings = true
            return
        }

        scrollController.manualPause()
        voiceMatcher = VoicePositionMatcher(
            tokens: script.tokens,
            startTokenIndex: voiceStartTokenIndex
        )

        Task {
            await speechRecognizer.start(scriptText: script.content)
        }
    }

    private func handlePromptTap() {
        if speechRecognizer.state.isEngaged {
            speechRecognizer.stop()
            voiceMatcher = nil
        } else {
            scrollController.togglePause()
        }
    }

    private func consumeVoiceTranscript(_ transcript: String) {
        guard var matcher = voiceMatcher else { return }
        defer { voiceMatcher = matcher }

        guard let match = matcher.consume(transcript) else { return }
        scrollController.pause()
        scrollController.goToOffset(
            CGFloat(match.progress) * scrollController.maximumOffset
        )
        if !runtime.isQA { PhoneWatchSession.shared.publishSnapshot() }
    }

    private var voiceStartTokenIndex: Int {
        guard !script.tokens.isEmpty, scrollController.progress > 0 else { return -1 }
        return min(
            script.tokens.count - 1,
            Int((scrollController.progress * Double(script.tokens.count - 1)).rounded(.down))
        )
    }

    private func handleWatchCommand(_ command: RemoteCommand) -> Bool {
        guard speechRecognizer.state.isEngaged else { return false }

        switch command {
        case .requestSnapshot:
            return false
        case .togglePlayback:
            speechRecognizer.stop()
            voiceMatcher = nil
        case .reset:
            resetPromptPosition()
        case .faster, .slower:
            break
        }

        return true
    }

    private func resetPromptPosition() {
        scrollController.reset()
        hasRecordedCurrentCompletion = false
        if var matcher = voiceMatcher {
            matcher.reset()
            voiceMatcher = matcher
        }
    }

    private func recordCompletedPromptIfNeeded(progressPercent: Int) {
        guard !runtime.isQA, progressPercent >= 98, !hasRecordedCurrentCompletion else { return }
        hasRecordedCurrentCompletion = true
        ReviewPromptPolicy().recordSuccessfulPrompt()
    }
}

private struct PromptGlassSurface<Surface: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let shape: Surface

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency, contrast != .increased {
            content
                .glassEffect(.regular, in: shape)
                .environment(\.colorScheme, .dark)
        } else {
            opaqueSurface(content)
        }
        #else
        opaqueSurface(content)
        #endif
    }

    private func opaqueSurface(_ content: Content) -> some View {
        content
            .background(Color(red: 0.11, green: 0.11, blue: 0.14), in: shape)
            .overlay {
                shape.stroke(.white.opacity(contrast == .increased ? 0.6 : 0.2), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
