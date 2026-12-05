extension Object.Code.Allocation {
    /// What the table says of a symbol that no object of the graph defines.
    public enum Callee: Sendable, Hashable {
        case allocates
        case unknown
        case clean
    }
}

extension Object.Code.Allocation {
    /// What a call to `symbol`, defined outside the graph, does, by its name.
    ///
    /// - The C library and the Swift runtime: the entry points of `Callee.Table` that allocate, allocate. The rest
    ///   of the Swift runtime (`swift_…`) is clean, except the entry points that run code the caller hands them,
    ///   which are unknown. A C function is clean only when the table names it.
    /// - The Swift standard library (`$ss…`, `$sS…`): a protocol dispatch thunk, a call that takes a closure, and the
    ///   coding containers are unknown; a name with an allocating fragment, such as `reserveCapacity` or
    ///   `_allocateUninitialized`, allocates; any other call into the standard library is taken as clean.
    /// - A Swift function of any other module is unknown.
    ///
    /// The leading underscore of a Mach-O symbol is ignored.
    public static func callee(_ symbol: String) -> Callee {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if name.hasPrefix("$s") {
            let isStandardLibrary = name.hasPrefix("$ss") || (name.hasPrefix("$sS") && !name.hasPrefix("$sSo"))
            guard isStandardLibrary else { return .unknown }
            if name.hasSuffix("Tj") || Table.unknownFragments.contains(where: name.contains) { return .unknown }
            if !name.contains("deallocate"), Table.allocatingFragments.contains(where: name.contains) {
                return .allocates
            }
            return name.contains("XE") ? .unknown : .clean
        }
        if Table.allocating.contains(name) { return .allocates }
        if Table.running.contains(name) { return .unknown }
        if name.hasPrefix("swift_") || Table.clean.contains(name) || Table.mathematics.contains(name) {
            return .clean
        }
        return .unknown
    }
}
