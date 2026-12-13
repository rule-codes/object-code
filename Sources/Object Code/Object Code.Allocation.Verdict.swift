extension `Object Code`.Allocation {
    @frozen public enum Verdict: Sendable, Hashable {
        case allocates([`Object Code`.Call])
        case unknown
        case clean
    }
}
