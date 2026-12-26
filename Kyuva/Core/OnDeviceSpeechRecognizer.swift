import AVFoundation
import Combine
import Foundation
import NaturalLanguage
import Speech

enum OnDeviceSpeechState: Equatable {
    case idle
    case requestingPermission
    case listening(localeIdentifier: String)
    case permissionDenied
    case unsupported(localeIdentifier: String)
    case failed

    var isListening: Bool {
        if case .listening = self { return true }
        return false
    }

    var isEngaged: Bool {
        switch self {
        case .requestingPermission, .listening:
            return true
        case .idle, .permissionDenied, .unsupported, .failed:
            return false
        }
    }
}

#if os(iOS) || SWIFT_PACKAGE
/// The microphone is process-wide. Reserve it before asking for permission,
/// then release only an activation that actually succeeded for that owner.
@MainActor
final class VoiceInputOwner: ObservableObject {
    static let shared = VoiceInputOwner()

    @Published private(set) var owner: UUID? = nil
    private var deactivate: (() -> Void)?

    func isAvailable(to id: UUID) -> Bool {
        owner == nil || owner == id
    }

    func reserve(_ id: UUID) -> Bool {
        guard isAvailable(to: id) else { return false }
        owner = id
        return true
    }

    func activate(_ id: UUID, start: () throws -> Void, stop: @escaping () -> Void) throws -> Bool {
        guard owner == id else { return false }
        // A final speech result can restart the engine within the same session.
        if deactivate == nil {
            try start()
            deactivate = stop
        }
        return true
    }

    func release(_ id: UUID) {
        guard owner == id else { return }
        deactivate?()
        deactivate = nil
        owner = nil
    }
}
#endif

/// Streams partial transcripts from Apple's local speech recognizer.
///
/// `requiresOnDeviceRecognition` is always enabled. If Apple does not provide
/// an on-device recognizer for the script language, this object reports that
/// state instead of falling back to network recognition.
@MainActor
final class OnDeviceSpeechRecognizer: ObservableObject {
    #if os(iOS)
    let inputID = UUID()
    #endif
    @Published private(set) var state: OnDeviceSpeechState = .idle {
        didSet {
            #if os(iOS)
            if !state.isEngaged { VoiceInputOwner.shared.release(inputID) }
            #endif
        }
    }
    @Published private(set) var latestTranscript = ""

    private let isEnabled: Bool
    private let audioEngine: AVAudioEngine?

    init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
        audioEngine = isEnabled ? AVAudioEngine() : nil
    }
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer: SFSpeechRecognizer?
    private var restartTask: Task<Void, Never>?
    private var shouldListen = false
    private var hasInstalledInputTap = false
    private var generation = 0

    deinit {
        recognitionTask?.cancel()
        restartTask?.cancel()
        if let audioEngine {
            if hasInstalledInputTap { audioEngine.inputNode.removeTap(onBus: 0) }
            if audioEngine.isRunning { audioEngine.stop() }
        }
        #if os(iOS)
        if isEnabled {
            let id = inputID
            Task { @MainActor in VoiceInputOwner.shared.release(id) }
        }
        #endif
    }

    func start(scriptText: String) async {
        guard isEnabled else { return }
        #if os(iOS)
        guard !Task.isCancelled, VoiceInputOwner.shared.isAvailable(to: inputID) else { return }
        #endif
        stop()
        #if os(iOS)
        guard VoiceInputOwner.shared.reserve(inputID) else { return }
        #endif
        state = .requestingPermission
        let startGeneration = generation

        let hasPermission = await requestPermissions(generation: startGeneration)
        guard generation == startGeneration else { return }
        #if os(iOS)
        guard !Task.isCancelled, VoiceInputOwner.shared.owner == inputID else {
            stop()
            return
        }
        #endif
        guard hasPermission else {
            state = .permissionDenied
            return
        }

        let detectedLanguage = NLLanguageRecognizer.dominantLanguage(for: scriptText)?.rawValue
        let onDeviceLocales = Self.localesSupportingOnDeviceRecognition(
            from: SFSpeechRecognizer.supportedLocales()
        ) { locale in
            SFSpeechRecognizer(locale: locale)?.supportsOnDeviceRecognition == true
        }
        let locale = Self.chooseRecognitionLocale(
            languageCode: detectedLanguage,
            supportedLocales: onDeviceLocales,
            preferredLanguageIdentifiers: Locale.preferredLanguages
        )
        let localeIdentifier = locale?.identifier
            ?? detectedLanguage
            ?? Locale.current.identifier
        guard let locale,
              let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.supportsOnDeviceRecognition else {
            state = .unsupported(localeIdentifier: localeIdentifier)
            return
        }

        speechRecognizer = recognizer
        shouldListen = true
        startRecognitionSession(generation: startGeneration)
    }

    func stop() {
        shouldListen = false
        generation += 1
        restartTask?.cancel()
        restartTask = nil
        stopRecognitionSession()
        speechRecognizer = nil
        latestTranscript = ""
        state = .idle
    }

    nonisolated static func chooseRecognitionLocale(
        languageCode: String?,
        supportedLocales: Set<Locale>,
        preferredLanguageIdentifiers: [String]
    ) -> Locale? {
        guard !supportedLocales.isEmpty else { return nil }

        let preferred = preferredLanguageIdentifiers.map(Locale.init(identifier:))

        if let languageCode {
            if let preferredMatch = preferred.first(where: {
                $0.language.languageCode?.identifier == languageCode
                    && supportedLocales.contains($0)
            }) {
                return preferredMatch
            }

            if let languageMatch = supportedLocales
                .filter({ $0.language.languageCode?.identifier == languageCode })
                .sorted(by: { $0.identifier < $1.identifier })
                .first {
                return languageMatch
            }

            return nil
        }

        if let exactPreferred = preferred.first(where: supportedLocales.contains) {
            return exactPreferred
        }

        return supportedLocales.sorted(by: { $0.identifier < $1.identifier }).first
    }

    nonisolated static func localesSupportingOnDeviceRecognition(
        from candidates: Set<Locale>,
        supportsOnDevice: (Locale) -> Bool
    ) -> Set<Locale> {
        Set(candidates.filter(supportsOnDevice))
    }

    private func startRecognitionSession(generation expectedGeneration: Int) {
        guard let audioEngine, isEnabled, shouldListen,
              generation == expectedGeneration,
              let speechRecognizer else { return }

        stopRecognitionSession()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = false
        recognitionRequest = request

        do {
            #if os(iOS)
            guard try VoiceInputOwner.shared.activate(inputID, start: {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
                try session.setActive(true)
            }, stop: {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }) else {
                shouldListen = false
                stopRecognitionSession()
                state = .failed
                return
            }
            #endif

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                shouldListen = false
                stopRecognitionSession()
                state = .failed
                return
            }

            inputNode.installTap(
                onBus: 0,
                bufferSize: 1_024,
                format: format
            ) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            hasInstalledInputTap = true

            audioEngine.prepare()
            try audioEngine.start()
            latestTranscript = ""
            state = .listening(localeIdentifier: speechRecognizer.locale.identifier)

            recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self, weak request] result, error in
                Task { @MainActor [weak self, weak request] in
                    // Automatic restarts reuse the listening generation.
                    guard let self, let request,
                          self.shouldListen,
                          self.generation == expectedGeneration,
                          self.recognitionRequest === request else { return }

                    if let result {
                        self.latestTranscript = result.bestTranscription.formattedString
                    }

                    if result?.isFinal == true {
                        self.scheduleRestart(after: expectedGeneration)
                    } else if error != nil {
                        self.shouldListen = false
                        self.stopRecognitionSession()
                        self.state = .failed
                    }
                }
            }
        } catch {
            shouldListen = false
            stopRecognitionSession()
            state = .failed
        }
    }

    private func scheduleRestart(after expectedGeneration: Int) {
        stopRecognitionSession()
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.startRecognitionSession(generation: expectedGeneration)
        }
    }

    private func stopRecognitionSession() {
        guard isEnabled, let audioEngine else { return }
        #if os(iOS)
        guard recognitionRequest != nil || hasInstalledInputTap || audioEngine.isRunning else { return }
        #endif
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil

        if hasInstalledInputTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasInstalledInputTap = false
        }
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.reset()
    }

    private func requestPermissions(generation expectedGeneration: Int) async -> Bool {
        let speechAuthorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard generation == expectedGeneration else { return false }
        #if os(iOS)
        guard !Task.isCancelled else { return false }
        #endif
        guard speechAuthorized else { return false }

        return await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
