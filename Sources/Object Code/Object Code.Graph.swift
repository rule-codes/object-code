extension `Object Code` {
    @frozen public struct Graph: Sendable, Hashable {
        public let functions: [Function]

        public init(functions: [Function]) {
            self.functions = functions
        }
    }
}

extension `Object Code`.Graph {
    public init(reading objects: [(label: String, bytes: [UInt8])]) throws(`Object Code`.Error) {
        var units: [`Object Code`.Unit] = []
        units.reserveCapacity(objects.count)
        for object in objects {
            let file = try `Object Code`.File(object: object.label, bytes: object.bytes)
            units.append(try `Object Code`.Unit(object: object.label, file: file))
        }
        let every = units.lazy.flatMap(\.functions)
        var exported: [String: Int] = [:]
        for (index, function) in every.enumerated() where function.isExternal && exported[function.name] == nil {
            exported[function.name] = index
        }
        var functions: [`Object Code`.Function] = []
        functions.reserveCapacity(every.count)
        for unit in units {
            let base = functions.count
            var local: [String: Int] = [:]
            for (offset, function) in unit.functions.enumerated() where local[function.name] == nil {
                local[function.name] = offset
            }
            let calls = Dictionary(grouping: unit.sites, by: \.function)
            let references = Dictionary(grouping: unit.references, by: \.function)
            for (offset, function) in unit.functions.enumerated() {
                let sites = calls[offset] ?? []
                functions.append(
                    `Object Code`.Function(
                        name: function.name,
                        object: unit.object,
                        isExternal: function.isExternal,
                        calls: sites.map { site in
                            `Object Code`.Call(
                                target: Self.resolve(site.target, in: unit, base: base, local: local, exported: exported),
                                address: site.address,
                                line: unit.lines.line(at: site.address, from: function.start)
                            )
                        },
                        references: (references[offset] ?? []).map { reference in
                            `Object Code`.Reference(
                                symbol: reference.symbol,
                                address: reference.address,
                                line: unit.lines.line(at: reference.address, from: function.start)
                            )
                        }
                    )
                )
            }
        }
        self.init(functions: functions)
    }

    private static func resolve(
        _ site: `Object Code`.Unit.Site,
        in unit: `Object Code`.Unit,
        base: Int,
        local: [String: Int],
        exported: [String: Int]
    ) -> `Object Code`.Call.Target {
        func function(_ offset: Int) -> `Object Code`.Call.Target { .function(base + offset) }
        switch site {
        case .indirect:
            return .indirect

        case .address(let address):
            return unit.function(at: address).map(function) ?? .indirect

        case .symbol(let name, let isLocal):
            if isLocal, let offset = local[name] { return function(offset) }
            if let index = exported[name] { return .function(index) }
            return local[name].map(function) ?? .external(name)
        }
    }
}
