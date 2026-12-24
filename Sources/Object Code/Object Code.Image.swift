internal import Apple_Mach_O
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
        let unit = try `Object Code`.Unit(object: object, bytes: bytes)
        if bytes.starts(with: [0x7F, 0x45, 0x4C, 0x46]) {
            let file: TIS.ELF.File
            do { file = try TIS.ELF.File(bytes) } catch { throw .elf(path: object, error) }
            self.init(unit: unit, elf: file)
        } else {
            let file: Apple.MachO.File
            do { file = try Apple.MachO.File(bytes) } catch { throw .machO(path: object, error) }
            self.init(unit: unit, machO: file)
        }
    }

    func section(at address: UInt64) -> Int? {
        var low = 0
        var high = sections.count
        while low < high {
            let middle = (low + high) / 2
            if sections[middle].start <= address { low = middle + 1 } else { high = middle }
        }
        return low > 0 && address < sections[low - 1].end ? low - 1 : nil
    }

    private static func marks(_ bytes: [UInt8], at address: (Int) -> UInt64?) -> [UInt64: [`Object Code`.Secret.Mark]] {
        var marks: [UInt64: [`Object Code`.Secret.Mark]] = [:]
        for (field, mark) in `Object Code`.Secret.Mark.read(bytes) {
            guard let place = address(field) else { continue }
            marks[place, default: []].append(mark)
        }
        return marks
    }
}

extension `Object Code`.Image {
    private init(unit: `Object Code`.Unit, elf file: TIS.ELF.File) {
        let bases = `Object Code`.Unit.bases(of: file)
        func target(_ relocation: TIS.ELF.Relocation) -> `Object Code`.Target? {
            guard Int(relocation.symbol) < file.symbols.count else { return nil }
            let symbol = file.symbols[Int(relocation.symbol)]
            guard symbol.isDefined else { return .symbol(symbol.name, relocation.addend) }
            return bases[Int(symbol.section)].map { .address($0 &+ symbol.value &+ UInt64(bitPattern: relocation.addend)) }
        }
        let arm = file.machine == TIS.ELF.Machine.aarch64
        var sections: [Section] = []
        var relocations: [UInt64: Relocation] = [:]
        var marks: [UInt64: [`Object Code`.Secret.Mark]] = [:]
        for (index, section) in file.sections.enumerated() {
            if section.name == ".rule.secret" {
                let targets = Dictionary(section.relocations.map { (Int($0.offset), target($0)) }, uniquingKeysWith: { $1 })
                let read = Self.marks(Array(file.contents(of: section))) { field in
                    if case .address(let address)?? = targets[field] { address } else { nil }
                }
                marks.merge(read) { $0 + $1 }
            }
            guard section.isAllocated, let base = bases[index] else { continue }
            sections.append(
                Section(start: base, end: base &+ section.size, bytes: Array(file.contents(of: section)), isCode: section.isExecutable)
            )
            for relocation in section.relocations {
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
        func word(_ bytes: [UInt8], at offset: Int) -> UInt64 {
            guard offset >= 0, offset + 8 <= bytes.count else { return 0 }
            return bytes[offset..<(offset + 8)].reversed().reduce(0) { $0 << 8 | UInt64($1) }
        }
        func target(_ relocation: Apple.MachO.Relocation, addend: Int64) -> `Object Code`.Target? {
            guard relocation.isExternal else { return .address(UInt64(bitPattern: addend)) }
            guard Int(relocation.symbol) < file.symbols.count else { return nil }
            let symbol = file.symbols[Int(relocation.symbol)]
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
            sections.append(Section(start: section.address, end: section.address &+ section.size, bytes: bytes, isCode: isCode))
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
