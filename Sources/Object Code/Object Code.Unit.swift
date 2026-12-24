internal import Apple_Mach_O
internal import DWARF
internal import Intel_SDM
internal import TIS_ELF

extension `Object Code` {
    internal struct Unit {
        let object: String
        let functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
        let sites: [(function: Int, address: UInt64, target: Site)]
        let references: [(function: Int, address: UInt64, symbol: String)]
        let lines: Lines
    }
}

extension `Object Code`.Unit {
    init(object: String, bytes: [UInt8]) throws(`Object Code`.Error) {
        if bytes.starts(with: [0x7F, 0x45, 0x4C, 0x46]) {
            try self.init(object: object, elf: bytes)
        } else {
            try self.init(object: object, machO: bytes)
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

    init(object: String, machO bytes: [UInt8]) throws(`Object Code`.Error) {
        let file: Apple.MachO.File
        do { file = try Apple.MachO.File(bytes) } catch { throw .machO(path: object, error) }
        guard let index = file.sections.firstIndex(where: { $0.name == "__text" && $0.segment == "__TEXT" }) else {
            self.init(object: object, functions: [], sites: [], references: [], lines: `Object Code`.Lines([]))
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
            lines: try Self.lines(
                object: object,
                line: dwarf("__debug_line"),
                lineStrings: dwarf("__debug_line_str"),
                strings: dwarf("__debug_str")
            )
        )
    }

    func function(at address: UInt64) -> Int? {
        Self.function(in: functions, at: address)
    }

    static func function(
        in functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)],
        at address: UInt64
    ) -> Int? {
        var low = 0
        var high = functions.count
        while low < high {
            let middle = (low + high) / 2
            if functions[middle].start <= address { low = middle + 1 } else { high = middle }
        }
        guard low > 0, address < functions[low - 1].end else { return nil }
        return low - 1
    }

    private static func functions(
        of file: Apple.MachO.File,
        section: Int,
        text: Apple.MachO.Section
    ) -> [(name: String, isExternal: Bool, start: UInt64, end: UInt64)] {
        let defined = file.symbols.filter { $0.isDefined && Int($0.section) == section }
        let byAddress = Dictionary(grouping: defined, by: \.value).sorted { $0.key < $1.key }
        let textEnd = text.address &+ text.size
        return byAddress.indices.map { position in
            let (start, names) = byAddress[position]
            let chosen =
                names.first(where: \.isExternal)
                ?? names.first(where: { !$0.name.hasPrefix("l") && !$0.name.hasPrefix("L") })
                ?? names[0]
            let end = position + 1 < byAddress.count ? byAddress[position + 1].key : textEnd
            return (chosen.name, chosen.isExternal, start, end)
        }
    }

    private static func sites(
        of file: Apple.MachO.File,
        text: Apple.MachO.Section,
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
    ) -> [(function: Int, address: UInt64, target: Site)] {
        let code = Array(file.contents(of: text))
        func word(at offset: Int) -> UInt32 {
            guard offset >= 0, offset + 4 <= code.count else { return 0 }
            return code[offset..<(offset + 4)].reversed().reduce(0) { $0 << 8 | UInt32($1) }
        }
        func destination(of offset: Int) -> UInt64 {
            let immediate = Int64(Int32(bitPattern: word(at: offset) << 6) >> 6) * 4
            return text.address &+ UInt64(offset) &+ UInt64(bitPattern: immediate)
        }
        var sites: [(function: Int, address: UInt64, target: Site)] = []
        var relocated = Set<UInt32>()
        for relocation in text.relocations where relocation.type == Apple.MachO.Relocation.Kind.branch26 {
            relocated.insert(relocation.address)
            let address = text.address &+ UInt64(relocation.address)
            guard let function = function(in: functions, at: address) else { continue }
            let target: Site
            if relocation.isExternal {
                guard Int(relocation.symbol) < file.symbols.count else { continue }
                let symbol = file.symbols[Int(relocation.symbol)]
                target = .symbol(name: symbol.name, isLocal: symbol.isDefined && !symbol.isExternal)
            } else {
                target = .address(destination(of: Int(relocation.address)))
            }
            sites.append((function, address, target))
        }
        for offset in stride(from: 0, to: code.count - 3, by: 4) {
            let instruction = word(at: offset)
            let address = text.address &+ UInt64(offset)
            let target: Site
            if instruction & 0xFC00_0000 == 0x9400_0000, !relocated.contains(UInt32(offset)) {
                target = .address(destination(of: offset))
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
            guard Int(relocation.symbol) < file.symbols.count else { continue }
            let symbol = file.symbols[Int(relocation.symbol)]
            if symbol.isDefined, symbol.section > 0, Int(symbol.section) <= file.sections.count {
                let section = file.sections[Int(symbol.section) - 1]
                guard section.segment != "__TEXT", section.name != "__const" else { continue }
            }
            let address = text.address &+ UInt64(relocation.address)
            guard let function = function(in: functions, at: address) else { continue }
            references.append((function, address, symbol.name))
        }
        return references.sorted { $0.address < $1.address }
    }

    static func isIndirect(_ instruction: UInt32) -> Bool {
        let plain = instruction & 0xFFDF_FC1F
        let authenticated = instruction & 0xFEDF_F800
        return plain == 0xD61F_0000 || authenticated == 0xD61F_0800
    }
}

extension `Object Code`.Unit {
    init(object: String, elf bytes: [UInt8]) throws(`Object Code`.Error) {
        let file: TIS.ELF.File
        do { file = try TIS.ELF.File(bytes) } catch { throw .elf(path: object, error) }
        guard file.machine == TIS.ELF.Machine.x86_64 || file.machine == TIS.ELF.Machine.aarch64 else {
            throw .machine(path: object, file.machine)
        }
        let arm = file.machine == TIS.ELF.Machine.aarch64
        let bases = Self.bases(of: file)
        let functions = Self.functions(of: file, bases: bases)
        var sites: [(function: Int, address: UInt64, target: Site)] = []
        var references: [(function: Int, address: UInt64, symbol: String)] = []
        for (index, section) in file.sections.enumerated() where section.isExecutable && section.isAllocated {
            guard let base = bases[index] else { continue }
            if arm {
                Self.walkARM64(file, section: section, base: base, bases: bases, functions: functions, sites: &sites, references: &references)
            } else {
                Self.walk(file, section: section, base: base, bases: bases, functions: functions, sites: &sites, references: &references)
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
            let index = Int(symbol.section)
            guard index < file.sections.count, file.sections[index].isExecutable, let base = bases[index] else { continue }
            let start = base &+ symbol.value
            let end = start &+ (symbol.size > 0 ? symbol.size : file.sections[index].size &- symbol.value)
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
        references: inout [(function: Int, address: UInt64, symbol: String)]
    ) {
        let code = Array(file.contents(of: section))
        var relocations: [UInt64: TIS.ELF.Relocation] = [:]
        for relocation in section.relocations { relocations[relocation.offset] = relocation }
        var offset = 0
        while offset < code.count {
            guard let instruction = Intel.SDM.Instruction(decoding: code, at: Ordinal(UInt(offset))) else { return }
            let length = Int(bitPattern: instruction.length)
            let address = base &+ UInt64(offset)
            defer { offset += length }
            guard let function = function(in: functions, at: address) else { continue }
            var call: UInt64?
            if instruction.map == .primary, instruction.opcode == 0xE8 || instruction.opcode == 0xE9 {
                let field = UInt64(offset + length - 4)
                call = field
                if let relocation = relocations[field] {
                    if let target = Self.target(of: relocation, in: file, bases: bases) { sites.append((function, address, target)) }
                } else {
                    let displacement = code[(offset + length - 4)..<(offset + length)].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                    let destination = address &+ UInt64(length) &+ UInt64(bitPattern: Int64(Int32(bitPattern: displacement)))
                    if instruction.opcode == 0xE8 || Self.leaves(function, to: destination, in: functions) {
                        sites.append((function, address, .address(destination)))
                    }
                }
            } else if instruction.map == .primary, instruction.opcode == 0xEB {
                let destination = address &+ UInt64(length) &+ UInt64(bitPattern: Int64(Int8(bitPattern: code[offset + length - 1])))
                if Self.leaves(function, to: destination, in: functions) { sites.append((function, address, .address(destination))) }
            } else if instruction.map == .primary, instruction.opcode == 0xFF, let register = instruction.register, (2...5).contains(register) {
                sites.append((function, address, .indirect))
            }
            for field in UInt64(offset + 1)..<UInt64(offset + length) where field != call {
                guard let relocation = relocations[field], Self.data.contains(relocation.type),
                    let symbol = Self.datum(of: relocation, in: file)
                else { continue }
                references.append((function, address, symbol))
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
        guard Int(relocation.symbol) < file.symbols.count else { return nil }
        let symbol = file.symbols[Int(relocation.symbol)]
        if symbol.isSection {
            guard let base = bases[Int(symbol.section)] else { return nil }
            return .address(base &+ UInt64(bitPattern: relocation.addend &+ bias))
        }
        return .symbol(name: symbol.name, isLocal: symbol.isDefined && !symbol.isExternal)
    }

    private static func datum(of relocation: TIS.ELF.Relocation, in file: TIS.ELF.File, arm: Bool = false) -> String? {
        guard Int(relocation.symbol) < file.symbols.count else { return nil }
        let symbol = file.symbols[Int(relocation.symbol)]
        guard symbol.isDefined else { return symbol.name }
        let index = Int(symbol.section)
        guard index < file.sections.count else { return nil }
        let section = file.sections[index]
        guard section.isWritable, !section.name.hasPrefix(".data.rel.ro") else { return nil }
        guard symbol.isSection else { return symbol.name }
        let pcRelative =
            !arm && relocation.type != TIS.ELF.Relocation.AMD64.absolute64
            && relocation.type != TIS.ELF.Relocation.AMD64.absolute32
            && relocation.type != TIS.ELF.Relocation.AMD64.signed32
        let at = UInt64(bitPattern: relocation.addend &+ (pcRelative ? 4 : 0))
        return file.symbols.first { $0.section == symbol.section && !$0.isSection && $0.value <= at && at < $0.value &+ max($0.size, 1) }?.name
    }

    private static func walkARM64(
        _ file: TIS.ELF.File,
        section: TIS.ELF.Section,
        base: UInt64,
        bases: [Int: UInt64],
        functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)],
        sites: inout [(function: Int, address: UInt64, target: Site)],
        references: inout [(function: Int, address: UInt64, symbol: String)]
    ) {
        let code = Array(file.contents(of: section))
        var relocations: [UInt64: TIS.ELF.Relocation] = [:]
        for relocation in section.relocations { relocations[relocation.offset] = relocation }
        for offset in stride(from: 0, to: code.count - 3, by: 4) {
            let instruction = code[offset..<(offset + 4)].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let address = base &+ UInt64(offset)
            guard let function = function(in: functions, at: address) else { continue }
            let isCall = instruction & 0xFC00_0000 == 0x9400_0000
            if let relocation = relocations[UInt64(offset)] {
                switch relocation.type {
                case TIS.ELF.Relocation.AArch64.call26, TIS.ELF.Relocation.AArch64.jump26:
                    if let target = Self.target(of: relocation, in: file, bases: bases, bias: 0) {
                        sites.append((function, address, target))
                    }

                case TIS.ELF.Relocation.AArch64.page21, TIS.ELF.Relocation.AArch64.gotPage21:
                    if let symbol = Self.datum(of: relocation, in: file, arm: true) {
                        references.append((function, address, symbol))
                    }

                default: break
                }
            } else if isCall || instruction & 0xFC00_0000 == 0x1400_0000 {
                let immediate = Int64(Int32(bitPattern: instruction << 6) >> 6) * 4
                let destination = address &+ UInt64(bitPattern: immediate)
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
        for relocation in section.relocations where Int(relocation.symbol) < file.symbols.count {
            let symbol = file.symbols[Int(relocation.symbol)]
            let base = bases[Int(symbol.section)] ?? 0
            let value = UInt64(bitPattern: Int64(bitPattern: base &+ symbol.value) &+ relocation.addend)
            let width: Int
            switch (arm, relocation.type) {
            case (false, TIS.ELF.Relocation.AMD64.absolute64), (true, TIS.ELF.Relocation.AArch64.absolute64): width = 8

            case (false, TIS.ELF.Relocation.AMD64.absolute32), (false, TIS.ELF.Relocation.AMD64.signed32),
                (true, TIS.ELF.Relocation.AArch64.absolute32):
                width = 4

            default: continue
            }
            let start = Int(relocation.offset)
            guard start >= 0, start + width <= bytes.count else { continue }
            for byte in 0..<width { bytes[start + byte] = UInt8(truncatingIfNeeded: value >> (8 * UInt64(byte))) }
        }
        return bytes
    }
}
