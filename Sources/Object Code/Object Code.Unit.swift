internal import Apple_Mach_O
internal import DWARF
internal import Intel_SDM
internal import Standard_Library_Extensions
internal import TIS_ELF

extension `Object Code` {
    internal struct Unit {
        let object: String
        let functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
        let sites: [(function: Int, address: UInt64, target: Site)]
        let references: [(function: Int, address: UInt64, symbol: String)]
        let pointers: [(function: Int, address: UInt64, symbol: String, isLocal: Bool)]
        let lines: Lines
        var passed: [(function: Int, address: UInt64, target: Site)] = []
    }
}

extension `Object Code`.Unit {
    init(object: String, file: `Object Code`.File) throws(`Object Code`.Error) {
        switch file {
        case .elf(let file): try self.init(object: object, elf: file)
        case .machO(let file): try self.init(object: object, machO: file)
        }
    }

    static func lines(
        object: String,
        line: [UInt8],
        lineStrings: [UInt8],
        strings: [UInt8]
    ) throws(`Object Code`.Error) -> `Object Code`.Lines {
        do {
            return `Object Code`.Lines(try DWARF.Line.Program.all(in: line, lineStrings: lineStrings, strings: strings))
        } catch {
            throw .dwarf(path: object, error)
        }
    }

    private init(object: String, machO file: Apple.MachO.File) throws(`Object Code`.Error) {
        guard let index = file.sections.firstIndex(where: { $0.name == "__text" && $0.segment == "__TEXT" }) else {
            self.init(object: object, functions: [], sites: [], references: [], pointers: [], lines: `Object Code`.Lines([]))
            return
        }
        let text = file.sections[index]
        let functions = Self.functions(of: file, section: index + 1, text: text)
        func dwarf(_ name: String) -> [UInt8] { file.section(name, in: "__DWARF").map { Array(file.contents(of: $0)) } ?? [] }
        self.init(
            object: object,
            functions: functions,
            sites: Self.sites(of: file, text: text, functions: functions),
            references: Self.references(of: file, text: text, functions: functions),
            pointers: Self.pointers(of: file, text: text, functions: functions),
            lines: try Self.lines(
                object: object,
                line: dwarf("__debug_line"),
                lineStrings: dwarf("__debug_line_str"),
                strings: dwarf("__debug_str")
            )
        )
    }

    static func symbol<Symbol>(_ index: UInt32, in symbols: [Symbol]) -> Symbol? {
        Int(index) < symbols.count ? symbols[Int(index)] : nil
    }

    private static func section(of symbol: TIS.ELF.Symbol, in file: TIS.ELF.File) -> TIS.ELF.Section? {
        Int(symbol.section) < file.sections.count ? file.sections[Int(symbol.section)] : nil
    }

    func function(at address: UInt64) -> Int? {
        Self.function(in: functions, at: address)
    }

    func function(covering address: UInt64) -> (name: String, isExternal: Bool, start: UInt64, end: UInt64)? {
        Self.covering(address, in: functions)?.function
    }

    static func function(
        in functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)],
        at address: UInt64
    ) -> Int? {
        covering(address, in: functions)?.index
    }

    private static func covering(
        _ address: UInt64,
        in functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
    ) -> (index: Int, function: (name: String, isExternal: Bool, start: UInt64, end: UInt64))? {
        let index = functions.index(partitioning: { $0.start > address }) &- 1
        guard let function = functions.element(at: index), address < function.end else { return nil }
        return (index, function)
    }

    private static func functions(
        of file: Apple.MachO.File,
        section: Int,
        text: Apple.MachO.Section
    ) -> [(name: String, isExternal: Bool, start: UInt64, end: UInt64)] {
        var chosen: [UInt64: Apple.MachO.Symbol] = [:]
        for symbol in file.symbols where symbol.isDefined && Int(symbol.section) == section {
            if let held = chosen[symbol.value], rank(of: held) <= rank(of: symbol) { continue }
            chosen[symbol.value] = symbol
        }
        let starts = chosen.sorted { $0.key < $1.key }
        let ends = starts.dropFirst().map({ $0.key }) + [text.address &+ text.size]
        return zip(starts, ends).map { start, end in (start.value.name, start.value.isExternal, start.key, end) }
    }

    private static func rank(of symbol: Apple.MachO.Symbol) -> Int {
        symbol.isExternal ? 0 : symbol.name.hasPrefix("l") || symbol.name.hasPrefix("L") ? 2 : 1
    }

    private static func sites(
        of file: Apple.MachO.File,
        text: Apple.MachO.Section,
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
    ) -> [(function: Int, address: UInt64, target: Site)] {
        let code = Array(file.contents(of: text))
        var sites: [(function: Int, address: UInt64, target: Site)] = []
        var relocated = Set<UInt64>()
        for relocation in text.relocations where relocation.type == Apple.MachO.Relocation.Kind.branch26 {
            let address = text.address &+ UInt64(relocation.address)
            relocated.insert(address)
            guard let function = function(in: functions, at: address) else { continue }
            let target: Site
            if relocation.isExternal {
                guard let symbol = Self.symbol(relocation.symbol, in: file.symbols) else { continue }
                target = .symbol(name: symbol.name, isLocal: symbol.isDefined && !symbol.isExternal)
            } else {
                guard let instruction = code.integer(littleEndian: UInt32.self, at: Int(relocation.address)) else { continue }
                target = .address(Self.destination(of: instruction, at: address))
            }
            sites.append((function, address, target))
        }
        for offset in stride(from: 0, to: code.count, by: 4) {
            guard let instruction = code.integer(littleEndian: UInt32.self, at: offset) else { break }
            let address = text.address &+ UInt64(truncatingIfNeeded: offset)
            let target: Site
            if instruction & 0xFC00_0000 == 0x9400_0000, !relocated.contains(address) {
                target = .address(Self.destination(of: instruction, at: address))
            } else if Self.isIndirect(instruction) {
                target = .indirect
            } else {
                continue
            }
            guard let function = function(in: functions, at: address) else { continue }
            sites.append((function, address, target))
        }
        return sites.sorted { $0.address < $1.address }
    }

    private static func references(
        of file: Apple.MachO.File,
        text: Apple.MachO.Section,
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
    ) -> [(function: Int, address: UInt64, symbol: String)] {
        let pages: Set<UInt8> = [Apple.MachO.Relocation.Kind.page21, Apple.MachO.Relocation.Kind.gotLoadPage21]
        var references: [(function: Int, address: UInt64, symbol: String)] = []
        for relocation in text.relocations where relocation.isExternal && pages.contains(relocation.type) {
            guard let symbol = Self.symbol(relocation.symbol, in: file.symbols) else { continue }
            if symbol.isDefined, let section = file.sections.element(at: Int(symbol.section) &- 1) {
                guard section.segment != "__TEXT", section.name != "__const" else { continue }
            }
            let address = text.address &+ UInt64(relocation.address)
            guard let function = function(in: functions, at: address) else { continue }
            references.append((function, address, symbol.name))
        }
        return references.sorted { $0.address < $1.address }
    }

    private static func pointers(
        of file: Apple.MachO.File,
        text: Apple.MachO.Section,
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
    ) -> [(function: Int, address: UInt64, symbol: String, isLocal: Bool)] {
        let pages: Set<UInt8> = [Apple.MachO.Relocation.Kind.page21, Apple.MachO.Relocation.Kind.gotLoadPage21]
        var pointers: [(function: Int, address: UInt64, symbol: String, isLocal: Bool)] = []
        for relocation in text.relocations where relocation.isExternal && pages.contains(relocation.type) {
            guard let symbol = Self.symbol(relocation.symbol, in: file.symbols), let pointee = Self.pointee(of: symbol.name) else { continue }
            let address = text.address &+ UInt64(relocation.address)
            guard let function = function(in: functions, at: address) else { continue }
            pointers.append((function, address, pointee, symbol.isDefined && !symbol.isExternal))
        }
        return pointers.sorted { $0.address < $1.address }
    }

    private static func pointee(of symbol: String) -> String? {
        guard symbol.hasPrefix("$s") || symbol.hasPrefix("_$s"), symbol.hasSuffix("Tu") else { return nil }
        return String(symbol.dropLast(2))
    }

    private static func destination(of instruction: UInt32, at address: UInt64) -> UInt64 {
        address &+ UInt64(bitPattern: Int64(Int32(bitPattern: instruction << 6) >> 4))
    }

    static func isIndirect(_ instruction: UInt32) -> Bool {
        let plain = instruction & 0xFFDF_FC1F
        let authenticated = instruction & 0xFEDF_F800
        return plain == 0xD61F_0000 || authenticated == 0xD61F_0800
    }
}

extension `Object Code`.Unit {
    private init(object: String, elf file: TIS.ELF.File) throws(`Object Code`.Error) {
        guard file.machine == TIS.ELF.Machine.x86_64 || file.machine == TIS.ELF.Machine.aarch64 else {
            throw .machine(path: object, file.machine)
        }
        let arm = file.machine == TIS.ELF.Machine.aarch64
        let bases = Self.bases(of: file)
        let functions = Self.functions(of: file, bases: bases)
        var sites: [(function: Int, address: UInt64, target: Site)] = []
        var references: [(function: Int, address: UInt64, symbol: String)] = []
        var pointers: [(function: Int, address: UInt64, symbol: String, isLocal: Bool)] = []
        for (index, section) in file.sections.enumerated() where section.isExecutable {
            guard let base = bases[index] else { continue }
            if arm {
                Self.walkARM64(
                    file,
                    section: section,
                    base: base,
                    bases: bases,
                    functions: functions,
                    sites: &sites,
                    references: &references,
                    pointers: &pointers
                )
            } else {
                Self.walk(
                    file,
                    section: section,
                    base: base,
                    bases: bases,
                    functions: functions,
                    sites: &sites,
                    references: &references,
                    pointers: &pointers
                )
            }
        }
        func dwarf(_ name: String) -> [UInt8] {
            guard let index = file.sections.firstIndex(where: { $0.name == name }) else { return [] }
            return Self.relocated(file, section: index, bases: bases, arm: arm)
        }
        self.init(
            object: object,
            functions: functions,
            sites: sites.sorted { $0.address < $1.address },
            references: references.sorted { $0.address < $1.address },
            pointers: pointers.sorted { $0.address < $1.address },
            lines: try Self.lines(
                object: object,
                line: dwarf(".debug_line"),
                lineStrings: dwarf(".debug_line_str"),
                strings: dwarf(".debug_str")
            )
        )
    }

    static func bases(of file: TIS.ELF.File) -> [Int: UInt64] {
        var bases: [Int: UInt64] = [:]
        var next: UInt64 = 0x1000
        for (index, section) in file.sections.enumerated() where section.isAllocated {
            bases[index] = next
            next = (next &+ section.size &+ 15) & ~15
        }
        return bases
    }

    private static func functions(
        of file: TIS.ELF.File,
        bases: [Int: UInt64]
    ) -> [(name: String, isExternal: Bool, start: UInt64, end: UInt64)] {
        var chosen: [UInt64: (name: String, isExternal: Bool, end: UInt64)] = [:]
        for symbol in file.symbols where symbol.isFunction && symbol.isDefined {
            guard let section = section(of: symbol, in: file), section.isExecutable, let base = bases[Int(symbol.section)] else { continue }
            let start = base &+ symbol.value
            let end = start &+ (symbol.size > 0 ? symbol.size : section.size &- symbol.value)
            if let held = chosen[start], held.isExternal || !symbol.isExternal { continue }
            chosen[start] = (symbol.name, symbol.isExternal, end)
        }
        return chosen.sorted { $0.key < $1.key }.map { start, function in
            (function.name, function.isExternal, start, function.end)
        }
    }

    private static func walk(
        _ file: TIS.ELF.File,
        section: TIS.ELF.Section,
        base: UInt64,
        bases: [Int: UInt64],
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)],
        sites: inout [(function: Int, address: UInt64, target: Site)],
        references: inout [(function: Int, address: UInt64, symbol: String)],
        pointers: inout [(function: Int, address: UInt64, symbol: String, isLocal: Bool)]
    ) {
        let code = Array(file.contents(of: section))
        var relocations: [UInt64: TIS.ELF.Relocation] = [:]
        for relocation in section.relocations { relocations[relocation.offset] = relocation }
        var rest = code[...]
        while !rest.isEmpty {
            guard let instruction = Intel.SDM.Instruction(decoding: code, at: Ordinal(UInt(bitPattern: rest.startIndex))) else { return }
            let bytes = rest.prefix(max(1, Int(bitPattern: instruction.length)))
            rest = rest.dropFirst(bytes.count)
            let address = base &+ UInt64(truncatingIfNeeded: bytes.startIndex)
            let next = base &+ UInt64(truncatingIfNeeded: bytes.endIndex)
            guard let function = function(in: functions, at: address) else { continue }
            var call: UInt64?
            if instruction.map == .primary, instruction.opcode == 0xE8 || instruction.opcode == 0xE9 {
                let operand = bytes.suffix(4)
                let field = UInt64(truncatingIfNeeded: operand.startIndex)
                call = field
                if let relocation = relocations[field] {
                    if let target = Self.target(of: relocation, in: file, bases: bases) { sites.append((function, address, target)) }
                } else {
                    let displacement = operand.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                    let destination = next &+ UInt64(bitPattern: Int64(Int32(bitPattern: displacement)))
                    if instruction.opcode == 0xE8 || Self.leaves(function, to: destination, in: functions) {
                        sites.append((function, address, .address(destination)))
                    }
                }
            } else if instruction.map == .primary, instruction.opcode == 0xEB, let displacement = bytes.last {
                let destination = next &+ UInt64(bitPattern: Int64(Int8(bitPattern: displacement)))
                if Self.leaves(function, to: destination, in: functions) { sites.append((function, address, .address(destination))) }
            } else if instruction.map == .primary, instruction.opcode == 0xFF, let register = instruction.register, (2...5).contains(register) {
                sites.append((function, address, .indirect))
            }
            for index in bytes.indices.dropFirst() {
                let field = UInt64(truncatingIfNeeded: index)
                guard field != call, let relocation = relocations[field], Self.data.contains(relocation.type) else { continue }
                if let pointer = Self.pointer(of: relocation, in: file) {
                    pointers.append((function, address, pointer.symbol, pointer.isLocal))
                }
                if let symbol = Self.datum(of: relocation, in: file) { references.append((function, address, symbol)) }
            }
        }
    }

    private static func leaves(
        _ function: Int,
        to destination: UInt64,
        in functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
    ) -> Bool {
        Self.function(in: functions, at: destination).map { $0 != function } ?? false
    }

    private static func target(
        of relocation: TIS.ELF.Relocation,
        in file: TIS.ELF.File,
        bases: [Int: UInt64],
        bias: Int64 = 4
    ) -> Site? {
        guard let symbol = symbol(relocation.symbol, in: file.symbols) else { return nil }
        if symbol.isSection {
            guard let base = bases[Int(symbol.section)] else { return nil }
            return .address(base &+ UInt64(bitPattern: relocation.addend &+ bias))
        }
        return .symbol(name: symbol.name, isLocal: symbol.isDefined && !symbol.isExternal)
    }

    private static func datum(of relocation: TIS.ELF.Relocation, in file: TIS.ELF.File, arm: Bool = false) -> String? {
        guard let symbol = symbol(relocation.symbol, in: file.symbols) else { return nil }
        guard symbol.isDefined else { return symbol.name }
        guard let section = section(of: symbol, in: file), section.isWritable, !section.name.hasPrefix(".data.rel.ro") else { return nil }
        return Self.referent(of: relocation, symbol: symbol, in: file, arm: arm)?.name
    }

    private static func pointer(
        of relocation: TIS.ELF.Relocation,
        in file: TIS.ELF.File,
        arm: Bool = false
    ) -> (symbol: String, isLocal: Bool)? {
        guard let symbol = symbol(relocation.symbol, in: file.symbols),
            let referent = Self.referent(of: relocation, symbol: symbol, in: file, arm: arm),
            let pointee = Self.pointee(of: referent.name)
        else { return nil }
        return (pointee, referent.isDefined && !referent.isExternal)
    }

    private static func referent(
        of relocation: TIS.ELF.Relocation,
        symbol: TIS.ELF.Symbol,
        in file: TIS.ELF.File,
        arm: Bool
    ) -> TIS.ELF.Symbol? {
        guard symbol.isSection else { return symbol }
        let pcRelative =
            !arm && relocation.type != TIS.ELF.Relocation.AMD64.absolute64
            && relocation.type != TIS.ELF.Relocation.AMD64.absolute32
            && relocation.type != TIS.ELF.Relocation.AMD64.signed32
        let at = UInt64(bitPattern: relocation.addend &+ (pcRelative ? 4 : 0))
        return file.symbols.first { $0.section == symbol.section && !$0.isSection && $0.value <= at && at < $0.value &+ max($0.size, 1) }
    }

    private static func walkARM64(
        _ file: TIS.ELF.File,
        section: TIS.ELF.Section,
        base: UInt64,
        bases: [Int: UInt64],
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)],
        sites: inout [(function: Int, address: UInt64, target: Site)],
        references: inout [(function: Int, address: UInt64, symbol: String)],
        pointers: inout [(function: Int, address: UInt64, symbol: String, isLocal: Bool)]
    ) {
        let code = Array(file.contents(of: section))
        var relocations: [UInt64: TIS.ELF.Relocation] = [:]
        for relocation in section.relocations { relocations[relocation.offset] = relocation }
        for offset in stride(from: 0, to: code.count, by: 4) {
            guard let instruction = code.integer(littleEndian: UInt32.self, at: offset) else { return }
            let address = base &+ UInt64(truncatingIfNeeded: offset)
            guard let function = function(in: functions, at: address) else { continue }
            let isCall = instruction & 0xFC00_0000 == 0x9400_0000
            if let relocation = relocations[UInt64(truncatingIfNeeded: offset)] {
                switch relocation.type {
                case TIS.ELF.Relocation.AArch64.call26, TIS.ELF.Relocation.AArch64.jump26:
                    if let target = Self.target(of: relocation, in: file, bases: bases, bias: 0) {
                        sites.append((function, address, target))
                    }

                case TIS.ELF.Relocation.AArch64.page21, TIS.ELF.Relocation.AArch64.gotPage21:
                    if let pointer = Self.pointer(of: relocation, in: file, arm: true) {
                        pointers.append((function, address, pointer.symbol, pointer.isLocal))
                    }
                    if let symbol = Self.datum(of: relocation, in: file, arm: true) {
                        references.append((function, address, symbol))
                    }

                default: break
                }
            } else if isCall || instruction & 0xFC00_0000 == 0x1400_0000 {
                let destination = Self.destination(of: instruction, at: address)
                if isCall || Self.leaves(function, to: destination, in: functions) { sites.append((function, address, .address(destination))) }
            }
            if Self.isIndirect(instruction) { sites.append((function, address, .indirect)) }
        }
    }

    private static let data: Set<UInt32> = [
        TIS.ELF.Relocation.AMD64.absolute64, TIS.ELF.Relocation.AMD64.pc32, TIS.ELF.Relocation.AMD64.gotpcrel,
        TIS.ELF.Relocation.AMD64.absolute32, TIS.ELF.Relocation.AMD64.signed32, TIS.ELF.Relocation.AMD64.gotpcrelx,
        TIS.ELF.Relocation.AMD64.rexGotpcrelx,
    ]

    private static func relocated(_ file: TIS.ELF.File, section index: Int, bases: [Int: UInt64], arm: Bool) -> [UInt8] {
        let section = file.sections[index]
        var bytes = Array(file.contents(of: section))
        for relocation in section.relocations {
            guard let symbol = symbol(relocation.symbol, in: file.symbols) else { continue }
            let base = bases[Int(symbol.section)] ?? 0
            var value = UInt64(bitPattern: Int64(bitPattern: base &+ symbol.value) &+ relocation.addend)
            let isLong: Bool
            switch (arm, relocation.type) {
            case (false, TIS.ELF.Relocation.AMD64.absolute64), (true, TIS.ELF.Relocation.AArch64.absolute64): isLong = true

            case (false, TIS.ELF.Relocation.AMD64.absolute32), (false, TIS.ELF.Relocation.AMD64.signed32),
                (true, TIS.ELF.Relocation.AArch64.absolute32):
                isLong = false

            default: continue
            }
            let width = isLong ? 8 : 4
            let offset: UInt64 = relocation.offset
            let field = bytes.indices.dropFirst(max(0, Int(clamping: offset))).prefix(width)
            guard field.count == width else { continue }
            for index in field {
                bytes[index] = UInt8(truncatingIfNeeded: value)
                value >>= 8
            }
        }
        return bytes
    }
}
