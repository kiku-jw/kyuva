import SwiftUI
import UIKit

// Report both measurements from one layout pass during rotation and window resizing.
private struct PromptMetrics: Equatable {
    let visibleHeight: CGFloat
    let contentHeight: CGFloat
}

private struct PromptMetricsKey: PreferenceKey {
    static let defaultValue = PromptMetrics(visibleHeight: 0, contentHeight: 0)

    static func reduce(value: inout PromptMetrics, nextValue: () -> PromptMetrics) {
        value = nextValue()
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
    @State private var metrics = PromptMetricsKey.defaultValue
    @State private var hasStartedSession = false
    @StateObject private var window = PromptWindow()
    @ObservedObject private var voiceInput = VoiceInputOwner.shared
    @State private var pendingVoiceStart: Task<Void, Never>?

    @AppStorage private var fontSize: Double
    @AppStorage private var textAlignment: Int
    @AppStorage private var fontFamily: Int
    @AppStorage private var mirrorText: Bool
    @AppStorage private var stageDirectionStyle: Int

    init(script: Script, runtime: MobileRuntime) {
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
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    compactStatus
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isChromeVisible)
        }
        .foregroundStyle(.white)
        .simultaneousGesture(TapGesture().onEnded { _ in
            if !runtime.isQA, scenePhase == .active {
                PhoneWatchSession.shared.windows.setActive(window, true)
            }
        })
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                MobilePromptSettingsView(runtime: runtime, controller: scrollController)
            }
            .presentationDetents(
                dynamicTypeSize.isAccessibilitySize || UIDevice.current.userInterfaceIdiom == .pad
                    ? [.large] : [.medium, .large]
            )
        }
        .onPreferenceChange(PromptMetricsKey.self) { measurement in
            guard measurement.visibleHeight > 0, measurement.contentHeight > 0 else { return }
            metrics = measurement
            updateContentMetrics()
        }
        .onChange(of: stageDirectionStyle) { updateContentMetrics() }
        .onChange(of: scenePhase) { _, phase in
            if !runtime.isQA { PhoneWatchSession.shared.windows.setActive(window, phase == .active) }
            if phase != .active && !scrollController.isPaused {
                scrollController.manualPause()
            }
            if phase == .background { stopVoiceFollow() }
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
            window.configure(controller: scrollController, speech: speechRecognizer, title: script.name)
            if !hasStartedSession {
                hasStartedSession = true
                scrollController.reset()
            }
            if !runtime.isQA {
                PhoneWatchSession.shared.windows.appear(window, active: scenePhase == .active)
            }
        }
        .onDisappear {
            if !runtime.isQA { PhoneWatchSession.shared.windows.disappear(window) }
            stopVoiceFollow()
            scrollController.pause()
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
        .frame(maxWidth: min(1080, max(720, fontSize * 24)))
        .padding(.horizontal, max(24, size.width * 0.08))
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GeometryReader { contentGeometry in
                Color.clear.preference(
                    key: PromptMetricsKey.self,
                    value: PromptMetrics(visibleHeight: size.height, contentHeight: contentGeometry.size.height)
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
                .accessibilityLabel(kyuvaText("Close prompt"))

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
                .disabled(!runtime.allowsVoiceFollow || speechRecognizer.state == .requestingPermission
                          || !voiceInput.isAvailable(to: speechRecognizer.inputID))
                .accessibilityLabel(
                    speechRecognizer.state.isListening
                        ? kyuvaText("Stop Voice Follow")
                        : kyuvaText("Start Voice Follow")
                )
                .accessibilityValue(voiceStatusLabel)

                Button {
                    isShowingSettings = true
                } label: {
                    controlGlyph("textformat.size")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(kyuvaText("Prompt settings"))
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
                .accessibilityLabel(kyuvaText("Prompt progress"))
                .accessibilityValue(kyuvaText("%d percent", Int(scrollController.progress * 100)))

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
        .accessibilityLabel(kyuvaText("Start over"))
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
        .accessibilityLabel(scrollController.isPaused ? kyuvaText("Play") : kyuvaText("Pause"))
    }

    private var paceControls: some View {
        HStack(spacing: 0) {
            paceButton("minus", label: kyuvaText("Slower"), steps: -1)

            Text(scrollController.localizedPaceLabel)
                .font(.callout.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(kyuvaText("Current pace"))
                .accessibilityValue(scrollController.localizedPaceLabel)

            paceButton("plus", label: kyuvaText("Faster"), steps: 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func paceButton(_ symbol: String, label: String, steps: Double) -> some View {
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
        .accessibilityLabel(kyuvaText("Prompt progress"))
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
            return kyuvaText("Preparing Voice Follow…")
        case .listening:
            return kyuvaText("Voice Follow · %d%%", Int(scrollController.progress * 100))
        case .permissionDenied:
            return kyuvaText("Voice Follow needs microphone and Speech access")
        case .unsupported(let localeIdentifier):
            return kyuvaText("On-device speech unavailable for %@", localeIdentifier)
        case .failed:
            return kyuvaText("Voice Follow stopped · tap to retry")
        case .idle:
            break
        }

        guard let remaining = scrollController.remainingTime else {
            return kyuvaText("Paused at the start")
        }
        let seconds = max(0, Int(remaining.rounded()))
        return kyuvaText("%d%% · %@ left", Int(scrollController.progress * 100), String(format: "%d:%02d", seconds / 60, seconds % 60))
    }

    private func updateContentMetrics() {
        guard metrics.visibleHeight > 0 else { return }
        scrollController.updateContentMetrics(
            contentHeight: metrics.contentHeight,
            visibleHeight: metrics.visibleHeight,
            wordCount: pacedWordCount
        )
    }

    private var voiceStatusLabel: String {
        switch speechRecognizer.state {
        case .idle:
            return proStore.accessState.hasAccess ? kyuvaText("Off") : kyuvaText("Requires Kyuva Pro")
        case .requestingPermission:
            return kyuvaText("Requesting permission")
        case .listening(let localeIdentifier):
            return kyuvaText("Listening on device in %@", localeIdentifier)
        case .permissionDenied:
            return kyuvaText("Permission denied")
        case .unsupported(let localeIdentifier):
            return kyuvaText("On-device recognition unavailable for %@", localeIdentifier)
        case .failed:
            return kyuvaText("Stopped after a recognition error")
        }
    }

    private func stopVoiceFollow() {
        pendingVoiceStart?.cancel()
        pendingVoiceStart = nil
        speechRecognizer.stop()
        window.voiceMatcher = nil
    }

    private func toggleVoiceFollow() {
        guard runtime.allowsVoiceFollow, voiceInput.isAvailable(to: speechRecognizer.inputID) else { return }
        if speechRecognizer.state.isEngaged {
            stopVoiceFollow()
            return
        }

        guard proStore.accessState.hasAccess else {
            isShowingSettings = true
            return
        }

        scrollController.manualPause()
        window.voiceMatcher = VoicePositionMatcher(
            tokens: script.tokens,
            startTokenIndex: voiceStartTokenIndex
        )

        pendingVoiceStart?.cancel()
        pendingVoiceStart = Task { @MainActor [weak recognizer = speechRecognizer, text = script.content] in
            guard !Task.isCancelled else { return }
            await recognizer?.start(scriptText: text)
        }
    }

    private func handlePromptTap() {
        if speechRecognizer.state.isEngaged {
            stopVoiceFollow()
        } else {
            scrollController.togglePause()
        }
    }

    private func consumeVoiceTranscript(_ transcript: String) {
        guard var matcher = window.voiceMatcher else { return }
        defer { window.voiceMatcher = matcher }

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

    private func resetPromptPosition() {
        window.reset()
    }

    private func recordCompletedPromptIfNeeded(progressPercent: Int) {
        guard !runtime.isQA, progressPercent >= 98, !window.hasRecordedCurrentCompletion else { return }
        window.hasRecordedCurrentCompletion = true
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
