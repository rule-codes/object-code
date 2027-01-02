internal import Apple_Mach_O
internal import Standard_Library_Extensions
internal import TIS_ELF

extension `Object Code` {
    internal struct Image {
        let unit: Unit
        let isARM: Bool
        let sections: [Section]
        let relocations: [UInt64: Relocation]
        let exports: [String: UInt64]
        let marks: [UInt64: [Secret.Mark]]
    }
}

extension `Object Code`.Image {
    init(object: String, bytes: [UInt8]) throws(`Object Code`.Error) {
        let file = try `Object Code`.File(object: object, bytes: bytes)
        self.init(unit: try `Object Code`.Unit(object: object, file: file), file: file)
    }

    init(unit: `Object Code`.Unit, file: `Object Code`.File) {
        switch file {
        case .elf(let file): self.init(unit: unit, elf: file)
        case .machO(let file): self.init(unit: unit, machO: file)
        }
    }

    func section(at address: UInt64) -> Section? {
        let index = sections.index(partitioning: { $0.start > address }) &- 1
        guard let section = sections.element(at: index), address < section.end else { return nil }
        return section
    }

    func function(from address: UInt64) -> `Object Code`.Program.Body.Function? {
        if let function = unit.function(covering: address) { return function.start == address ? function : nil }
        guard let section = section(at: address), section.isCode else { return nil }
        let next = unit.functions.index(partitioning: { $0.start > address })
        let end = unit.functions.element(at: next).map { min($0.start, section.end) } ?? section.end
        let previous = unit.functions.element(at: next &- 1).flatMap { $0.start >= section.start ? $0.name : nil }
        return (name: previous.map { "code after \($0)" } ?? "code without a name", isExternal: false, start: address, end: end)
    }

    func start(before address: UInt64) -> UInt64 {
        let starts = unit.sites.lazy.compactMap { site in
            if case .address(let start) = site.target, start <= address, self.unit.function(covering: start) == nil { start } else { nil }
        }
        return starts.max().flatMap { start in function(from: start).flatMap { address < $0.end ? start : nil } } ?? address
    }

    func transfers(to targets: Set<UInt64>) -> [(address: UInt64, target: UInt64)]? {
        var found: [(address: UInt64, target: UInt64)] = []
        for section in sections where section.isCode {
            let inside = unit.functions.filter { section.start <= $0.start && $0.start < section.end }
            let starts = Set([section.start] + inside.map({ $0.start }) + inside.map({ $0.end }).filter { $0 < section.end }).sorted()
            for (start, end) in zip(starts, starts.dropFirst() + [section.end]) {
                let body = `Object Code`.Program.Body((name: "", isExternal: false, start: start, end: end), in: self)
                guard body.isComplete else { return nil }
                found += body.instructions.compactMap { instruction in
                    instruction.control.target.flatMap { targets.contains($0) ? (instruction.address, $0) : nil }
                }
            }
        }
        return found
    }

    private static func marks(_ bytes: [UInt8], at address: (Int) -> UInt64?) -> [UInt64: [`Object Code`.Secret.Mark]] {
        var marks: [UInt64: [`Object Code`.Secret.Mark]] = [:]
        for (field, record) in `Object Code`.Secret.Mark.read(bytes) {
            guard let place = address(field) else { continue }
            switch record {
            case .mark(let mark): marks[place, default: []].append(mark)

            case .count(let register):
                guard let last = marks[place]?.indices.last else { continue }
                marks[place]?[last].count = register
            }
        }
        return marks
    }
}

extension `Object Code`.Image {
    private init(unit: `Object Code`.Unit, elf file: TIS.ELF.File) {
        let bases = `Object Code`.Unit.bases(of: file)
        func target(_ relocation: TIS.ELF.Relocation) -> `Object Code`.Target? {
            guard let symbol = `Object Code`.Unit.symbol(relocation.symbol, in: file.symbols) else { return nil }
            guard symbol.isDefined else { return .symbol(symbol.name, relocation.addend) }
            return bases[Int(symbol.section)].map { .address($0 &+ symbol.value &+ UInt64(bitPattern: relocation.addend)) }
        }
        let arm = file.machine == TIS.ELF.Machine.aarch64
        var sections: [Section] = []
        var relocations: [UInt64: Relocation] = [:]
        var marks: [UInt64: [`Object Code`.Secret.Mark]] = [:]
        for (index, section) in file.sections.enumerated() {
            if section.name == ".rule.secret" {
                let targets = Dictionary(section.relocations.map { ($0.offset, target($0)) }, uniquingKeysWith: { $1 })
                let read = Self.marks(Array(file.contents(of: section))) { field in
                    if case .address(let address)?? = targets[UInt64(truncatingIfNeeded: field)] { address } else { nil }
                }
                marks.merge(read) { $0 + $1 }
            }
            guard let base = bases[index] else { continue }
            sections.append(
                Section(
                    start: base,
                    end: base &+ section.size,
                    bytes: Array(file.contents(of: section)),
                    isCode: section.isExecutable,
                    isConstant: !section.isWritable && !section.isExecutable
                )
            )
            for relocation in section.relocations where section.name != ".eh_frame" {
                guard let target = target(relocation) else { continue }
                relocations[base &+ relocation.offset] = Relocation(
                    target: target,
                    isIndirect: (arm ? Self.indirectAArch64 : Self.indirectAMD64).contains(relocation.type)
                )
            }
        }
        var exports: [String: UInt64] = [:]
        for symbol in file.symbols where symbol.isDefined && symbol.isExternal {
            if let base = bases[Int(symbol.section)] { exports[symbol.name] = base &+ symbol.value }
        }
        self.init(unit: unit, isARM: arm, sections: sections, relocations: relocations, exports: exports, marks: marks)
    }

    private static let indirectAMD64: Set<UInt32> = [
        TIS.ELF.Relocation.AMD64.gotpcrel, TIS.ELF.Relocation.AMD64.gotpcrelx, TIS.ELF.Relocation.AMD64.rexGotpcrelx,
    ]

    private static let indirectAArch64: Set<UInt32> = [TIS.ELF.Relocation.AArch64.gotPage21, 312]
}

extension `Object Code`.Image {
    private init(unit: `Object Code`.Unit, machO file: Apple.MachO.File) {
        func word(_ bytes: [UInt8], at offset: Int) -> UInt64 { bytes.integer(littleEndian: UInt64.self, at: offset) ?? 0 }
        func target(_ relocation: Apple.MachO.Relocation, addend: Int64) -> `Object Code`.Target? {
            guard relocation.isExternal else { return .address(UInt64(bitPattern: addend)) }
            guard let symbol = `Object Code`.Unit.symbol(relocation.symbol, in: file.symbols) else { return nil }
            return symbol.isDefined
                ? .address(symbol.value &+ UInt64(bitPattern: addend))
                : .symbol(symbol.name, addend)
        }
        var sections: [Section] = []
        var relocations: [UInt64: Relocation] = [:]
        var marks: [UInt64: [`Object Code`.Secret.Mark]] = [:]
        for section in file.sections {
            let bytes = Array(file.contents(of: section))
            if section.segment == "__DWARF" {
                guard section.name == "__rule_secret" else { continue }
                let held = Dictionary(section.relocations.map { (Int($0.address), $0) }, uniquingKeysWith: { $1 })
                let read = Self.marks(bytes) { field in
                    guard let relocation = held[field],
                        case .address(let address)? = target(relocation, addend: Int64(bitPattern: word(bytes, at: field)))
                    else { return nil }
                    return address
                }
                marks.merge(read) { $0 + $1 }
                continue
            }
            let isCode = section.name == "__text" && section.segment == "__TEXT"
            let isConstant = section.segment == "__TEXT" && !isCode
            sections.append(Section(start: section.address, end: section.address &+ section.size, bytes: bytes, isCode: isCode, isConstant: isConstant))
            guard section.name != "__eh_frame", section.name != "__compact_unwind" else { continue }
            var addend: Int64 = 0
            for relocation in section.relocations {
                if relocation.type == Self.addend {
                    addend = Int64(Int32(bitPattern: relocation.symbol << 8) >> 8)
                    continue
                }
                defer { addend = 0 }
                guard relocation.type != Self.subtractor else { continue }
                let held = isCode ? addend : Int64(bitPattern: word(bytes, at: Int(relocation.address)))
                guard let target = target(relocation, addend: held) else { continue }
                relocations[section.address &+ UInt64(relocation.address)] = Relocation(
                    target: target,
                    isIndirect: Self.indirect.contains(relocation.type)
                )
            }
        }
        var exports: [String: UInt64] = [:]
        for symbol in file.symbols where symbol.isDefined && symbol.isExternal { exports[symbol.name] = symbol.value }
        self.init(unit: unit, isARM: true, sections: sections, relocations: relocations, exports: exports, marks: marks)
    }

    private static let addend: UInt8 = 10
    private static let subtractor: UInt8 = 1
    private static let indirect: Set<UInt8> = [5, 6]
}

extension `Object Code`.Image {
    private typealias Entry = (function: Int, address: UInt64, target: `Object Code`.Unit.Site)

    var called: `Object Code`.Unit {
        var readings: [Int: `Object Code`.Program.Body.Reading] = [:]
        let callers = callers()
        let sought = Dictionary(grouping: callers.values.joined(), by: { $0.function }).mapValues { Set($0.map({ $0.address })) }
        func reading(of function: Int) -> `Object Code`.Program.Body.Reading {
            if let held = readings[function] { return held }
            let body = `Object Code`.Program.Body(unit.functions[function], in: self)
            let held = body.reading(isARM: isARM, at: sought[function] ?? []) { isTable($0, in: body.function) }
            readings[function] = held
            return held
        }

        var sites: [Entry] = []
        var asked: [UInt64: Parameter] = [:]
        for site in unit.sites {
            guard case .indirect = site.target else {
                sites.append(site)
                continue
            }
            let read = reading(of: site.function)
            if read.local.contains(site.address) { continue }
            if case .given(let location)? = read.callees[site.address], callers[site.function] != nil {
                asked[site.address] = Parameter(function: site.function, location: location)
            } else {
                sites.append(site)
            }
        }

        var targets: [Parameter: [`Object Code`.Unit.Site]] = [:]
        var forwards: [Parameter: Set<Parameter>] = [:]
        var forwarded: [(function: Int, address: UInt64, parameter: Parameter)] = []
        var unresolved: Set<Parameter> = []
        var pending = Array(Set(asked.values))
        var seen = Set(pending)
        while let parameter = pending.popLast() {
            for caller in callers[parameter.function] ?? [] {
                switch reading(of: caller.function).held[caller.address]?.registers[parameter.location] {
                case .code(let target)?:
                    let passed = site(of: target)
                    sites.append((caller.function, caller.address, passed))
                    targets[parameter, default: []].append(passed)

                case .given(let location)? where callers[caller.function] != nil:
                    let other = Parameter(function: caller.function, location: location)
                    forwards[parameter, default: []].insert(other)
                    forwarded.append((caller.function, caller.address, other))
                    if seen.insert(other).inserted { pending.append(other) }

                default:
                    sites.append((caller.function, caller.address, .indirect))
                    unresolved.insert(parameter)
                }
            }
        }

        func reached(from parameter: Parameter) -> [`Object Code`.Unit.Site] {
            var visited: Set<Parameter> = [parameter]
            var rest = [parameter]
            var found: [`Object Code`.Unit.Site] = []
            var held: Set<`Object Code`.Unit.Site> = []
            var isUnresolved = false
            while let next = rest.popLast() {
                if unresolved.contains(next) { isUnresolved = true }
                for target in targets[next] ?? [] where held.insert(target).inserted { found.append(target) }
                for other in forwards[next] ?? [] where visited.insert(other).inserted { rest.append(other) }
            }
            if isUnresolved { found.append(.indirect) }
            return found
        }

        var passed: [Entry] = []
        for (address, parameter) in asked.sorted(by: { $0.key < $1.key }) {
            passed += reached(from: parameter).map { (parameter.function, address, $0) }
        }
        for site in forwarded {
            passed += reached(from: site.parameter).map { (site.function, site.address, $0) }
        }
        return `Object Code`.Unit(
            object: unit.object,
            functions: unit.functions,
            sites: sites.sorted { $0.address < $1.address },
            references: unit.references,
            pointers: unit.pointers,
            lines: unit.lines,
            passed: passed
        )
    }

    private func callers() -> [Int: [(function: Int, address: UInt64)]] {
        var merged: [String: Int] = [:]
        for (offset, function) in unit.functions.enumerated() where !function.isExternal && function.name.hasSuffix("Tm") {
            merged[function.name] = offset
        }
        guard !merged.isEmpty else { return [:] }
        let offsets = Set(merged.values)
        var callers: [Int: [(function: Int, address: UInt64)]] = [:]
        for site in unit.sites {
            let callee: Int? =
                switch site.target {
                case .address(let address): unit.function(at: address).flatMap { unit.functions[$0].start == address ? $0 : nil }
                case .symbol(let name, _): merged[name]
                case .indirect: nil
                }
            guard let callee, offsets.contains(callee) else { continue }
            callers[callee, default: []].append((site.function, site.address))
        }
        return callers.filter { callee, sites in sites.contains { $0.function != callee } }
    }

    private func site(of target: `Object Code`.Target) -> `Object Code`.Unit.Site {
        switch target {
        case .address(let address): unit.function(at: address) == nil ? .indirect : .address(address)
        case .symbol(let name, let addend): addend == 0 ? .symbol(name: name, isLocal: false) : .indirect
        }
    }

    private func isTable(_ target: `Object Code`.Target, in function: (name: String, isExternal: Bool, start: UInt64, end: UInt64)) -> Bool {
        guard case .address(let table) = target, section(at: table)?.isCode == false, case .address(let first)? = relocations[table]?.target
        else { return false }
        return function.start < first && first < function.end
    }
}
