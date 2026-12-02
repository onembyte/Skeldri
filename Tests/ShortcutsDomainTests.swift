import Foundation
import Testing

struct MacActionCatalogTests {
    @Test func addsActionsInOrderWithTrimmedText() throws {
        var catalog = MacActionCatalog()
        let first = try catalog.add(title: "  Twingate  ", symbol: "lock.shield", shortcutName: " Twingate On ")
        let second = try catalog.add(title: "Work VPN", symbol: "network", shortcutName: "Forti On")
        #expect(catalog.actions.map(\.id) == [first.id, second.id])
        #expect(first.title == "Twingate")
        #expect(first.shortcutName == "Twingate On")
        #expect(first.id != second.id)
    }

    @Test func rejectsEmptyTitleOrShortcutName() {
        var catalog = MacActionCatalog()
        #expect(throws: MacActionCatalog.ValidationError.emptyTitle) {
            try catalog.add(title: "   ", symbol: "bolt", shortcutName: "X")
        }
        #expect(throws: MacActionCatalog.ValidationError.emptyShortcutName) {
            try catalog.add(title: "X", symbol: "bolt", shortcutName: "  ")
        }
        #expect(catalog.actions.isEmpty)
    }

    @Test func boundsTextLengths() {
        var catalog = MacActionCatalog()
        let longTitle = String(repeating: "t", count: MacActionCatalog.maximumTitleLength + 1)
        let longName = String(repeating: "n", count: MacActionCatalog.maximumShortcutNameLength + 1)
        #expect(throws: MacActionCatalog.ValidationError.titleTooLong) {
            try catalog.add(title: longTitle, symbol: "bolt", shortcutName: "X")
        }
        #expect(throws: MacActionCatalog.ValidationError.shortcutNameTooLong) {
            try catalog.add(title: "X", symbol: "bolt", shortcutName: longName)
        }
    }

    /// An empty or unusual symbol name must never block saving; the iPad falls
    /// back to a default glyph.
    @Test func blankSymbolFallsBackToDefault() throws {
        var catalog = MacActionCatalog()
        let action = try catalog.add(title: "X", symbol: "  ", shortcutName: "Y")
        #expect(action.symbol == MacActionCatalog.defaultSymbol)
    }

    @Test func limitsTheNumberOfActions() throws {
        var catalog = MacActionCatalog()
        for index in 0..<MacActionCatalog.maximumCount {
            try catalog.add(title: "A\(index)", symbol: "bolt", shortcutName: "S\(index)")
        }
        #expect(throws: MacActionCatalog.ValidationError.full) {
            try catalog.add(title: "One more", symbol: "bolt", shortcutName: "S")
        }
    }

    @Test func removesAndReorders() throws {
        var catalog = MacActionCatalog()
        let a = try catalog.add(title: "A", symbol: "bolt", shortcutName: "A")
        let b = try catalog.add(title: "B", symbol: "bolt", shortcutName: "B")
        let c = try catalog.add(title: "C", symbol: "bolt", shortcutName: "C")
        catalog.move(id: c.id, to: 0)
        #expect(catalog.actions.map(\.id) == [c.id, a.id, b.id])
        catalog.remove(id: a.id)
        #expect(catalog.actions.map(\.id) == [c.id, b.id])
        #expect(catalog.action(id: a.id) == nil)
        #expect(catalog.action(id: b.id) == b)
    }

    /// The catalog is saved on the Mac between launches.
    @Test func survivesEncoding() throws {
        var catalog = MacActionCatalog()
        try catalog.add(title: "Twingate", symbol: "lock.shield", shortcutName: "Twingate On")
        let decoded = try JSONDecoder().decode(MacActionCatalog.self, from: JSONEncoder().encode(catalog))
        #expect(decoded == catalog)
    }

    /// What the iPad receives: never the shortcut's name, only what it shows.
    @Test func buttonsOmitTheShortcutName() throws {
        var catalog = MacActionCatalog()
        let action = try catalog.add(title: "Twingate", symbol: "lock.shield", shortcutName: "Secret Name")
        #expect(catalog.buttons == [ActionButton(id: action.id, title: "Twingate", symbol: "lock.shield")])
        let json = try #require(String(data: JSONEncoder().encode(catalog.buttons), encoding: .utf8))
        #expect(!json.contains("Secret Name"))
    }
}

struct ActionRequestPolicyTests {
    private func catalogWithOneAction() throws -> (MacActionCatalog, MacAction) {
        var catalog = MacActionCatalog()
        let action = try catalog.add(title: "Twingate", symbol: "lock.shield", shortcutName: "Twingate On")
        return (catalog, action)
    }

    @Test func runsAnOfferedActionInAnApprovedSession() throws {
        let (catalog, action) = try catalogWithOneAction()
        let decision = ActionRequestPolicy.decide(actionID: action.id, featureEnabled: true, sessionApproved: true,
                                                  offeredIDs: [action.id], catalog: catalog)
        #expect(decision == .run(action))
    }

    @Test func refusesWhenTheFeatureIsOff() throws {
        let (catalog, action) = try catalogWithOneAction()
        #expect(ActionRequestPolicy.decide(actionID: action.id, featureEnabled: false, sessionApproved: true,
                                           offeredIDs: [action.id], catalog: catalog) == .refused(.featureOff))
    }

    @Test func refusesBeforeApproval() throws {
        let (catalog, action) = try catalogWithOneAction()
        #expect(ActionRequestPolicy.decide(actionID: action.id, featureEnabled: true, sessionApproved: false,
                                           offeredIDs: [action.id], catalog: catalog) == .refused(.notApproved))
    }

    /// The iPad may only name an action this Mac offered to this session.
    @Test func refusesAnActionNeverOffered() throws {
        let (catalog, action) = try catalogWithOneAction()
        #expect(ActionRequestPolicy.decide(actionID: action.id, featureEnabled: true, sessionApproved: true,
                                           offeredIDs: [], catalog: catalog) == .refused(.unknownAction))
    }

    /// An action the owner removed after it was offered must not run.
    @Test func refusesAnActionRemovedSinceItWasOffered() throws {
        var (catalog, action) = try catalogWithOneAction()
        catalog.remove(id: action.id)
        #expect(ActionRequestPolicy.decide(actionID: action.id, featureEnabled: true, sessionApproved: true,
                                           offeredIDs: [action.id], catalog: catalog) == .refused(.unknownAction))
    }
}

struct AppCatalogPolicyTests {
    private func candidate(_ id: String, _ name: String, path: String = "/Applications",
                           backgroundOnly: Bool = false) -> AppCandidate {
        AppCandidate(bundleID: id, name: name, url: URL(fileURLWithPath: "\(path)/\(name).app"),
                     isBackgroundOnly: backgroundOnly)
    }

    @Test func sortsByNameIgnoringCase() {
        let entries = AppCatalogPolicy.entries(from: [
            candidate("b", "safari"), candidate("a", "Calculator"), candidate("c", "Zoom"),
        ], excluding: "self")
        #expect(entries.map(\.name) == ["Calculator", "safari", "Zoom"])
    }

    @Test func skipsBackgroundOnlyAppsAndSkeldriItself() {
        let entries = AppCatalogPolicy.entries(from: [
            candidate("agent", "Helper", backgroundOnly: true),
            candidate("com.onembyte.skeldri", "Skeldri"),
            candidate("calc", "Calculator"),
        ], excluding: "com.onembyte.skeldri")
        #expect(entries.map(\.bundleID) == ["calc"])
    }

    /// The same app can live in two folders; the iPad should see it once, and
    /// the copy in /Applications wins over a system one.
    @Test func keepsOneEntryPerBundlePreferringApplications() {
        let entries = AppCatalogPolicy.entries(from: [
            candidate("x", "Xcode", path: "/System/Applications"),
            candidate("x", "Xcode", path: "/Applications"),
        ], excluding: "self")
        #expect(entries.count == 1)
        #expect(entries.first?.url.path == "/Applications/Xcode.app")
    }

    @Test func dropsCandidatesWithoutBundleIDOrName() {
        let entries = AppCatalogPolicy.entries(from: [
            candidate("", "Nameless ID"), candidate("ok", "  "), candidate("good", "Good"),
        ], excluding: "self")
        #expect(entries.map(\.bundleID) == ["good"])
    }

    @Test func opensOnlyAnOfferedAppInAnApprovedSession() {
        let offered: Set<String> = ["calc"]
        #expect(AppCatalogPolicy.mayOpen(bundleID: "calc", featureEnabled: true, sessionApproved: true,
                                         offeredBundleIDs: offered))
        #expect(!AppCatalogPolicy.mayOpen(bundleID: "calc", featureEnabled: false, sessionApproved: true,
                                          offeredBundleIDs: offered))
        #expect(!AppCatalogPolicy.mayOpen(bundleID: "calc", featureEnabled: true, sessionApproved: false,
                                          offeredBundleIDs: offered))
        #expect(!AppCatalogPolicy.mayOpen(bundleID: "other", featureEnabled: true, sessionApproved: true,
                                          offeredBundleIDs: offered))
    }

    @Test func sectionIsOffByDefault() {
        #expect(ShortcutsSection.enabledByDefault == false)
    }
}
