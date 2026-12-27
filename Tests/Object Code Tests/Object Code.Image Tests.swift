import Object_Code
import Testing

@Suite
struct `Object Code.Image Tests` {
    static let mark: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 0] + Array("mark-word x0".utf8) + [0]

    static func le(_ value: UInt64, _ width: Int) -> [UInt8] { `Object Code.Graph ELF Tests`.le(value, width) }

    static func elf() -> [UInt8] {
        let marks = `Object Code.Graph ELF Tests`.Section(
            name: ".rule.secret",
            bytes: mark,
            relocations: [(0, 1, 257, 64), (0, 1, 257, 0)]
        )
        return `Object Code.Graph ELF Tests`.object(
            machine: 183,
            sections: [.init(name: ".text", flags: 6, bytes: [0xC0, 0x03, 0x5F, 0xD6]), marks, marks],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: 4)]
        )
    }

    static func machO() -> [UInt8] {
        let count = 3
        let commands = 72 + 80 * count + 24
        let code: [UInt8] = [0xC0, 0x03, 0x5F, 0xD6]
        let start = 32 + commands
        let marks = start + code.count
        let relocations = marks + mark.count * 2
        let symbols = relocations + 8 * 4
        let strings = symbols + 16
        func name(_ text: String) -> [UInt8] { Array(text.utf8) + [UInt8](repeating: 0, count: 16 - text.utf8.count) }
        func section(_ section: String, _ segment: String, size: Int, offset: Int, relocations: Int, count: Int) -> [UInt8] {
            name(section) + name(segment) + le(0, 8) + le(UInt64(size), 8) + le(UInt64(offset), 4) + le(0, 4)
                + le(UInt64(relocations), 4) + le(UInt64(count), 4) + le(0, 4) + le(0, 4) + le(0, 4) + le(0, 4)
        }
        var bytes = le(0xFEED_FACF, 4) + le(0x0100_000C, 4) + le(0, 4) + le(1, 4)
        bytes += le(2, 4) + le(UInt64(commands), 4) + le(0, 4) + le(0, 4)
        let held = strings - start
        bytes += le(0x19, 4) + le(UInt64(72 + 80 * count), 4) + name("") + le(0, 8) + le(UInt64(held), 8)
        bytes += le(UInt64(start), 8) + le(UInt64(held), 8) + le(7, 4) + le(7, 4) + le(UInt64(count), 4) + le(0, 4)
        bytes += section("__text", "__TEXT", size: code.count, offset: start, relocations: 0, count: 0)
        for index in 0..<2 {
            bytes += section(
                "__rule_secret",
                "__DWARF",
                size: mark.count,
                offset: marks + mark.count * index,
                relocations: relocations + 16 * index,
                count: 2
            )
        }
        bytes += le(2, 4) + le(24, 4) + le(UInt64(symbols), 4) + le(1, 4) + le(UInt64(strings), 4) + le(4, 4)
        bytes += code + mark + mark
        for _ in 0..<4 { bytes += le(0, 4) + le(1 | 3 << 25, 4) }
        bytes += le(1, 4) + [0x0F, 1] + le(0, 2) + le(0, 8)
        return bytes + [0] + Array("_f".utf8) + [0]
    }

    @Test
    func `the last relocation of an ELF mark places it, and the marks of two sections are kept`() throws {
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: Self.elf())])
        #expect(verdicts.map(\.function) == ["f"])
        #expect(verdicts.first?.marks.count == 2)
    }

    @Test
    func `the marks of two Mach-O sections are kept, each placed once`() throws {
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: Self.machO())])
        #expect(verdicts.map(\.function) == ["_f"])
        #expect(verdicts.first?.marks.count == 2)
    }

    typealias MachO = `Object Code.MachO Fixture`
    typealias ELF = `Object Code.Graph ELF Tests`

    static let ret: UInt32 = 0xD65F_03C0

    static func findings(
        _ code: UInt32...,
        relocations: [MachO.Relocation],
        data: MachO.Section? = nil,
        symbols: [MachO.Symbol]
    ) throws -> [`Object Code`.Secret.Finding.Kind] {
        let marks = MachO.Section(name: "__rule_secret", segment: "__DWARF", bytes: mark, relocations: [(0, 1, 0, false)])
        let text = MachO.Section(bytes: code.flatMap { MachO.words($0) }, relocations: relocations)
        let bytes = MachO.object([text, marks] + (data.map { [$0] } ?? []), symbols: symbols)
        return try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: bytes)]).flatMap { $0.findings.map(\.kind) }
    }

    static func findings(
        _ code: [UInt32],
        relocations: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)] = [],
        symbols: [ELF.Symbol] = [],
        others: [[UInt8]] = []
    ) throws -> [`Object Code`.Secret.Finding.Kind] {
        let bytes = ELF.object(
            machine: 183,
            sections: [
                .init(name: ".text", flags: 6, bytes: code.flatMap { MachO.words($0) }, relocations: relocations),
                .init(name: ".rule.secret", bytes: mark, relocations: [(0, 1, 257, 0)]),
            ],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: UInt64(code.count * 4))] + symbols
        )
        let objects = ([bytes] + others).map { (label: "f.o", bytes: $0) }
        return try `Object Code`.Secret.verdicts(reading: objects).flatMap { $0.findings.map(\.kind) }
    }

    @Test
    func `an ELF mark is placed only by a relocation of its own field to code the file defines`() throws {
        let bytes = ELF.object(
            machine: 183,
            sections: [
                .init(name: ".text", flags: 6, bytes: MachO.words(Self.ret), relocations: [(0, 9, 283, 0)]),
                .init(
                    name: ".rule.secret",
                    bytes: Self.mark + Self.mark + Self.mark,
                    relocations: [(0, 3, 257, 0), (Self.mark.count, 2, 257, 0), (-8, 1, 257, 0)]
                ),
            ],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: 4), .init(name: "g", info: 0x10, section: 0)]
        )
        #expect(try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: bytes)]).isEmpty)
    }

    @Test
    func `a Mach-O mark is placed only by a relocation of its own field to code the file defines`() throws {
        let marks = MachO.Section(
            name: "__rule_secret",
            segment: "__DWARF",
            bytes: Self.mark + Self.mark + Self.mark,
            relocations: [(0, 2, 0, true), (UInt32(Self.mark.count), 1, 0, true)]
        )
        let bytes = MachO.object([.init(bytes: MachO.words(Self.ret)), marks], symbols: [.init(name: "_f", section: 1), .init(name: "_g")])
        #expect(try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: bytes)]).isEmpty)
    }

    @Test
    func `a load through the global offset table gives the address of the symbol, and another load what the symbol holds`() throws {
        let code: [UInt32] = [0x9000_0002, 0xF940_0042, 0xF900_0040, 0x9000_0003, 0xF940_0064, 0xB500_0024, Self.ret, Self.ret]
        let global = ELF.Symbol(name: "g", info: 0x10, section: 0)
        let table = try Self.findings(code, relocations: [(0, 2, 311, 0), (4, 2, 312, 0), (12, 2, 275, 0)], symbols: [global])
        #expect(table == [.branch])
        let memory = try Self.findings(code, relocations: [(0, 2, 275, 0), (4, 2, 286, 0), (12, 2, 275, 0)], symbols: [global])
        #expect(memory == [])
    }

    @Test(arguments: [(UInt8(0x12), `Object Code`.Secret.Finding.Kind.branch), (0x02, .unknown(.call("g")))])
    func `a call is followed into another object only when that object exports the function`(info: UInt8, kind: `Object Code`.Secret.Finding.Kind) throws {
        let other = ELF.object(
            machine: 183,
            sections: [.init(name: ".text", flags: 6, bytes: MachO.words(0xB500_0020, Self.ret, Self.ret))],
            symbols: [.init(name: "g", info: info, section: 1, size: 12)]
        )
        let findings = try Self.findings(
            [0x9400_0000, Self.ret],
            relocations: [(0, 2, 283, 0)],
            symbols: [.init(name: "g", info: 0x10, section: 0)],
            others: [other]
        )
        #expect(findings == [kind])
    }

    @Test(arguments: [0x9400_0002, 0x9400_1000, 0x97FF_0000] as [UInt32])
    func `a call to an address in no section cannot be followed`(call: UInt32) throws {
        #expect(try Self.findings([call, Self.ret]) == [.unknown(.indirect)])
    }

    @Test
    func `a call to a function that starts where its section ends cannot be followed`() throws {
        let past = ELF.Symbol(name: "g", info: 0x02, section: 1, value: 8, size: 4)
        #expect(try Self.findings([0x9400_0002, Self.ret], symbols: [past]) == [.unknown(.indirect)])
    }

    @Test(arguments: [(UInt32(8), UInt32(0xF940_0464)), (0xFF_FFF8, 0xF85F_8064)])
    func `a Mach-O addend moves the next relocation, and only that one`(addend: UInt32, load: UInt32) throws {
        let findings = try Self.findings(
            0x9000_0002,
            0xF900_0040,
            0x9000_0003,
            load,
            0xB500_0024,
            Self.ret,
            Self.ret,
            relocations: [(0, addend, 10, false), (0, 1, 3, true), (8, 1, 3, true)],
            symbols: [.init(name: "_f", section: 1), .init(name: "_g")]
        )
        #expect(findings == [.branch])
    }

    @Test(
        arguments: [
            (MachO.Section(name: "__data", segment: "__DATA", address: 64, bytes: MachO.le(0, 8), relocations: [(0, 3, 0, true)]), .unknown(.call("_g"))),
            (MachO.Section(name: "__data", segment: "__DATA", address: 64, bytes: MachO.le(0, 4), relocations: [(0, 3, 0, true)]), .unknown(.call("_g"))),
            (MachO.Section(name: "__data", segment: "__DATA", address: 64, bytes: MachO.le(16, 8), relocations: [(0, 1, 0, false)]), .branch),
            (MachO.Section(name: "__data", segment: "__DATA", address: 64, bytes: MachO.le(0, 8), relocations: [(0, 4, 0, true)]), .unknown(.indirect)),
            (MachO.Section(name: "__data", segment: "__DATA", address: 64, bytes: MachO.le(0, 8), relocations: [(0, 3, 1, true)]), .unknown(.indirect)),
        ] as [(MachO.Section, `Object Code`.Secret.Finding.Kind)]
    )
    func `a call through a pointer in Mach-O data goes where its relocation points`(data: MachO.Section, kind: `Object Code`.Secret.Finding.Kind) throws {
        let findings = try Self.findings(
            0x9000_0002,
            0xF940_0048,
            0xD63F_0100,
            Self.ret,
            0xB500_0020,
            Self.ret,
            Self.ret,
            relocations: [(0, 2, 3, true)],
            data: data,
            symbols: [
                .init(name: "_f", section: 1), .init(name: "_h", section: 1, value: 16), .init(name: "_table", section: 3, value: 64), .init(name: "_g"),
            ]
        )
        #expect(findings == [kind])
    }
}
