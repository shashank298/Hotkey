public enum LaunchMode: Equatable {
    case background, setup, keyboardMap

    public init(atLogin: Bool, completedSetup: Bool) {
        if atLogin { self = .background }
        else { self = completedSetup ? .keyboardMap : .setup }
    }
}
