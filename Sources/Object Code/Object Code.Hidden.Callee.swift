import Standard_Library_Extensions

extension `Object Code`.Hidden {
    @frozen public enum Callee: Sendable, Hashable {
        case source(Source)
        case unknown
        case clean
    }
}

extension `Object Code`.Hidden {
    public static func callee(_ symbol: String) -> Callee {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if let act = named(name) { return .source(act.source) }
        if name.hasPrefix("$s") {
            let isStandardLibrary = name.hasPrefix("$ss") || (name.hasPrefix("$sS") && !name.hasPrefix("$sSo"))
            guard isStandardLibrary else { return .unknown }
            return name.hasSuffix("Tj") || name.range(of: "XE") != nil ? .unknown : .clean
        }
        if `Object Code`.Allocation.Table.running.contains(name) { return .unknown }
        return .clean
    }

    public static func isStorage(_ symbol: String) -> Bool {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        return name.hasPrefix("$s") && (name.hasSuffix("vp") || name.hasSuffix("vpZ"))
    }
}
