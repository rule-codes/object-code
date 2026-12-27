extension `Object Code`.Program.Body {
    internal struct Reading {
        var local: Set<UInt64> = []
        var callees: [UInt64: `Object Code`.Program.Body.Held] = [:]
        var held: [UInt64: `Object Code`.Program.Body.Holding] = [:]
    }
}
