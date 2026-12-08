extension Object.Code.Hop {
    /// What a call to a symbol that no object of the graph defines does to the executor.
    public enum Callee: Sendable, Hashable {
        case switches
        case spawns
        case unknown
        case clean
    }
}

extension Object.Code.Hop {
    /// What a call to `symbol`, defined outside the graph, does, by its name.
    ///
    /// - The Swift runtime: `swift_task_switch` switches; `swift_task_create` and the start of an `async let`
    ///   spawn; the entry points that run code the caller hands them synchronously are unknown; the rest is clean.
    /// - The Swift standard library (`$ss…`, `$sS…`): a protocol dispatch thunk and a call that takes a closure are
    ///   unknown; any other call is clean.
    /// - A Swift function of any other module is unknown.
    /// - A C function is clean: it cannot change a task's executor.
    ///
    /// The leading underscore of a Mach-O symbol is ignored.
    public static func callee(_ symbol: String) -> Callee {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if name.hasPrefix("$s") {
            let isStandardLibrary = name.hasPrefix("$ss") || (name.hasPrefix("$sS") && !name.hasPrefix("$sSo"))
            guard isStandardLibrary else { return .unknown }
            return name.hasSuffix("Tj") || name.contains("XE") ? .unknown : .clean
        }
        if name == "swift_task_switch" { return .switches }
        if spawning.contains(name) { return .spawns }
        if Object.Code.Allocation.Table.running.contains(name), !spawning.contains(name) { return .unknown }
        return .clean
    }

    /// Swift runtime entry points that start a task.
    public static let spawning: Set<String> = ["swift_task_create", "swift_asyncLet_begin", "swift_asyncLet_start"]
}
