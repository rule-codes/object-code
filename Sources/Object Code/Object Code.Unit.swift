internal import Apple_Mach_O
internal import DWARF

extension `Object Code` {
    internal struct Unit {
        let object: String
        let file: Apple.MachO.File
        let functions: [(name: String, isExternal: Bool, start: UInt64, end: UInt64)]
        let sites: [(function: Int, address: UInt64, target: Site)]
        let references: [(function: Int, address: UInt64, symbol: String)]
        let lines: Lines
    }
}

extension `Object Code`.Unit {
    init(object: String, bytes: [UInt8]) throws(`Object Code`.Error) {
        let file: Apple.MachO.File
        do { file = try Apple.MachO.File(bytes) } catch { throw .machO(path: object, error) }
        self.object = object
        self.file = file
        guard let index = file.sections.firstIndex(where: { $0.name == "__text" && $0.segment == "__TEXT" }) else {
            self.functions = []
            self.sites = []
            self.references = []
            self.lines = `Object Code`.Lines([])
            return
        }
        let text = file.sections[index]
        let functions = Self.functions(of: file, section: index + 1, text: text)
        self.functions = functions
        self.sites = Self.sites(of: file, text: text, functions: functions)
        self.references = Self.references(of: file, text: text, functions: functions)
        func dwarf(_ name: String) -> [UInt8] { file.section(name, in: "__DWARF").map { Array(file.contents(of: $0)) } ?? [] }
        do {
            self.lines = `Object Code`.Lines(
                try DWARF.Line.Program.all(
                    in: dwarf("__debug_line"),
                    lineStrings: dwarf("__debug_line_str"),
                    strings: dwarf("__debug_str")
                )
            )
        } catch {
            throw .dwarf(path: object, error)
        }
    }

    func function(at address: UInt64) -> Int? {
        Self.function(in: functions, at: address)
    }

    private static func function(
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
        let byAddress = Dictionary(grouping: defined, by: \.value)
        let starts = byAddress.keys.sorted()
        let textEnd = text.address &+ text.size
        return starts.indices.map { position in
            let start = starts[position]
            let names = byAddress[start] ?? []
            let chosen =
                names.first(where: \.isExternal)
                ?? names.first(where: { !$0.name.hasPrefix("l") && !$0.name.hasPrefix("L") })
                ?? names[0]
            let end = position + 1 < starts.count ? starts[position + 1] : textEnd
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
            let target: Site =
                relocation.isExternal
                ? .symbol(Int(relocation.symbol))
                : .address(destination(of: Int(relocation.address)))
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
