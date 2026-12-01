public enum ShortcutBehavior: Equatable {
    case global, selectionService

    public init(clipboardPreference: Bool?, hasSelectionAccess: Bool, isCommandShiftE: Bool) {
        // Only an explicit opt-in gives the key to Services, which requires a text selection.
        self = clipboardPreference == false && !hasSelectionAccess && isCommandShiftE ? .selectionService : .global
    }
}
