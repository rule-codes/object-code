extension `Object Code`.Hop {
    @frozen public enum Verdict: Sendable, Hashable {
        case switches([`Object Code`.Call])
        case spawns([`Object Code`.Call])
        case unknown
        case clean
    }
}
