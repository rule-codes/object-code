extension `Object Code`.Secret.Finding {
    @frozen public enum Kind: Sendable, Hashable {
        case branch
        case address
        case time
        case trap
        case unknown(Unknown)
        case release
    }
}

extension `Object Code`.Secret.Finding.Kind {
    internal var isLeak: Bool { self == .branch || self == .address || self == .time }

    internal var isUnknown: Bool { if case .unknown = self { true } else { false } }
}
