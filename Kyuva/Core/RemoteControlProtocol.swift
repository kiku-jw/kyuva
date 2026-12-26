import Foundation

enum RemoteCommand: String, CaseIterable, Codable {
    case requestSnapshot
    case togglePlayback
    case reset
    case faster
    case slower

    private static let commandKey = "command"

    init?(message: [String: Any]) {
        guard let rawValue = message[Self.commandKey] as? String else { return nil }
        self.init(rawValue: rawValue)
    }

    var message: [String: Any] {
        [Self.commandKey: rawValue]
    }
}

struct PlaybackSnapshot: Equatable, Codable {
    let isPromptActive: Bool
    let isPaused: Bool
    let scriptTitle: String
    let paceLabel: String
    let progress: Double

    init(
        isPromptActive: Bool,
        isPaused: Bool,
        scriptTitle: String,
        paceLabel: String,
        progress: Double
    ) {
        self.isPromptActive = isPromptActive
        self.isPaused = isPaused
        self.scriptTitle = scriptTitle
        self.paceLabel = paceLabel
        self.progress = min(1, max(0, progress))
    }

    init?(message: [String: Any]) {
        guard
            let isPromptActive = message["isPromptActive"] as? Bool,
            let isPaused = message["isPaused"] as? Bool,
            let scriptTitle = message["scriptTitle"] as? String,
            let paceLabel = message["paceLabel"] as? String,
            let progress = message["progress"] as? Double
        else {
            return nil
        }

        self.init(
            isPromptActive: isPromptActive,
            isPaused: isPaused,
            scriptTitle: scriptTitle,
            paceLabel: paceLabel,
            progress: progress
        )
    }

    var message: [String: Any] {
        [
            "isPromptActive": isPromptActive,
            "isPaused": isPaused,
            "scriptTitle": scriptTitle,
            "paceLabel": paceLabel,
            "progress": progress
        ]
    }
}

#if os(iOS) || SWIFT_PACKAGE
import Combine

/// Owned by the presenting view. The process-wide router never retains a view
/// or its playback objects, even if SwiftUI tears a scene down without dismissal.
@MainActor
final class PromptWindow: ObservableObject {
    private(set) weak var controller: ScrollController?
    private weak var speech: OnDeviceSpeechRecognizer?
    private(set) var title = "Kyuva"
    fileprivate var active = false
    fileprivate var onRelease: (@MainActor @Sendable () -> Void)?
    var voiceMatcher: VoicePositionMatcher?
    var hasRecordedCurrentCompletion = false

    deinit {
        if let cleanup = onRelease {
            let recognizer = speech
            Task { @MainActor in
                recognizer?.stop()
                cleanup()
            }
        }
    }

    func configure(controller: ScrollController, speech: OnDeviceSpeechRecognizer, title: String) {
        self.controller = controller
        self.speech = speech
        self.title = title
    }

    func reset() {
        controller?.reset()
        hasRecordedCurrentCompletion = false
        voiceMatcher?.reset()
    }

    func apply(_ command: RemoteCommand) {
        guard let controller else { return }
        if let speech, speech.state.isEngaged {
            switch command {
            case .togglePlayback:
                speech.stop()
                voiceMatcher = nil
            case .reset:
                reset()
            case .requestSnapshot, .faster, .slower:
                break
            }
            return
        }
        switch command {
        case .requestSnapshot: break
        case .togglePlayback: controller.togglePause()
        case .reset: reset()
        case .faster: controller.adjustPace(steps: 1)
        case .slower: controller.adjustPace(steps: -1)
        }
    }
}

@MainActor
final class PromptWindows {
    private struct Entry {
        weak var window: PromptWindow?
    }

    private var visible: [Entry] = []
    private let onChange: (Bool) -> Void

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    var current: PromptWindow? {
        visible.reversed().lazy.compactMap(\.window).first { $0.active && $0.controller != nil }
    }

    var snapshot: PlaybackSnapshot {
        guard let window = current, let scrollController = window.controller else {
            return PlaybackSnapshot(
                isPromptActive: false,
                isPaused: true,
                scriptTitle: "Kyuva",
                paceLabel: "—",
                progress: 0
            )
        }

        return PlaybackSnapshot(
            isPromptActive: true,
            isPaused: scrollController.isPaused,
            scriptTitle: window.title,
            paceLabel: scrollController.paceControlLabel,
            progress: scrollController.progress
        )
    }

    func appear(_ window: PromptWindow, active: Bool) {
        visible.removeAll { $0.window == nil || $0.window === window }
        window.active = active
        window.onRelease = { [weak self] in self?.refresh() }
        visible.append(Entry(window: window))
        refresh()
    }

    func setActive(_ window: PromptWindow, _ active: Bool) {
        guard let index = visible.firstIndex(where: { $0.window === window }) else { return }
        window.active = active
        if active {
            // Two scenes can both be foreground-active in Split View.
            let entry = visible.remove(at: index)
            visible.append(entry)
        }
        refresh()
    }

    func disappear(_ window: PromptWindow) {
        window.onRelease = nil
        window.active = false
        visible.removeAll { $0.window === window }
        refresh()
    }

    private func refresh() {
        visible.removeAll { $0.window == nil }
        onChange(!visible.isEmpty)
    }
}
#endif
