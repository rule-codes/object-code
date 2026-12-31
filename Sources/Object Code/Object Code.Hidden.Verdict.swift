extension `Object Code`.Hidden {
    @frozen public enum Verdict: Hashable {
        case hidden(Set<Source>, calls: [`Object Code`.Call], references: [`Object Code`.Reference])
        case unknown
        case clean
    }
}
