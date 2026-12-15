extension `Object Code`.Hidden {
    // UNFROZEN: The kinds of state a function can read without being given it; gains a case for each new kind.
    public enum Source: String, Sendable, Hashable, CaseIterable {
        case taskLocal = "task local"
        case global
        case clock
        case random
        case environment
        case files
        case network
        case processes
    }
}

extension `Object Code`.Hidden.Source: CustomStringConvertible {
    public var description: String { self.rawValue }
}
