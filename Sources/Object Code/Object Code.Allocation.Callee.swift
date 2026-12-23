import Standard_Library_Extensions

extension `Object Code`.Allocation {
    @frozen public enum Callee: Sendable, Hashable {
        case allocates
        case unknown
        case clean
    }
}

extension `Object Code`.Allocation {
    public static func callee(_ symbol: String) -> Callee {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if name.hasPrefix("$s") {
            let isStandardLibrary = name.hasPrefix("$ss") || (name.hasPrefix("$sS") && !name.hasPrefix("$sSo"))
            guard isStandardLibrary else { return .unknown }
            if name.hasSuffix("Tj") || Table.Fragment.unknown.contains(where: { name.range(of: $0) != nil }) { return .unknown }
            if name.range(of: "deallocate") == nil, Table.Fragment.allocating.contains(where: { name.range(of: $0) != nil }) {
                return .allocates
            }
            return name.range(of: "XE") != nil ? .unknown : .clean
        }
        if Table.allocating.contains(name) { return .allocates }
        if Table.running.contains(name) { return .unknown }
        if name.hasPrefix("swift_") || Table.clean.contains(name) || Table.mathematics.contains(name) {
            return .clean
        }
        return .unknown
    }
}
