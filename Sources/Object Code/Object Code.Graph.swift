extension `Object Code` {
    @frozen public struct Graph: Hashable {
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
            let unit = try `Object Code`.Unit(object: object.label, file: file)
            units.append(`Object Code`.Image(unit: unit, file: file).called)
        }
        let owners = units.map { unit in Self.owners(of: unit.functions.map({ $0.name })) }
        var indices: [[Int]] = []
        indices.reserveCapacity(units.count)
        var count = 0
        for owner in owners {
            var index: [Int] = []
            index.reserveCapacity(owner.count)
            for (offset, held) in owner.enumerated() {
                index.append(held == offset ? count : 0)
                if held == offset { count += 1 }
            }
            for (offset, held) in owner.enumerated() where held != offset { index[offset] = index[held] }
            indices.append(index)
        }
        var exported: [String: Int] = [:]
        for (unit, index) in zip(units, indices) {
            for (function, position) in zip(unit.functions, index) where function.isExternal && exported[function.name] == nil {
                exported[function.name] = position
            }
        }
        var functions: [`Object Code`.Function] = []
        functions.reserveCapacity(count)
        for ((unit, owner), index) in zip(zip(units, owners), indices) {
            functions.append(contentsOf: Self.functions(of: unit, owners: owner, indices: index, exported: exported))
        }
        self.init(functions: functions)
    }

    private static func owners(of names: [String]) -> [Int] {
        var local: [String: Int] = [:]
        for (offset, name) in names.enumerated() where local[name] == nil {
            local[name] = offset
        }
        return names.enumerated().map { offset, name in Self.entry(of: name).flatMap { local[$0] } ?? offset }
    }

    private static func entry(of name: String) -> String? {
        guard name.hasPrefix("$s") || name.hasPrefix("_$s") else { return nil }
        if let resume = name.ranges(of: ".resume.").last, name[resume.upperBound...].allSatisfy({ $0.isNumber }) {
            return String(name[..<resume.lowerBound])
        }
        guard name.hasSuffix("_") else { return nil }
        var rest = name.dropLast()
        while rest.last?.isNumber == true { rest = rest.dropLast() }
        guard rest.hasSuffix("TQ") || rest.hasSuffix("TY") else { return nil }
        return String(rest.dropLast(2))
    }

    private static func functions(
        of unit: `Object Code`.Unit,
        owners: [Int],
        indices: [Int],
        exported: [String: Int]
    ) -> [`Object Code`.Function] {
        var local: [String: Int] = [:]
        for (offset, function) in unit.functions.enumerated() where local[function.name] == nil {
            local[function.name] = offset
        }
        func owner(of part: Int) -> Int { owners[part] }
        let sites = Dictionary(grouping: unit.sites) { owner(of: $0.function) }
        let passed = Dictionary(grouping: unit.passed) { owner(of: $0.function) }
        let pointers = Dictionary(grouping: unit.pointers) { owner(of: $0.function) }
        let references = Dictionary(grouping: unit.references) { owner(of: $0.function) }
        func line(_ address: UInt64, in part: Int) -> `Object Code`.Line? {
            unit.lines.line(at: address, from: unit.functions[part].start)
        }
        return zip(unit.functions, zip(owners, indices)).enumerated().compactMap { offset, element -> `Object Code`.Function? in
            let (function, (owner, position)) = element
            guard owner == offset else { return nil }
            let own = `Object Code`.Call.Target.function(position)
            var calls: [`Object Code`.Call] = []
            calls.reserveCapacity(sites[offset]?.count ?? 0)
            for site in sites[offset] ?? [] {
                let (target, part) = Self.resolve(site.target, in: unit, owners: owners, indices: indices, local: local, exported: exported)
                if part, target == own { continue }
                calls.append(`Object Code`.Call(target: target, address: site.address, line: line(site.address, in: site.function)))
            }
            for site in passed[offset] ?? [] {
                let (target, _) = Self.resolve(site.target, in: unit, owners: owners, indices: indices, local: local, exported: exported)
                let at = line(site.address, in: site.function)
                calls.append(`Object Code`.Call(target: target, address: site.address, line: at, isPassed: true))
            }
            let isAllocating = calls.contains { Self.isFrameAllocation($0.target) }
            if isAllocating || calls.contains(where: { Self.isTaskStart($0.target) }) {
                var called = Set(calls.map({ $0.target }))
                for pointer in pointers[offset] ?? [] {
                    let site = `Object Code`.Unit.Site.symbol(name: pointer.symbol, isLocal: pointer.isLocal)
                    let target = Self.resolve(site, in: unit, owners: owners, indices: indices, local: local, exported: exported).target
                    guard target != own, called.insert(target).inserted else { continue }
                    let at = line(pointer.address, in: pointer.function)
                    calls.append(`Object Code`.Call(target: target, address: pointer.address, line: at, isSpawned: !isAllocating))
                }
            }
            return `Object Code`.Function(
                name: function.name,
                object: unit.object,
                isExternal: function.isExternal,
                calls: calls,
                references: (references[offset] ?? []).map { reference in
                    `Object Code`.Reference(
                        symbol: reference.symbol,
                        address: reference.address,
                        line: line(reference.address, in: reference.function)
                    )
                }
            )
        }
    }

    private static func isFrameAllocation(_ target: `Object Code`.Call.Target) -> Bool {
        guard case .external(let symbol) = target else { return false }
        return symbol == "swift_task_alloc" || symbol == "_swift_task_alloc"
    }

    private static func isTaskStart(_ target: `Object Code`.Call.Target) -> Bool {
        guard case .external(let symbol) = target else { return false }
        let name = symbol.hasPrefix("_swift") ? String(symbol.dropFirst()) : symbol
        return `Object Code`.Hop.spawning.contains(name)
    }

    private static func resolve(
        _ site: `Object Code`.Unit.Site,
        in unit: `Object Code`.Unit,
        owners: [Int],
        indices: [Int],
        local: [String: Int],
        exported: [String: Int]
    ) -> (target: `Object Code`.Call.Target, isPart: Bool) {
        func function(_ offset: Int) -> (target: `Object Code`.Call.Target, isPart: Bool) {
            (.function(indices[offset]), owners[offset] != offset)
        }
        switch site {
        case .indirect:
            return (.indirect, false)

        case .address(let address):
            return unit.function(at: address).map(function) ?? (.indirect, false)

        case .symbol(let name, let isLocal):
            if isLocal, let offset = local[name] { return function(offset) }
            if let index = exported[name] { return (.function(index), false) }
            return local[name].map(function) ?? (.external(name), false)
        }
    }
}
