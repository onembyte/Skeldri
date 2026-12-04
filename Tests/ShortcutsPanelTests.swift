import Foundation
import Testing

struct ExperienceSectionTests {
    /// Shortcuts is an iPad-only screen: the Mac stays in Draw mode, because a
    /// 1.0 Mac would drop a connection that sent it an unknown mode.
    @Test func shortcutsKeepsTheMacInDrawMode() {
        #expect(ExperienceSection.shortcuts.wireMode == .drawing)
        #expect(ExperienceSection.draw.wireMode == .drawing)
        #expect(ExperienceSection.trackpad.wireMode == .trackpad)
        #expect(ExperienceSection.read.wireMode == .lecture)
    }

    @Test func mapsTheMacModeBackToASection() {
        #expect(ExperienceSection(.drawing) == .draw)
        #expect(ExperienceSection(.trackpad) == .trackpad)
        #expect(ExperienceSection(.lecture) == .read)
    }

    @Test func offersShortcutsOnlyWhenTheMacSupportsIt() {
        #expect(ExperienceSection.available(macCapabilities: [.draw, .trackpad, .read]) == [.draw, .trackpad, .read])
        #expect(ExperienceSection.available(macCapabilities: [.draw, .trackpad, .read, .shortcuts])
                == [.draw, .trackpad, .read, .shortcuts])
    }
}

struct ShortcutsPanelStateTests {
    private let button = ActionButton(id: UUID(), title: "Twingate", symbol: "lock.shield")

    @Test func startsIdleAndShowsLoadingWhileAsking() {
        var state = ShortcutsPanelState()
        #expect(state.buttons == .idle)
        state.apply(.requestedButtons)
        #expect(state.buttons == .loading)
        state.apply(.receivedButtons([button]))
        #expect(state.buttons == .loaded([button]))
    }

    @Test func turnedOffMarksBothListsUnavailable() {
        var state = ShortcutsPanelState()
        state.apply(.requestedButtons)
        state.apply(.requestedApps)
        state.apply(.unavailable(.turnedOff))
        #expect(state.buttons == .unavailable)
        #expect(state.apps == .unavailable)
    }

    @Test func iconsArriveAfterTheAppListAndAreKeptByBundle() {
        var state = ShortcutsPanelState()
        state.apply(.requestedApps)
        state.apply(.receivedApps([AppListing(bundleID: "c", name: "Calculator")]))
        state.apply(.receivedIcons([AppIcon(bundleID: "c", png: Data([1])), AppIcon(bundleID: "unknown", png: Data([2]))]))
        #expect(state.apps == .loaded([AppListing(bundleID: "c", name: "Calculator")]))
        #expect(state.icons == ["c": Data([1])])
    }

    /// No status line: the pressed key shows that it is working, then flashes
    /// its result; VoiceOver announces the words (B5).
    @Test func aKeyShowsWorkingThenItsResult() {
        var state = ShortcutsPanelState()
        let request = UUID(), key = ShortcutKey.action(button.id)
        state.apply(.sent(requestID: request, key: key, label: "Twingate"))
        #expect(state.feedback[key] == .working)
        #expect(state.announcement == "Twingate: Starting…")
        state.apply(.result(requestID: request, outcome: .started))
        #expect(state.feedback[key] == .working)
        #expect(state.announcement == "Twingate: Running on the Mac…")
        state.apply(.result(requestID: request, outcome: .succeeded))
        #expect(state.feedback[key] == .succeeded)
        #expect(state.announcement == "Twingate: Done")
        state.apply(.feedbackShown(key))
        #expect(state.feedback[key] == nil)
    }

    @Test func failuresAndRefusalsFlashAndAreAnnounced() {
        var state = ShortcutsPanelState()
        let first = UUID(), second = UUID(), third = UUID()
        state.apply(.sent(requestID: first, key: .action(button.id), label: "Work VPN"))
        state.apply(.result(requestID: first, outcome: .failed(message: "Needs a password")))
        #expect(state.feedback[.action(button.id)] == .failed)
        #expect(state.announcement == "Work VPN: Needs a password")
        state.apply(.sent(requestID: second, key: .apps, label: "Calculator"))
        state.apply(.result(requestID: second, outcome: .refused(.featureOff)))
        #expect(state.feedback[.apps] == .failed)
        #expect(state.announcement == "Calculator: Shortcuts is turned off on the Mac.")
        state.apply(.sent(requestID: third, key: .action(button.id), label: "Twingate"))
        state.apply(.result(requestID: third, outcome: .refused(.unknownAction)))
        #expect(state.announcement == "Twingate: The Mac no longer has this key.")
    }

    /// A flash ends only after a result; a key still working keeps its state.
    @Test func feedbackShownLeavesAWorkingKeyAlone() {
        var state = ShortcutsPanelState()
        state.apply(.sent(requestID: UUID(), key: .apps, label: "Calculator"))
        state.apply(.feedbackShown(.apps))
        #expect(state.feedback[.apps] == .working)
    }

    /// Franco, 2026-12-04: a result shows for 3 seconds only; 1.1 (3)'s
    /// "Dictation: Done" stayed on screen until the section closed.
    @Test func aResultShowsForThreeSeconds() {
        #expect(ShortcutsPanelState.resultDisplaySeconds == 3)
    }

    /// A key whose result never arrives (a lost callback, a Mac that went
    /// quiet) must not stay busy forever. The wait outlasts the Mac's own 30
    /// second VPN timeout, so a slow VPN still reports its real result.
    @Test func aKeyStopsWaitingWhenNoResultArrives() {
        #expect(ShortcutsPanelState.workingTimeoutSeconds > 30)
        var state = ShortcutsPanelState()
        let request = UUID()
        state.apply(.sent(requestID: request, key: .apps, label: "Dictation"))
        state.apply(.feedbackTimedOut(.apps))
        #expect(state.feedback[.apps] == nil)
        // A result that turns up later still flashes.
        state.apply(.result(requestID: request, outcome: .succeeded))
        #expect(state.feedback[.apps] == .succeeded)
    }

    /// Timing out only ends a wait; it never cuts a result's flash short.
    @Test func aTimeoutLeavesAResultAlone() {
        var state = ShortcutsPanelState()
        let request = UUID()
        state.apply(.sent(requestID: request, key: .apps, label: "Dictation"))
        state.apply(.result(requestID: request, outcome: .failed(message: "No")))
        state.apply(.feedbackTimedOut(.apps))
        #expect(state.feedback[.apps] == .failed)
    }

    /// A late or forged result for a request this iPad never made changes nothing.
    @Test func ignoresResultsForUnknownRequests() {
        var state = ShortcutsPanelState()
        state.apply(.result(requestID: UUID(), outcome: .succeeded))
        #expect(state.announcement == nil)
        #expect(state.feedback.isEmpty)
    }

    @Test func vpnKeysFollowTheMacsToggleStates() {
        var state = ShortcutsPanelState()
        let a = UUID(), b = UUID()
        state.apply(.receivedToggleStates([ToggleState(actionID: a, phase: .on),
                                           ToggleState(actionID: b, phase: .turningOn)]))
        #expect(state.toggles == [a: .on, b: .turningOn])
        state.apply(.receivedToggleStates([ToggleState(actionID: a, phase: .off)]))
        #expect(state.toggles == [a: .off])
    }

    @Test func volumeFollowsTheMac() {
        var state = ShortcutsPanelState()
        #expect(state.volume == nil)
        let volume = VolumeState(adjustable: true, level: 0.4, muted: false, canMute: true)
        state.apply(.receivedVolume(volume))
        #expect(state.volume == volume)
    }

    @Test func turnedOffForgetsKeyStatesVolumeAndFlashes() {
        var state = ShortcutsPanelState()
        state.apply(.receivedToggleStates([ToggleState(actionID: UUID(), phase: .on)]))
        state.apply(.receivedVolume(.unavailable))
        state.apply(.sent(requestID: UUID(), key: .apps, label: "Calculator"))
        state.apply(.unavailable(.turnedOff))
        #expect(state.toggles.isEmpty)
        #expect(state.volume == nil)
        #expect(state.feedback.isEmpty)
    }

    @Test func resetForgetsEverything() {
        var state = ShortcutsPanelState()
        state.apply(.receivedButtons([button]))
        state.apply(.receivedVolume(.unavailable))
        state.apply(.receivedToggleStates([ToggleState(actionID: button.id, phase: .on)]))
        state.apply(.sent(requestID: UUID(), key: .action(button.id), label: "Twingate"))
        state.apply(.reset)
        #expect(state == ShortcutsPanelState())
    }

    @Test func turnedOffHasAnInstruction() {
        #expect(ShortcutsPanelState.turnedOffMessage.contains("Allow Shortcuts from iPad"))
    }
}
