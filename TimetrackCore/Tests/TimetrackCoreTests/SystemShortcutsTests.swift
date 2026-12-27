import Testing
import TimetrackCore

/// Shortcuts that macOS uses itself (ticket #104). Numbers as `CopySymbolicHotKeys` reports them.
struct SystemShortcutsTests {
    let controlOptionSpace = KeyCombination(keyCode: 49, modifiers: 0x1800)
    let commandSpace = KeyCombination(keyCode: 49, modifiers: 0x100)

    @Test func theInputSourceShortcutConflictsWithSeveralInputSources() {
        let system = SystemShortcuts(enabled: [controlOptionSpace, commandSpace], hasSeveralInputSources: true)
        #expect(system.conflict(with: controlOptionSpace) == .inputSource)
        #expect(system.conflict(with: KeyCombination(keyCode: 49, modifiers: 0x900)) == nil)
    }

    @Test func aSingleInputSourceLeavesTheShortcutToTheApp() {
        let system = SystemShortcuts(enabled: [controlOptionSpace, commandSpace], hasSeveralInputSources: false)
        #expect(system.conflict(with: controlOptionSpace) == nil)
        #expect(system.conflict(with: commandSpace) == .other)
    }

    @Test func aShortcutSwitchedOffDoesNotConflict() {
        let system = SystemShortcuts(enabled: [commandSpace], hasSeveralInputSources: true)
        #expect(system.conflict(with: controlOptionSpace) == nil)
    }

    @Test func theFnKeyIsIgnoredOnlyForKeysThatAlwaysCarryIt() {
        let controlF2 = KeyCombination(keyCode: 120, modifiers: 0x21000)
        let fnControlF = KeyCombination(keyCode: 3, modifiers: 0x21000)
        let system = SystemShortcuts(enabled: [controlF2, fnControlF], hasSeveralInputSources: false)
        #expect(system.conflict(with: KeyCombination(keyCode: 120, modifiers: 0x1000)) == .other)
        #expect(system.conflict(with: KeyCombination(keyCode: 3, modifiers: 0x1000)) == nil)
    }

    @Test func f12IsFreeAlthoughMacOSReportsIt() {
        let system = SystemShortcuts(enabled: [KeyCombination(keyCode: 111, modifiers: 0x20000)], hasSeveralInputSources: false)
        #expect(system.conflict(with: KeyCombination(keyCode: 111, modifiers: 0)) == nil)
    }
}
