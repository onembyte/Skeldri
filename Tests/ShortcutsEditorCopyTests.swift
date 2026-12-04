import Foundation
import Testing

struct ShortcutsEditorCopyTests {
    /// Every way an entry can be refused has a sentence the owner can act on.
    @Test func everyValidationErrorHasAMessage() {
        let errors: [MacActionCatalog.ValidationError] = [.emptyTitle, .emptyShortcutName, .titleTooLong, .emptyVPN, .duplicateVPN,
                                                          .shortcutNameTooLong, .full]
        let messages = errors.map(ShortcutsEditorCopy.message(for:))
        #expect(messages.allSatisfy { !$0.isEmpty && $0.hasSuffix(".") })
        #expect(Set(messages).count == errors.count)
        #expect(ShortcutsEditorCopy.message(for: .titleTooLong).contains("\(MacActionCatalog.maximumTitleLength)"))
        #expect(ShortcutsEditorCopy.message(for: .full).contains("\(MacActionCatalog.maximumCount)"))
    }

    @Test func symbolChoicesStartWithTheDefaultAndFitTheWireLimit() {
        #expect(ShortcutsEditorCopy.symbolChoices.first == MacActionCatalog.defaultSymbol)
        #expect(Set(ShortcutsEditorCopy.symbolChoices).count == ShortcutsEditorCopy.symbolChoices.count)
        #expect(ShortcutsEditorCopy.symbolChoices.allSatisfy { $0.utf8.count <= ActionButton.maximumSymbolBytes })
        #expect(ShortcutsEditorCopy.symbolChoices.contains("lock.shield"))
    }

    /// The editor's symbol menu shows words, not SF Symbol identifiers.
    @Test func everySymbolChoiceHasAPlainName() {
        for symbol in ShortcutsEditorCopy.symbolChoices {
            let name = ShortcutsEditorCopy.symbolName(symbol)
            #expect(!name.isEmpty && name != symbol, "\(symbol)")
        }
        #expect(ShortcutsEditorCopy.symbolName("lock.shield") == "Lock")
    }
}
