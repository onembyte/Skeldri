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

    @Test func tracksEachRequestUntilItsResultArrives() {
        var state = ShortcutsPanelState()
        let request = UUID()
        state.apply(.sent(requestID: request, label: "Twingate"))
        #expect(state.status == "Twingate: Starting…")
        state.apply(.result(requestID: request, outcome: .started))
        #expect(state.status == "Twingate: Running on the Mac…")
        state.apply(.result(requestID: request, outcome: .succeeded))
        #expect(state.status == "Twingate: Done")
    }

    @Test func explainsFailuresAndRefusals() {
        var state = ShortcutsPanelState()
        let first = UUID(), second = UUID(), third = UUID()
        state.apply(.sent(requestID: first, label: "Work VPN"))
        state.apply(.result(requestID: first, outcome: .failed(message: "Needs a password")))
        #expect(state.status == "Work VPN: Needs a password")
        state.apply(.sent(requestID: second, label: "Twingate"))
        state.apply(.result(requestID: second, outcome: .refused(.featureOff)))
        #expect(state.status == "Twingate: Shortcuts is turned off on the Mac.")
        state.apply(.sent(requestID: third, label: "Twingate"))
        state.apply(.result(requestID: third, outcome: .refused(.unknownAction)))
        #expect(state.status == "Twingate: The Mac no longer has this button. Refresh the list.")
    }

    /// A late or forged result for a request this iPad never made changes nothing.
    @Test func ignoresResultsForUnknownRequests() {
        var state = ShortcutsPanelState()
        state.apply(.result(requestID: UUID(), outcome: .succeeded))
        #expect(state.status == nil)
    }

    @Test func resetForgetsEverything() {
        var state = ShortcutsPanelState()
        state.apply(.receivedButtons([button]))
        state.apply(.sent(requestID: UUID(), label: "Twingate"))
        state.apply(.reset)
        #expect(state == ShortcutsPanelState())
    }

    @Test func turnedOffHasAnInstruction() {
        #expect(ShortcutsPanelState.turnedOffMessage.contains("Allow Shortcuts from iPad"))
    }
}
