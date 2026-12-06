internal import Apple_Mach_O

extension Object.Code {
    /// The functions of a set of object files, with every call resolved to a function of the set where one defines
    /// its target.
    public struct Graph: Sendable, Hashable {
        public let functions: [Function]

        public init(functions: [Function]) {
            self.functions = functions
        }
    }
}

extension Object.Code.Graph {
    /// Reads every object file and resolves its calls across all of them.
    ///
    /// A call to a symbol that an object defines and exports resolves to that function wherever it is; a call to a
    /// symbol that only its own object defines resolves within that object. Of two objects that export one name,
    /// the first in `objects` wins.
    ///
    /// - Parameter objects: each object file's label, such as its path, and its bytes.
    public init(reading objects: [(label: String, bytes: [UInt8])]) throws(Object.Code.Error) {
        var units: [Object.Code.Unit] = []
        units.reserveCapacity(objects.count)
        for object in objects {
            units.append(try Object.Code.Unit(object: object.label, bytes: object.bytes))
        }
        var bases: [Int] = []
        var exported: [String: Int] = [:]
        var total = 0
        for unit in units {
            bases.append(total)
            for (offset, function) in unit.functions.enumerated() where function.isExternal && exported[function.name] == nil {
                exported[function.name] = total + offset
            }
            total += unit.functions.count
        }
        var functions: [Object.Code.Function] = []
        functions.reserveCapacity(total)
        for (position, unit) in units.enumerated() {
            let base = bases[position]
            var local: [String: Int] = [:]
            for (offset, function) in unit.functions.enumerated() where local[function.name] == nil {
                local[function.name] = base + offset
            }
            let calls = Dictionary(grouping: unit.sites, by: \.function)
            for (offset, function) in unit.functions.enumerated() {
                let sites = calls[offset] ?? []
                functions.append(
                    Object.Code.Function(
                        name: function.name,
                        object: unit.object,
                        isExternal: function.isExternal,
                        calls: sites.map { site in
                            Object.Code.Call(
                                target: Self.resolve(site.target, in: unit, base: base, local: local, exported: exported),
                                address: site.address,
                                line: unit.lines.line(at: site.address, from: function.start)
                            )
                        }
                    )
                )
            }
        }
        self.init(functions: functions)
    }

    private static func resolve(
        _ site: Object.Code.Unit.Site,
        in unit: Object.Code.Unit,
        base: Int,
        local: [String: Int],
        exported: [String: Int]
    ) -> Object.Code.Call.Target {
        switch site {
        case .indirect:
            return .indirect

        case .address(let address):
            return unit.function(at: address).map { .function(base + $0) } ?? .indirect

        case .symbol(let index):
            guard index < unit.file.symbols.count else { return .indirect }
            let symbol = unit.file.symbols[index]
            if symbol.isDefined, !symbol.isExternal, let function = local[symbol.name] {
                return .function(function)
            }
            if let function = exported[symbol.name] { return .function(function) }
            if let function = local[symbol.name] { return .function(function) }
            return .external(symbol.name)
        }
    }
}
