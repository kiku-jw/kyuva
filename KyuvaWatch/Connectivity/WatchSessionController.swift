import Combine
import Foundation
import WatchConnectivity

final class WatchSessionController: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var isReachable = false
    @Published private(set) var statusText = kyuvaText("Connecting…")
    @Published private(set) var snapshot = PlaybackSnapshot(
        isPromptActive: false,
        isPaused: true,
        scriptTitle: "Kyuva",
        paceLabel: "—",
        progress: 0
    )

    override init() {
        super.init()
        guard WCSession.isSupported() else {
            statusText = kyuvaText("Watch Connectivity unavailable")
            return
        }

        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ command: RemoteCommand) {
        let session = WCSession.default
        guard session.isReachable else {
            statusText = kyuvaText("Open Kyuva on iPhone")
            isReachable = false
            return
        }

        statusText = kyuvaText("Sending…")
        session.sendMessage(
            command.message,
            replyHandler: { [weak self] message in
                guard let snapshot = PlaybackSnapshot(message: message) else {
                    DispatchQueue.main.async {
                        self?.statusText = kyuvaText("Invalid response")
                    }
                    return
                }
                DispatchQueue.main.async {
                    self?.snapshot = snapshot
                    self?.statusText = snapshot.isPromptActive ? kyuvaText("Connected") : kyuvaText("Open the prompt on iPhone")
                }
            },
            errorHandler: { [weak self] _ in
                DispatchQueue.main.async {
                    self?.isReachable = false
                    self?.statusText = kyuvaText("iPhone not reachable")
                }
            }
        )
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isReachable = error == nil && session.isReachable
            if error != nil {
                self.statusText = kyuvaText("iPhone not reachable")
                return
            }
            if let contextSnapshot = PlaybackSnapshot(message: session.receivedApplicationContext) {
                self.snapshot = contextSnapshot
            }
            self.statusText = self.snapshot.isPromptActive ? kyuvaText("Connected") : kyuvaText("Open the prompt on iPhone")
            if self.isReachable {
                self.send(.requestSnapshot)
            }
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isReachable = session.isReachable
            if session.isReachable {
                self.send(.requestSnapshot)
            } else {
                self.statusText = kyuvaText("Open Kyuva on iPhone")
            }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let snapshot = PlaybackSnapshot(message: applicationContext) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.snapshot = snapshot
            self?.statusText = snapshot.isPromptActive ? kyuvaText("Connected") : kyuvaText("Open the prompt on iPhone")
        }
    }
}
