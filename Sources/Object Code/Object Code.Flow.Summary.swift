extension `Object Code`.Flow {
    internal struct Summary {
        var exit: `Object Code`.State?
        var findings: Set<Site> = []
        var lowest = Int.max
        var isCut = false
    }
}
