import Foundation
import WatchConnectivity
import UIKit

final class PhoneWatchSession: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchSession()

    @MainActor private(set) lazy var windows = PromptWindows { [weak self] hasVisiblePrompt in
        UIApplication.shared.isIdleTimerDisabled = hasVisiblePrompt
        self?.publishSnapshot()
    }

    private override init() {
        super.init()
    }

    func activate() {
        guard !MobileRuntime.isQARequested else { return }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    @MainActor
    func publishSnapshot() {
        guard !MobileRuntime.isQARequested else { return }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        try? session.updateApplicationContext(windows.snapshot.message)
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard error == nil, activationState == .activated else { return }
        DispatchQueue.main.async { [weak self] in
            self?.publishSnapshot()
        }
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let command = RemoteCommand(message: message)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let command, !MobileRuntime.isQARequested {
                self.windows.current?.apply(command)
                self.publishSnapshot()
            }
            replyHandler(self.windows.snapshot.message)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) { }

    func sessionDidDeactivate(_ session: WCSession) {
        guard !MobileRuntime.isQARequested else { return }
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            self?.publishSnapshot()
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        DispatchQueue.main.async { [weak self] in
            self?.publishSnapshot()
        }
    }
}
