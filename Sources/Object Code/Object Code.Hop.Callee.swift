import Standard_Library_Extensions

extension `Object Code`.Hop {
    @frozen public enum Callee: Sendable, Hashable {
        case switches
        case spawns
        case unknown
        case clean
    }
}

extension `Object Code`.Hop {
    public static func callee(_ symbol: String) -> Callee {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if name.hasPrefix("$s") {
            let isStandardLibrary = name.hasPrefix("$ss") || (name.hasPrefix("$sS") && !name.hasPrefix("$sSo"))
            guard isStandardLibrary else { return .unknown }
            return name.hasSuffix("Tj") || name.range(of: "XE") != nil ? .unknown : .clean
        }
        if name == "swift_task_switch" { return .switches }
        if spawning.contains(name) { return .spawns }
        if `Object Code`.Allocation.Table.running.contains(name), !spawning.contains(name) { return .unknown }
        return .clean
    }

    public static let spawning: Set<String> = ["swift_task_create", "swift_asyncLet_begin", "swift_asyncLet_start"]
}
