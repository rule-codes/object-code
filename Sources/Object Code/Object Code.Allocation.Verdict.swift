extension `Object Code`.Allocation {
    @frozen public enum Verdict: Hashable {
        case allocates([`Object Code`.Call])
        case unknown
        case clean
    }
}
