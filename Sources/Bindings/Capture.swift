// Input adapters must filter unsupported modifiers before dispatching.
public enum CaptureTrigger: Hashable {
    case menuSave, menuCopy
    case doubleTap(fingers: Int, control: Bool)
    case keyboard(Chord)
}

public struct CaptureBindings {
    public var routes: [CaptureTrigger: CaptureDestination] = [
        .menuSave: .desktop,
        .menuCopy: .clipboard
    ]
    public init() {}

    // Experimental preset. No device listener is installed by this model.
    public mutating func enableTrackpadPreset() {
        routes[.doubleTap(fingers: 3, control: false)] = .desktop
        routes[.doubleTap(fingers: 3, control: true)] = .clipboard
    }
}
