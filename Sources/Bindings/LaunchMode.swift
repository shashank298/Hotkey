public enum LaunchMode: Equatable {
    case background, setup, shortcuts

    public init(atLogin: Bool, completedSetup: Bool) {
        if atLogin { self = .background }
        else { self = completedSetup ? .shortcuts : .setup }
    }
}
