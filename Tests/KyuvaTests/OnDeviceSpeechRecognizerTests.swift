import Foundation
import XCTest
@testable import Kyuva

final class OnDeviceSpeechRecognizerTests: XCTestCase {
    func testLocaleSelectionExcludesSpeechLocalesWithoutOnDeviceSupport() {
        let cloudOnly = Locale(identifier: "en-AE")
        let onDevice = Locale(identifier: "en-US")
        let filtered = OnDeviceSpeechRecognizer.localesSupportingOnDeviceRecognition(
            from: [cloudOnly, onDevice]
        ) { $0 == onDevice }

        XCTAssertEqual(filtered, [onDevice])
        XCTAssertEqual(
            OnDeviceSpeechRecognizer.chooseRecognitionLocale(
                languageCode: "en",
                supportedLocales: filtered,
                preferredLanguageIdentifiers: []
            ),
            onDevice
        )
    }

    func testOnlyPreparingAndListeningStatesAreEngaged() {
        XCTAssertFalse(OnDeviceSpeechState.idle.isEngaged)
        XCTAssertTrue(OnDeviceSpeechState.requestingPermission.isEngaged)
        XCTAssertTrue(OnDeviceSpeechState.listening(localeIdentifier: "en-US").isEngaged)
        XCTAssertFalse(OnDeviceSpeechState.permissionDenied.isEngaged)
        XCTAssertFalse(OnDeviceSpeechState.unsupported(localeIdentifier: "uk-UA").isEngaged)
        XCTAssertFalse(OnDeviceSpeechState.failed.isEngaged)
    }

    func testScriptLanguageChoosesMatchingSupportedLocale() {
        let selected = OnDeviceSpeechRecognizer.chooseRecognitionLocale(
            languageCode: "uk",
            supportedLocales: [
                Locale(identifier: "en-US"),
                Locale(identifier: "uk-UA")
            ],
            preferredLanguageIdentifiers: ["en-US"]
        )

        XCTAssertEqual(selected?.identifier, "uk-UA")
    }

    func testMatchingPreferredLocaleWinsWithinOneLanguage() {
        let selected = OnDeviceSpeechRecognizer.chooseRecognitionLocale(
            languageCode: "en",
            supportedLocales: [
                Locale(identifier: "en-US"),
                Locale(identifier: "en-GB")
            ],
            preferredLanguageIdentifiers: ["en-GB", "en-US"]
        )

        XCTAssertEqual(selected?.identifier, "en-GB")
    }

    func testUnknownScriptLanguageFallsBackToPreferredSupportedLocale() {
        let selected = OnDeviceSpeechRecognizer.chooseRecognitionLocale(
            languageCode: nil,
            supportedLocales: [
                Locale(identifier: "de-DE"),
                Locale(identifier: "en-US")
            ],
            preferredLanguageIdentifiers: ["fr-FR", "en-US"]
        )

        XCTAssertEqual(selected?.identifier, "en-US")
    }

    func testDetectedUnsupportedLanguageDoesNotFallBackToAnotherLanguage() {
        let selected = OnDeviceSpeechRecognizer.chooseRecognitionLocale(
            languageCode: "ja",
            supportedLocales: [Locale(identifier: "en-US")],
            preferredLanguageIdentifiers: ["en-US"]
        )

        XCTAssertNil(selected)
    }

    func testNoSupportedLocaleReturnsNil() {
        XCTAssertNil(
            OnDeviceSpeechRecognizer.chooseRecognitionLocale(
                languageCode: "en",
                supportedLocales: [],
                preferredLanguageIdentifiers: ["en-US"]
            )
        )
    }

    func testBrazilianPortugueseAndKoreanResources() throws {
        #if SWIFT_PACKAGE
        let resources = Bundle.module
        #else
        let resources = Bundle.main
        #endif
        let languages = resources.localizations
        // SwiftPM versions differ in how they case the region in .lproj names.
        let tags = languages.map { $0.lowercased() }
        XCTAssertTrue(Set(["en", "pt-br", "ko"]).isSubset(of: tags))
        XCTAssertFalse(tags.contains("pt"))
        for (tag, preference, title, control) in [
            ("pt-BR", "pt-BR", "Roteiros", "Apresentar"),
            ("ko", "ko-KR", "원고", "발표 시작")
        ] {
            let preferred = Bundle.preferredLocalizations(from: languages, forPreferences: [preference, "en"])
            let selected = try XCTUnwrap(preferred.first)
            XCTAssertEqual(selected.lowercased(), tag.lowercased())
            let path = try XCTUnwrap(resources.path(forResource: selected, ofType: "lproj"))
            let language = try XCTUnwrap(Bundle(path: path))
            func text(_ key: String) -> String {
                language.localizedString(forKey: key, value: nil, table: nil)
            }
            XCTAssertEqual(text("Scripts"), title)
            XCTAssertEqual(text("Present"), control)
            XCTAssertTrue(text("mobile.sample").contains(control))
            XCTAssertTrue(text("mac.sample").contains("← / →"))
            XCTAssertTrue(text("Start on-device Voice Follow") != "Start on-device Voice Follow")
            for key in ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"] {
                let description = language.localizedString(forKey: key, value: nil, table: "InfoPlist")
                XCTAssertTrue(description.contains("Kyuva"))
                XCTAssertNotEqual(description, key)
            }
        }
    }

    func testPortugueseDialectsAndKoreanRespectDeviceSpeechSupport() {
        let brazil = Locale(identifier: "pt-BR")
        let portugal = Locale(identifier: "pt-PT")
        let korean = Locale(identifier: "ko-KR")
        let available: Set<Locale> = [brazil, portugal, korean]
        for language in [brazil, portugal] {
            let match = OnDeviceSpeechRecognizer.chooseRecognitionLocale(
                languageCode: "pt",
                supportedLocales: available,
                preferredLanguageIdentifiers: [korean.identifier, language.identifier]
            )
            XCTAssertEqual(match, language)
        }
        XCTAssertEqual(OnDeviceSpeechRecognizer.chooseRecognitionLocale(
            languageCode: "ko", supportedLocales: available, preferredLanguageIdentifiers: [brazil.identifier]
        ), korean)
        XCTAssertNil(OnDeviceSpeechRecognizer.chooseRecognitionLocale(
            languageCode: "ko", supportedLocales: [portugal], preferredLanguageIdentifiers: [brazil.identifier]
        ))
    }
}

#if SWIFT_PACKAGE
// Exercise the iOS routing policy on the Mac without WCSession or audio hardware.
extension OnDeviceSpeechRecognizerTests {
    @MainActor
    func testWatchPaceAndSettingsStayLocalDuringPlaybackAndSeedNewPrompts() throws {
        let suite = "KyuvaTests.PromptPace.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(50.0, forKey: ScrollController.speedDefaultsKey)
        let a = ScrollController(startTimer: false, userDefaults: defaults)
        let b = ScrollController(startTimer: false, userDefaults: defaults)
        let first = PromptWindow()
        let second = PromptWindow()
        let speech = OnDeviceSpeechRecognizer(isEnabled: false)
        let windows = PromptWindows { _ in }
        first.configure(controller: a, speech: speech, title: "A")
        second.configure(controller: b, speech: speech, title: "B")
        windows.appear(first, active: true)
        a.scrollOffset = 100
        a.resume()
        windows.appear(second, active: true)
        windows.current?.apply(.faster)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertEqual(windows.snapshot.paceLabel, "55")
        XCTAssertEqual(a.scrollSpeed, 50)
        XCTAssertFalse(a.isPaused)
        XCTAssertEqual(a.scrollOffset, 100)
        XCTAssertEqual(ScrollController(startTimer: false, userDefaults: defaults).scrollSpeed, 55)

        windows.setActive(first, true)
        XCTAssertEqual(windows.snapshot.paceLabel, "50")
        XCTAssertEqual(defaults.double(forKey: ScrollController.speedDefaultsKey), 55)
        a.setPaceValue(80, for: .fixedSpeed)
        XCTAssertEqual(a.scrollSpeed, 80)
        XCTAssertEqual(b.scrollSpeed, 55)
        b.updateContentMetrics(contentHeight: 1100, visibleHeight: 200, wordCount: 300)
        b.setPaceMode(.wordsPerMinute)
        b.setPaceValue(120, for: .wordsPerMinute)
        XCTAssertEqual(b.scrollSpeed, 6, accuracy: 0.0001)
        b.adjustPace(steps: -1)
        XCTAssertEqual(b.wordsPerMinute, 115)
        b.setPaceMode(.targetDuration)
        b.setPaceValue(180, for: .targetDuration)
        XCTAssertEqual(b.scrollSpeed, 5, accuracy: 0.0001)
        XCTAssertEqual(a.paceMode, .fixedSpeed)
        XCTAssertEqual(windows.snapshot.paceLabel, "80")
        let reopened = ScrollController(startTimer: false, userDefaults: defaults)
        XCTAssertEqual(reopened.paceMode, .targetDuration)
        XCTAssertEqual(reopened.targetDurationSeconds, 180)
        b.setPaceMode(.fixedSpeed)
        XCTAssertEqual(b.scrollSpeed, 55)
        XCTAssertEqual(defaults.double(forKey: ScrollController.speedDefaultsKey), 80)
        XCTAssertEqual(reopened.paceMode, .targetDuration)
        XCTAssertEqual(a.scrollOffset, 100)
        XCTAssertFalse(a.isPaused)
    }

    @MainActor
    func testClosingFrontWindowRestoresWatchAndLastWindowReleasesIdleTimer() {
        var awake = false
        let windows = PromptWindows { awake = $0 }
        let speech = OnDeviceSpeechRecognizer(isEnabled: false)
        let first = PromptWindow()
        let second = PromptWindow()
        let a = ScrollController(startTimer: false)
        let b = ScrollController(startTimer: false)
        first.configure(controller: a, speech: speech, title: "A")
        second.configure(controller: b, speech: speech, title: "B")
        windows.appear(first, active: true)
        windows.appear(second, active: true)
        XCTAssertTrue(awake)
        XCTAssertEqual(windows.snapshot.scriptTitle, "B")
        XCTAssertTrue(windows.snapshot.isPromptActive)
        a.scrollOffset = 90
        b.scrollOffset = 40
        windows.current?.apply(.reset)
        XCTAssertEqual(a.scrollOffset, 90)
        XCTAssertEqual(b.scrollOffset, 0)
        windows.disappear(second)
        XCTAssertTrue(awake)
        XCTAssertTrue(windows.current === first)
        XCTAssertEqual(windows.snapshot.scriptTitle, "A")
        windows.current?.apply(.reset)
        XCTAssertEqual(a.scrollOffset, 0)
        windows.disappear(first)
        XCTAssertFalse(awake)
        XCTAssertNil(windows.current)
        XCTAssertFalse(windows.snapshot.isPromptActive)
        XCTAssertEqual(windows.snapshot.scriptTitle, "Kyuva")
    }

    @MainActor
    func testOnlyActivePromptsReceiveCommandsAndLateSceneEventsCannotReopenOne() {
        var awake = false
        let windows = PromptWindows { awake = $0 }
        let speech = OnDeviceSpeechRecognizer(isEnabled: false)
        let a = ScrollController(startTimer: false)
        let b = ScrollController(startTimer: false)
        let first = PromptWindow()
        let second = PromptWindow()
        first.configure(controller: a, speech: speech, title: "A")
        second.configure(controller: b, speech: speech, title: "B")
        windows.appear(first, active: true)
        windows.appear(first, active: true)
        windows.appear(second, active: false)
        XCTAssertTrue(windows.current === first)
        windows.setActive(second, true)
        XCTAssertTrue(windows.current === second)
        windows.setActive(first, true)
        XCTAssertTrue(windows.current === first)
        windows.setActive(first, false)
        XCTAssertTrue(windows.current === second)
        windows.setActive(second, false)
        XCTAssertNil(windows.current)
        windows.setActive(second, true)
        windows.disappear(first)
        windows.setActive(first, true)
        XCTAssertTrue(windows.current === second)
        XCTAssertTrue(awake)
        windows.disappear(second)
        XCTAssertFalse(awake)
    }

    @MainActor
    func testAbandonedWindowDoesNotKeepItsControllerOrReceiverAlive() async {
        let released = expectation(description: "Idle timer restored after scene teardown")
        let windows = PromptWindows { if !$0 { released.fulfill() } }
        let speech = OnDeviceSpeechRecognizer(isEnabled: false)
        let controller = ScrollController(startTimer: false)
        var window: PromptWindow? = PromptWindow()
        weak var weakWindow = window
        if let window {
            window.configure(controller: controller, speech: speech, title: "A")
            windows.appear(window, active: true)
        }
        XCTAssertTrue(windows.snapshot.isPromptActive)
        window = nil
        XCTAssertNil(weakWindow)
        XCTAssertNil(windows.current)
        await fulfillment(of: [released], timeout: 2)
    }

    @MainActor
    func testDelayedPermissionAndNonOwnerStopCannotReplaceAnActiveRecording() throws {
        let input = VoiceInputOwner()
        let first = UUID(), second = UUID()
        var activated: [UUID] = []
        var stopped: [UUID] = []
        func activate(_ id: UUID) throws -> Bool {
            try input.activate(id, start: { activated.append(id) }, stop: { stopped.append(id) })
        }

        XCTAssertTrue(input.reserve(first))
        XCTAssertFalse(input.reserve(second))
        input.release(second)
        XCTAssertEqual(input.owner, first)
        input.release(first) // A closed while the permission dialog was onscreen.
        XCTAssertTrue(stopped.isEmpty)
        XCTAssertTrue(input.reserve(second))
        XCTAssertTrue(try activate(second))
        XCTAssertFalse(try activate(first)) // A's permission response arrived late.
        input.release(first)
        XCTAssertTrue(try activate(second)) // An automatic recognition restart.
        XCTAssertEqual(activated, [second])
        XCTAssertTrue(stopped.isEmpty)
        XCTAssertFalse(input.reserve(first))
        input.release(second)
        input.release(second)
        XCTAssertEqual(stopped, [second])
        XCTAssertNil(input.owner)
    }

    @MainActor
    func testFailedAudioActivationDoesNotDeactivateAnUnownedSession() {
        enum Failure: Error { case activation }
        let input = VoiceInputOwner()
        let id = UUID()
        var deactivations = 0
        XCTAssertTrue(input.reserve(id))
        XCTAssertThrowsError(try input.activate(id, start: { throw Failure.activation }, stop: { deactivations += 1 }))
        input.release(id)
        XCTAssertEqual(deactivations, 0)
        XCTAssertTrue(input.reserve(UUID()))
    }
}
#endif
