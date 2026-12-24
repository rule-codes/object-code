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
