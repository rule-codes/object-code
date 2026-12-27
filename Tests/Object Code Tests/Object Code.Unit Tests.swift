import DWARF
import Object_Code
import Testing

@Suite
struct `Object Code.Unit Tests` {
    typealias MachO = `Object Code.MachO Fixture`
    typealias ELF = `Object Code.Graph ELF Tests`

    static let bl: UInt32 = 0x9400_0000
    static let ret: UInt32 = 0xD65F_03C0
    static let adrp: UInt32 = 0x9000_0008

    static func targets(_ code: [UInt8], symbols: [ELF.Symbol]) throws -> [[`Object Code`.Call.Target]] {
        let bytes = ELF.object(sections: [.init(name: ".text", flags: 6, bytes: code)], symbols: symbols)
        return try `Object Code`.Graph(reading: [("f.o", bytes)]).functions.map { $0.calls.map(\.target) }
    }

    @Test
    func `a Mach-O object without code has no functions`() throws {
        #expect(try MachO.graph([.init(name: "__data", segment: "__DATA", bytes: [1])], symbols: [.init(name: "_d", section: 1)]).functions.isEmpty)
    }

    @Test
    func `a Mach-O branch counts only inside a function and to a symbol the file has`() throws {
        let code = MachO.words(Self.bl, Self.bl, Self.bl, Self.ret)
        let relocations: [MachO.Relocation] = [(0, 1, 2, true), (4, 2, 2, true), (8, 1, 2, true)]
        let graph = try MachO.graph([.init(bytes: code, relocations: relocations)], symbols: [.init(name: "_f", section: 1, value: 4), .init(name: "_g")])
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[.external("_g")]])
    }

    @Test
    func `a Mach-O branch without a symbol goes where its instruction points, when the file holds the instruction`() throws {
        let section = MachO.Section(
            bytes: MachO.words(Self.bl | 2, Self.ret, 0x97FF_FFFE),
            size: 1 << 20,
            relocations: [(0, 1, 2, false), (8, 1, 2, false), (1 << 19, 1, 2, false)]
        )
        let graph = try MachO.graph([section], symbols: [.init(name: "_f", section: 1), .init(name: "_g", section: 1, value: 8)])
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[.function(1)], [.function(0)]])
    }

    @Test
    func `Mach-O code before the first function, and the bytes after the last whole instruction, hold no calls`() throws {
        let graph = try MachO.graph(
            [.init(bytes: MachO.words(Self.bl | 1, Self.bl) + [0, 0, 0])],
            symbols: [.init(name: "_f", section: 1, value: 4)]
        )
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[.function(0)]])
    }

    @Test
    func `a Mach-O reference names data that can change, inside a function`() throws {
        let symbols: [MachO.Symbol] = [
            .init(name: "_f", section: 1, value: 4), .init(name: "_data", section: 2), .init(name: "_constant", section: 3), .init(name: "_outside"),
        ]
        let pages: [MachO.Relocation] = [
            (0, 1, 3, true), (4, 1, 3, true), (8, 2, 3, true), (12, 0, 3, true), (16, 3, 3, true), (20, 4, 3, true),
        ]
        let sections: [MachO.Section] = [
            .init(bytes: [UInt32](repeating: Self.adrp, count: 6).flatMap { MachO.words($0) }, relocations: pages),
            .init(name: "__data", segment: "__DATA", address: 64, bytes: [0]), .init(name: "__const", segment: "__DATA", address: 72, bytes: [0]),
        ]
        #expect(try MachO.graph(sections, symbols: symbols).functions.map { $0.references.map(\.symbol) } == [["_data", "_outside"]])
    }

    @Test
    func `an address one past the last function is in no function`() throws {
        #expect(try Self.targets([0xE8, 0, 0, 0, 0], symbols: [.init(name: "f", info: 0x12, section: 1, size: 5)]) == [[.indirect]])
    }

    @Test
    func `a function that calls itself has a call, and one that jumps within itself has none`() throws {
        let code: [UInt8] = [0xE8, 0xFB, 0xFF, 0xFF, 0xFF, 0xE9, 0, 0, 0, 0, 0xC3]
        #expect(try Self.targets(code, symbols: [.init(name: "f", info: 0x12, section: 1, size: 11)]) == [[.function(0)]])
    }

    @Test
    func `an ELF relocation against a symbol the file does not have gives no call and no reference`() throws {
        let bytes = ELF.object(
            sections: [
                .init(name: ".text", flags: 6, bytes: [0xE8, 0, 0, 0, 0, 0x48, 0x8B, 0x05, 0, 0, 0, 0, 0xC3], relocations: [(1, 2, 4, -4), (8, 2, 2, -4)]),
                .init(name: ".debug_line", relocations: [(0, 2, 1, 0)]),
            ],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: 13)]
        )
        let graph = try `Object Code`.Graph(reading: [("f.o", bytes)])
        #expect(graph.functions.map(\.calls) == [[]])
        #expect(graph.functions.map(\.references) == [[]])
    }

    @Test
    func `an ELF symbol of a section the file does not have, of data or of code that is not loaded is no function and no reference`() throws {
        let code: [UInt8] = [0x48, 0x8B, 0x05, 0, 0, 0, 0, 0xC3]
        let bytes = ELF.object(
            sections: [
                .init(name: ".text", flags: 6, bytes: code, relocations: [(3, 2, 2, -4)]), .init(name: ".data", flags: 3, bytes: [0]),
                .init(name: ".idle", flags: 4, bytes: [0xC3]),
            ],
            symbols: [
                .init(name: "f", info: 0x12, section: 1, size: 8), .init(name: "nowhere", info: 0x12, section: 8),
                .init(name: "data", info: 0x12, section: 2, size: 1), .init(name: "idle", info: 0x12, section: 3, size: 1),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("f.o", bytes)])
        #expect(graph.functions.map(\.name) == ["f"])
        #expect(graph.functions.map(\.references) == [[]])
    }

    @Test
    func `the bytes after the last whole arm64 instruction hold no calls`() throws {
        let bytes = ELF.object(
            machine: 183,
            sections: [.init(name: ".text", flags: 6, bytes: MachO.words(Self.bl) + [0, 0])],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: 6)]
        )
        #expect(try `Object Code`.Graph(reading: [("f.o", bytes)]).functions.map { $0.calls.map(\.target) } == [[.function(0)]])
    }

    @Test
    func `a relocation fills the last bytes of the line table, and one that does not fit changes nothing`() throws {
        let lines = `Object Code.Graph Tests`.lines
        func table(_ relocations: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)]) throws -> [UInt64?] {
            let bytes = ELF.object(
                sections: [
                    .init(name: ".text", flags: 6, bytes: [0xE8, 0, 0, 0, 0, 0xC3], relocations: [(1, 2, 4, -4)]),
                    .init(name: ".debug_line", bytes: lines.dropLast(4) + [0, 0, 0, 0], relocations: [(lines.count - 21, 3, 1, 0)] + relocations),
                ],
                symbols: [
                    .init(name: "f", info: 0x12, section: 1, size: 6), .init(name: "swift_once", info: 0x10, section: 0),
                    .init(name: "", info: 0x03, section: 1), .init(name: "", info: 0x03, section: 2),
                ]
            )
            return try `Object Code`.Graph(reading: [("f.o", bytes)]).functions.flatMap { $0.calls.map { $0.line?.line } }
        }
        let last = lines.count - 4
        let end: Int64 = 0x0101_0002
        #expect(try table([(last, 4, 10, end)]) == [10])
        #expect(try table([(last, 4, 10, end), (last + 1, 4, 10, -1), (last, 4, 0, -1), (lines.count, 4, 10, -1), (-8, 4, 10, -1)]) == [10])
        #expect(throws: `Object Code`.Error.dwarf(path: "f.o", .truncated)) { try table([]) }
    }

    @Test
    func `a function without a size ends with its section, and an external name outranks a later local one`() throws {
        let bytes = ELF.object(
            sections: [.init(name: ".text", flags: 6, bytes: [0xC3, 0x90, 0xE8, 0xFA, 0xFF, 0xFF, 0xFF])],
            symbols: [
                .init(name: "f", info: 0x12, section: 1, size: 1), .init(name: "alias", info: 0x02, section: 1, size: 1),
                .init(name: "g", info: 0x12, section: 1, value: 1),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("f.o", bytes)])
        #expect(graph.functions.map(\.name) == ["f", "g"])
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[], [.function(1)]])
    }

    @Test
    func `x86-64 code is read up to the first instruction that cannot be decoded`() throws {
        let call: [UInt8] = [0xE8, 0xFB, 0xFF, 0xFF, 0xFF]
        #expect(try Self.targets(call + [0x0F], symbols: [.init(name: "f", info: 0x12, section: 1, size: 6)]) == [[.function(0)]])
    }

    @Test
    func `a jump to an address in no function is no call`() throws {
        #expect(try Self.targets([0xE9, 0, 1, 0, 0, 0xEB, 0x70], symbols: [.init(name: "f", info: 0x12, section: 1, size: 7)]) == [[]])
    }

    @Test
    func `a call through the symbol of a section that is not loaded is no call`() throws {
        let bytes = ELF.object(
            sections: [
                .init(name: ".text", flags: 6, bytes: [0xE8, 0, 0, 0, 0, 0xC3], relocations: [(1, 2, 2, -4)]), .init(name: ".idle", flags: 4, bytes: [0xC3]),
            ],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: 6), .init(name: "", info: 0x03, section: 2)]
        )
        #expect(try `Object Code`.Graph(reading: [("f.o", bytes)]).functions.map(\.calls) == [[]])
    }

    @Test
    func `arm64 code before the first function holds no calls`() throws {
        let bytes = ELF.object(
            machine: 183,
            sections: [.init(name: ".text", flags: 6, bytes: MachO.words(Self.bl | 1, Self.bl))],
            symbols: [.init(name: "f", info: 0x12, section: 1, value: 4, size: 4)]
        )
        #expect(try `Object Code`.Graph(reading: [("f.o", bytes)]).functions.map { $0.calls.map(\.target) } == [[.function(0)]])
    }

    @Test
    func `a call of a local symbol stays in its object, also when another object exports the name`() throws {
        let caller = MachO.object(
            [.init(bytes: MachO.words(Self.bl, Self.ret, Self.ret), relocations: [(0, 1, 2, true)])],
            symbols: [.init(name: "_f", section: 1), .init(name: "_helper", section: 1, value: 8, isExternal: false)]
        )
        let other = MachO.object([.init(bytes: MachO.words(Self.ret))], symbols: [.init(name: "_helper", section: 1)])
        let graph = try `Object Code`.Graph(reading: [("other.o", other), ("caller.o", caller)])
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[], [.function(2)], []])
    }
}
