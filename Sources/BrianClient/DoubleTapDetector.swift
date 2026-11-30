import Foundation

/// Recognizes the quick-chat summon gesture from Command key changes:
/// tap one Command key twice quickly, or hold one Command key and press the
/// other. Pure state machine; the event tap feeds it and passes the time.
public struct DoubleTapDetector {
    public var tapThreshold: TimeInterval
    public var doubleTapWindow: TimeInterval

    public static let leftCommand: Int64 = 55
    public static let rightCommand: Int64 = 54

    private var downSince: [Int64: TimeInterval] = [:]
    private var held: Set<Int64> = []
    private var lastTapUp: TimeInterval?
    private var bothFired = false

    public init(tapThreshold: TimeInterval = 0.35, doubleTapWindow: TimeInterval = 0.5) {
        self.tapThreshold = tapThreshold
        self.doubleTapWindow = doubleTapWindow
    }

    /// A Command key went down (`isDown`) or up. Returns true when the gesture fires.
    public mutating func commandKey(_ keyCode: Int64, isDown: Bool, at time: TimeInterval) -> Bool {
        guard keyCode == Self.leftCommand || keyCode == Self.rightCommand else { return false }
        if isDown {
            guard !held.contains(keyCode) else { return false }
            held.insert(keyCode)
            downSince[keyCode] = time
            if held.count == 2 {
                bothFired = true
                lastTapUp = nil
                return true
            }
            return false
        }
        held.remove(keyCode)
        let start = downSince.removeValue(forKey: keyCode)
        if held.isEmpty {
            defer { bothFired = false }
            if bothFired { return false }
            guard let start, time - start <= tapThreshold else {
                lastTapUp = nil
                return false
            }
            if let last = lastTapUp, start - last <= doubleTapWindow {
                lastTapUp = nil
                return true
            }
            lastTapUp = time
        }
        return false
    }

    /// Any other key press cancels a pending first tap (⌘C is not a summon).
    public mutating func otherKey() {
        lastTapUp = nil
        for key in downSince.keys { downSince[key] = -.infinity }
    }
}
