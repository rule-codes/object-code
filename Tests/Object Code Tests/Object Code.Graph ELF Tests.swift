import DWARF
import Object_Code
import Testing

enum `Object Code.Graph ELF Tests` {}

extension `Object Code.Graph ELF Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
        @Suite struct `Edge Case` {}
    }
}

extension `Object Code.Graph ELF Tests` {
    static func le(_ value: UInt64, _ width: Int) -> [UInt8] {
        (0..<width).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    struct Section {
        let name: String
        var type: UInt64 = 1
        var flags: UInt64 = 0
        var bytes: [UInt8] = []
        var size: Int?
        var relocations: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)] = []
    }

    struct Symbol {
        let name: String
        let info: UInt8
        let section: UInt64
        var value: UInt64 = 0
        var size: UInt64 = 0
    }

    static func object(machine: UInt64 = 62, sections: [Section], symbols: [Symbol]) -> [UInt8] {
        let symtab = UInt64(sections.count + sections.count { !$0.relocations.isEmpty } + 1)
        var names: [UInt8] = [0]
        var strings: [UInt8] = [0]
        var body: [UInt8] = []
        var headers = [UInt8](repeating: 0, count: 64)
        func add(_ name: String, type: UInt64, flags: UInt64 = 0, bytes: [UInt8], size: Int? = nil, link: UInt64 = 0, info: UInt64 = 0, entry: UInt64 = 0) {
            headers += le(UInt64(names.count), 4) + le(type, 4) + le(flags, 8) + le(0, 8) + le(UInt64(64 + body.count), 8)
            headers += le(UInt64(size ?? bytes.count), 8) + le(link, 4) + le(info, 4) + le(1, 8) + le(entry, 8)
            names += Array(name.utf8) + [0]
            body += bytes
        }
        for section in sections {
            add(section.name, type: section.type, flags: section.flags, bytes: section.bytes, size: section.size)
        }
        for (index, section) in sections.enumerated() where !section.relocations.isEmpty {
            let entries = section.relocations.flatMap { relocation in
                le(UInt64(bitPattern: Int64(relocation.offset)), 8) + le(relocation.symbol << 32 | relocation.type, 8) + le(UInt64(bitPattern: relocation.addend), 8)
            }
            add(".rela" + section.name, type: 4, bytes: entries, link: symtab, info: UInt64(index + 1), entry: 24)
        }
        var table = [UInt8](repeating: 0, count: 24)
        for symbol in symbols {
            table += le(UInt64(strings.count), 4) + [symbol.info, 0] + le(symbol.section, 2) + le(symbol.value, 8) + le(symbol.size, 8)
            strings += Array(symbol.name.utf8) + [0]
        }
        add(".symtab", type: 2, bytes: table, link: symtab + 1, info: 1, entry: 24)
        add(".strtab", type: 3, bytes: strings)
        add(".shstrtab", type: 3, bytes: names + Array(".shstrtab".utf8) + [0])
        var bytes: [UInt8] = [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0] + [UInt8](repeating: 0, count: 8)
        bytes += le(1, 2) + le(machine, 2) + le(1, 4) + le(0, 8) + le(0, 8) + le(UInt64(64 + body.count), 8)
        bytes += le(0, 4) + le(64, 2) + le(0, 2) + le(0, 2) + le(64, 2) + le(symtab + 3, 2) + le(symtab + 2, 2)
        return bytes + body + headers
    }

    static func object(machine: UInt64 = 62) -> [UInt8] {
        let arm = machine == 183
        let code: [UInt8] =
            arm
            ? [0, 0, 0, 0x94, 8, 0, 0, 0x90, 0, 0, 0x3F, 0xD6, 0xC0, 0x03, 0x5F, 0xD6]
            : [0xE8, 0, 0, 0, 0, 0x48, 0x8B, 0x05, 0, 0, 0, 0, 0xFF, 0xD0, 0xC3]
        return object(
            machine: machine,
            sections: [
                .init(
                    name: ".text.f",
                    flags: 6,
                    bytes: code,
                    relocations: arm ? [(0, 2, 283, 0), (4, 3, 275, 0)] : [(1, 2, 4, -4), (8, 3, 2, -4)]
                ),
                .init(name: ".bss", type: 8, flags: 3, size: 8),
            ],
            symbols: [
                .init(name: "f", info: 0x12, section: 1, size: UInt64(code.count)),
                .init(name: "swift_once", info: 0x10, section: 0),
                .init(name: "$s4Test7counterSivp", info: 0x11, section: 2, size: 8),
            ]
        )
    }
}

extension `Object Code.Graph ELF Tests`.Test.Unit {
    @Test
    func `an x86-64 object gives its calls, indirect calls and references to data`() throws {
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: `Object Code.Graph ELF Tests`.object())])
        #expect(graph.functions.map(\.name) == ["f"])
        let function = try #require(graph.functions.first)
        #expect(function.calls.map(\.target) == [.external("swift_once"), .indirect])
        #expect(function.references.map(\.symbol) == ["$s4Test7counterSivp"])
        let sources = `Object Code`.Hidden.verdicts(of: graph).map { verdict -> Set<`Object Code`.Hidden.Source> in
            if case .hidden(let sources, _, _) = verdict { sources } else { [] }
        }
        #expect(sources == [[.global]])
    }
}

extension `Object Code.Graph ELF Tests`.Test.Unit {
    @Test
    func `an arm64 object gives its calls, indirect calls and references to data`() throws {
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: `Object Code.Graph ELF Tests`.object(machine: 183))])
        #expect(graph.functions.map(\.name) == ["f"])
        let function = try #require(graph.functions.first)
        #expect(function.calls.map(\.target) == [.external("swift_once"), .indirect])
        #expect(function.references.map(\.symbol) == ["$s4Test7counterSivp"])
    }
}

extension `Object Code.Graph ELF Tests`.Test.Unit {
    @Test(
        arguments: [
            (62, [0xEB, 0x01, 0x90, 0xE9, 4, 0, 0, 0, 0xEB, 2, 0x90, 0x90, 0xC3]),
            (183, [1, 0, 0, 0x14, 2, 0, 0, 0x14, 0x1F, 0x20, 0x03, 0xD5, 0xC0, 0x03, 0x5F, 0xD6]),
        ] as [(UInt64, [UInt8])]
    )
    func `a jump into another function of the section is a call, and one within the function is not`(machine: UInt64, code: [UInt8]) throws {
        let last: UInt64 = machine == 62 ? 1 : 4
        let start = UInt64(code.count) - last
        let bytes = `Object Code.Graph ELF Tests`.object(
            machine: machine,
            sections: [.init(name: ".text", flags: 6, bytes: code)],
            symbols: [
                .init(name: "f", info: 0x12, section: 1, size: start),
                .init(name: "g", info: 0x02, section: 1, value: start, size: last),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map(\.name) == ["f", "g"])
        let targets = try #require(graph.functions.first).calls.map(\.target)
        #expect(targets == Array(repeating: .function(1), count: machine == 62 ? 2 : 1))
    }
}

extension `Object Code.Graph ELF Tests`.Test.Unit {
    @Test
    func `an x86-64 call finds its function by displacement, by symbol and by section`() throws {
        let bytes = `Object Code.Graph ELF Tests`.object(
            sections: [
                .init(
                    name: ".text",
                    flags: 6,
                    bytes: [0xE8, 11, 0, 0, 0, 0xE8, 0, 0, 0, 0, 0xE8, 0, 0, 0, 0, 0xC3, 0xC3],
                    relocations: [(6, 3, 4, -4), (11, 4, 2, 12)]
                )
            ],
            symbols: [
                .init(name: "alias", info: 0x02, section: 1, size: 16),
                .init(name: "f", info: 0x12, section: 1, size: 16),
                .init(name: "g", info: 0x02, section: 1, value: 16, size: 1),
                .init(name: "", info: 0x03, section: 1),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map(\.name) == ["f", "g"])
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[.function(1), .function(1), .function(1)], []])
    }

    @Test
    func `a reference through a section names the data at its offset, unless the data is constant`() throws {
        let bytes = `Object Code.Graph ELF Tests`.object(
            sections: [
                .init(
                    name: ".text",
                    flags: 6,
                    bytes: [0x48, 0x8B, 0x05, 0, 0, 0, 0, 0x48, 0x8B, 0x04, 0x25, 0, 0, 0, 0, 0x48, 0x8B, 0x05, 0, 0, 0, 0, 0xC3],
                    relocations: [(3, 4, 2, 4), (11, 4, 11, 0), (18, 5, 2, -4)]
                ),
                .init(name: ".data", flags: 3, bytes: [UInt8](repeating: 0, count: 16)),
                .init(name: ".data.rel.ro", flags: 3, bytes: [UInt8](repeating: 0, count: 8)),
            ],
            symbols: [
                .init(name: "f", info: 0x12, section: 1, size: 23),
                .init(name: "low", info: 0x11, section: 2, size: 8),
                .init(name: "high", info: 0x11, section: 2, value: 8, size: 8),
                .init(name: "", info: 0x03, section: 2),
                .init(name: "", info: 0x03, section: 3),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map { $0.references.map(\.symbol) } == [["high", "low"]])
    }

    @Test
    func `the line table's relocations place its lines at the function`() throws {
        let lines = `Object Code.Graph Tests`.lines
        let bytes = `Object Code.Graph ELF Tests`.object(
            sections: [
                .init(name: ".text", flags: 6, bytes: [0xE8, 0, 0, 0, 0, 0xC3], relocations: [(1, 2, 4, -4)]),
                .init(
                    name: ".debug_line",
                    bytes: lines,
                    relocations: [(lines.count - 21, 3, 1, 0), (0, 4, 10, Int64(lines.count - 4))]
                ),
            ],
            symbols: [
                .init(name: "f", info: 0x12, section: 1, size: 6),
                .init(name: "swift_once", info: 0x10, section: 0),
                .init(name: "", info: 0x03, section: 1),
                .init(name: "", info: 0x03, section: 2),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map { $0.calls.map(\.line) } == [[.init(file: "src/a.swift", line: 10, column: 0)]])
    }
}

extension `Object Code.Graph ELF Tests`.Test.`Edge Case` {
    @Test
    func `an ELF object of another machine is refused`() {
        #expect(throws: `Object Code`.Error.machine(path: "f.o", 40)) {
            try `Object Code`.Graph(reading: [(label: "f.o", bytes: `Object Code.Graph ELF Tests`.object(machine: 40))])
        }
    }
}
