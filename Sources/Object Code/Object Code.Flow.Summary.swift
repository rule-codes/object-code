extension `Object Code`.Flow {
    internal struct Summary {
        var exit: `Object Code`.State?
        var thrown: `Object Code`.State?
        var findings: Set<Site> = []
        var given: Set<`Object Code`.Place> = []
        var lowest = Int.max
        var isCut = false
    }
}
