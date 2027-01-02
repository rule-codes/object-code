import DWARF
import Object_Code
import Testing

enum `Object Code.Graph Tests` {}

extension `Object Code.Graph Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
        @Suite struct `Edge Case` {}
    }
}

extension `Object Code.Graph Tests` {
    struct Symbol {
        let name: String
        let isExternal: Bool
        let section: UInt8
        let value: UInt64
    }

    static func le(_ value: UInt64, _ width: Int) -> [UInt8] {
        (0..<width).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    static func name(_ text: String) -> [UInt8] {
        let utf8 = Array(text.utf8)
        return utf8 + [UInt8](repeating: 0, count: 16 - utf8.count)
    }

    static func object(
        code: [UInt32],
        branches: [(offset: UInt32, symbol: UInt32)],
        pages: [(offset: UInt32, symbol: UInt32)] = [],
        symbols: [Symbol],
        lines: [UInt8] = []
    ) -> [UInt8] {
        let sections = lines.isEmpty ? 1 : 2
        let commands = 72 + 80 * sections + 24
        let text = 32 + commands
        let textBytes = code.flatMap { le(UInt64($0), 4) }
        let debug = text + textBytes.count
        let relocations = debug + lines.count
        let table = relocations + 8 * (branches.count + pages.count)
        let strings = table + 16 * symbols.count
        var names: [UInt8] = [0]
        var offsets: [UInt32] = []
        for symbol in symbols {
            offsets.append(UInt32(names.count))
            names += Array(symbol.name.utf8) + [0]
        }
        var bytes: [UInt8] = []
        bytes += le(0xFEED_FACF, 4) + le(0x0100_000C, 4) + le(0, 4) + le(1, 4) + le(2, 4) + le(UInt64(commands), 4) + le(0, 8)
        bytes += le(0x19, 4) + le(UInt64(72 + 80 * sections), 4) + name("") + le(0, 8)
        bytes += le(UInt64(textBytes.count + lines.count), 8) + le(UInt64(text), 8) + le(UInt64(textBytes.count + lines.count), 8)
        bytes += le(7, 4) + le(7, 4) + le(UInt64(sections), 4) + le(0, 4)
        bytes += name("__text") + name("__TEXT") + le(0, 8) + le(UInt64(textBytes.count), 8) + le(UInt64(text), 4) + le(2, 4)
        bytes += le(UInt64(relocations), 4) + le(UInt64(branches.count + pages.count), 4) + le(0x8000_0400, 4) + le(0, 12)
        if !lines.isEmpty {
            bytes += name("__debug_line") + name("__DWARF") + le(0, 8) + le(UInt64(lines.count), 8) + le(UInt64(debug), 4)
            bytes += le(0, 4) + le(0, 4) + le(0, 4) + le(0x0200_0000, 4) + le(0, 12)
        }
        bytes += le(0x2, 4) + le(24, 4) + le(UInt64(table), 4) + le(UInt64(symbols.count), 4) + le(UInt64(strings), 4)
        bytes += le(UInt64(names.count), 4)
        bytes += textBytes + lines
        for branch in branches {
            bytes += le(UInt64(branch.offset), 4) + le(UInt64(branch.symbol | 1 << 24 | 2 << 25 | 1 << 27 | 2 << 28), 4)
        }
        for page in pages {
            bytes += le(UInt64(page.offset), 4) + le(UInt64(page.symbol | 1 << 24 | 2 << 25 | 1 << 27 | 3 << 28), 4)
        }
        for (symbol, offset) in zip(symbols, offsets) {
            let type: UInt8 = (symbol.section == 0 ? 0 : 0x0E) | (symbol.isExternal ? 1 : 0)
            bytes += le(UInt64(offset), 4) + [type, symbol.section] + le(0, 2) + le(symbol.value, 8)
        }
        return bytes + names
    }

    static let bl: UInt32 = 0x9400_0000
    static let ret: UInt32 = 0xD65F_03C0
    static let blr: UInt32 = 0xD63F_0100
    static let blraaz: UInt32 = 0xD63F_091F

    static var lines: [UInt8] {
        let tables = Array("src".utf8) + [0, 0] + Array("a.swift".utf8) + [0, 1, 0, 0, 0]
        let header: [UInt8] = [4, 1, 1, 0xFB, 14, 13, 0, 1, 1, 1, 1, 0, 0, 0, 1, 0, 0, 1] + tables
        let program: [UInt8] = [0, 9, 2] + le(0, 8) + [3, 9, 1] + [2, 1, 3, 0x76, 1] + [2, 2, 0, 1, 1]
        let body = le(4, 2) + le(UInt64(header.count), 4) + header + program
        return le(UInt64(body.count), 4) + body
    }

    static var graph: `Object Code`.Graph {
        get throws(`Object Code`.Error) {
            let first = object(
                code: [bl, bl, ret, bl, ret],
                branches: [(0, 4), (4, 5), (12, 4)],
                symbols: [
                    Symbol(name: "_f", isExternal: true, section: 1, value: 0),
                    Symbol(name: "_h", isExternal: true, section: 1, value: 12),
                    Symbol(name: "ltmp0", isExternal: false, section: 1, value: 0),
                    Symbol(name: "_private", isExternal: false, section: 1, value: 16),
                    Symbol(name: "_g", isExternal: true, section: 0, value: 0),
                    Symbol(name: "_malloc", isExternal: true, section: 0, value: 0),
                ],
                lines: lines
            )
            let second = object(
                code: [blraaz, ret, ret, bl, ret],
                branches: [(12, 1)],
                symbols: [
                    Symbol(name: "_g", isExternal: true, section: 1, value: 0),
                    Symbol(name: "_k", isExternal: true, section: 1, value: 8),
                    Symbol(name: "_l", isExternal: true, section: 1, value: 12),
                ]
            )
            return try `Object Code`.Graph(reading: [("first.o", first), ("second.o", second)])
        }
    }
}

extension `Object Code.Graph Tests`.Test.Unit {
    @Test
    func `functions are read from both objects and calls resolve across them`() throws {
        let graph = try `Object Code.Graph Tests`.graph
        #expect(graph.functions.map(\.name) == ["_f", "_h", "_private", "_g", "_k", "_l"])
        #expect(graph.functions.map(\.object) == ["first.o", "first.o", "first.o", "second.o", "second.o", "second.o"])
        #expect(graph.functions[0].calls.map(\.target) == [.function(3), .external("_malloc")])
        #expect(graph.functions[1].calls.map(\.target) == [.function(3)])
        #expect(graph.functions[3].calls.map(\.target) == [.indirect])
        #expect(graph.functions[5].calls.map(\.target) == [.function(4)])
    }

    @Test
    func `references to data are given in the order of their addresses`() throws {
        let adrp: UInt32 = 0x9000_0008
        let bytes = `Object Code.Graph Tests`.object(
            code: [adrp, adrp, `Object Code.Graph Tests`.ret],
            branches: [],
            pages: [(4, 2), (0, 1)],
            symbols: [
                .init(name: "_f", isExternal: true, section: 1, value: 0),
                .init(name: "_first", isExternal: true, section: 0, value: 0),
                .init(name: "_second", isExternal: true, section: 0, value: 0),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map { $0.references.map(\.symbol) } == [["_first", "_second"]])
    }

    @Test
    func `a call to an address in no function is indirect`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.bl | 0x100, `Object Code.Graph Tests`.ret],
            branches: [],
            symbols: [.init(name: "_f", isExternal: true, section: 1, value: 0)]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map { $0.calls.map(\.target) } == [[.indirect]])
    }

    @Test
    func `a function with only an assembler label takes that name`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.ret],
            branches: [],
            symbols: [.init(name: "ltmp0", isExternal: false, section: 1, value: 0)]
        )
        let graph = try `Object Code`.Graph(reading: [(label: "f.o", bytes: bytes)])
        #expect(graph.functions.map(\.name) == ["ltmp0"])
    }

    @Test
    func `a call takes its line, or the line before it when the compiler gave it none`() throws {
        let graph = try `Object Code.Graph Tests`.graph
        let line = `Object Code`.Line(file: "src/a.swift", line: 10, column: 0)
        #expect(graph.functions[0].calls.map(\.line) == [line, line])
        #expect(graph.functions[3].calls.map(\.line) == [nil])
    }

    @Test
    func `the verdicts follow the calls`() throws {
        let graph = try `Object Code.Graph Tests`.graph
        let verdicts = `Object Code`.Allocation.verdicts(of: graph)
        #expect(verdicts[0] == .allocates([graph.functions[0].calls[1]]))
        #expect(verdicts[1] == .unknown)
        #expect(verdicts[2] == .clean)
        #expect(verdicts[3] == .unknown)
        #expect(verdicts[4] == .clean)
        #expect(verdicts[5] == .clean)
    }
}

extension `Object Code.Graph Tests`.Test.`Edge Case` {
    @Test
    func `a local symbol resolves within its own object only`() throws {
        let caller = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret, `Object Code.Graph Tests`.ret],
            branches: [(0, 1)],
            symbols: [
                .init(name: "_a", isExternal: true, section: 1, value: 0),
                .init(name: "_helper", isExternal: false, section: 1, value: 8),
            ]
        )
        let other = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.blr, `Object Code.Graph Tests`.ret],
            branches: [],
            symbols: [.init(name: "_helper", isExternal: false, section: 1, value: 0)]
        )
        let graph = try `Object Code`.Graph(reading: [("other.o", other), ("caller.o", caller)])
        #expect(graph.functions[1].calls.map(\.target) == [.function(2)])
        #expect(`Object Code`.Allocation.verdicts(of: graph)[1] == .clean)
    }

    @Test
    func `a file that is neither ELF nor Mach-O is refused with its path`() {
        let result = Result { () throws(`Object Code`.Error) in
            try `Object Code`.Graph(reading: [("x.o", [0x4D, 0x5A, 0x90, 0x00, 3, 0, 0, 0])])
        }
        guard case .failure(.machO(let path, _)) = result else {
            Issue.record("expected a Mach-O error")
            return
        }
        #expect(path == "x.o")
    }
}

extension `Object Code.Graph Tests`.Test.Unit {
    @Test
    func `of several symbols at one address a function takes an external one, else one that is not an assembler label`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.ret, `Object Code.Graph Tests`.ret],
            branches: [],
            symbols: [
                .init(name: "ltmp0", isExternal: false, section: 1, value: 0),
                .init(name: "_local", isExternal: false, section: 1, value: 0),
                .init(name: "Ltmp1", isExternal: false, section: 1, value: 4),
                .init(name: "_exported", isExternal: true, section: 1, value: 4),
                .init(name: "_inner", isExternal: false, section: 1, value: 4),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions.map(\.name) == ["_local", "_exported"])
        #expect(graph.functions.map(\.isExternal) == [false, true])
    }

    @Test
    func `a call is a branch relocation, a bl resolved without one, or a branch through a register`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [0x9400_0002, 0xD61F_0100, 0xD61F_081F, `Object Code.Graph Tests`.ret],
            branches: [],
            symbols: [
                .init(name: "_a", isExternal: true, section: 1, value: 0),
                .init(name: "_b", isExternal: true, section: 1, value: 8),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions[0].calls.map(\.target) == [.function(1), .indirect])
        #expect(graph.functions[1].calls.map(\.target) == [.indirect])
        #expect(`Object Code`.Allocation.verdicts(of: graph) == [.unknown, .unknown])
    }

    @Test
    func `a call to an exported symbol resolves to the first object in the input that defines it`() throws {
        func definer() -> [UInt8] {
            `Object Code.Graph Tests`.object(
                code: [`Object Code.Graph Tests`.ret],
                branches: [],
                symbols: [.init(name: "_shared", isExternal: true, section: 1, value: 0)]
            )
        }
        let caller = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret],
            branches: [(0, 1)],
            symbols: [
                .init(name: "_caller", isExternal: true, section: 1, value: 0),
                .init(name: "_shared", isExternal: true, section: 0, value: 0),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("caller.o", caller), ("first.o", definer()), ("second.o", definer())])
        #expect(graph.functions[0].calls.map(\.target) == [.function(1)])
        #expect(graph.functions[1].object == "first.o")
    }

    @Test
    func `a function allocates when a call reaches an allocating callee, is unknown when a call reaches the unknown, and is otherwise clean`() {
        func call(_ target: `Object Code`.Call.Target, at address: UInt64) -> `Object Code`.Call {
            `Object Code`.Call(target: target, address: address, line: nil)
        }
        let allocation = call(.external("_malloc"), at: 1)
        let toAllocator = call(.function(0), at: 2)
        let opaque = call(.indirect, at: 3)
        let graph = `Object Code`.Graph(functions: [
            `Object Code`.Function(name: "allocator", object: "a.o", isExternal: false, calls: [allocation]),
            `Object Code`.Function(name: "caller", object: "a.o", isExternal: false, calls: [opaque, toAllocator]),
            `Object Code`.Function(name: "opaque", object: "a.o", isExternal: false, calls: [opaque]),
            `Object Code`.Function(name: "reaching", object: "a.o", isExternal: false, calls: [call(.function(2), at: 4)]),
            `Object Code`.Function(name: "plain", object: "a.o", isExternal: false, calls: [call(.external("_memcpy"), at: 5)]),
        ])
        #expect(
            `Object Code`.Allocation.verdicts(of: graph) == [
                .allocates([allocation]), .allocates([toAllocator]), .unknown, .unknown, .clean,
            ]
        )
    }
}

extension `Object Code.Graph Tests`.Test.`Edge Case` {
    @Test
    func `a line table that cannot be read is refused with its path`() {
        let bytes = `Object Code.Graph Tests`.object(
            code: [`Object Code.Graph Tests`.ret],
            branches: [],
            symbols: [.init(name: "_a", isExternal: true, section: 1, value: 0)],
            lines: `Object Code.Graph Tests`.le(64, 4) + `Object Code.Graph Tests`.le(4, 2)
        )
        let result = Result { () throws(`Object Code`.Error) in
            try `Object Code`.Graph(reading: [("broken.o", bytes)])
        }
        guard case .failure(.dwarf(let path, _)) = result else {
            Issue.record("expected a DWARF error")
            return
        }
        #expect(path == "broken.o")
    }
}

extension `Object Code.Graph Tests`.Test.`Edge Case` {
    @Test
    func `a truncated ELF file is refused with its path`() {
        let result = Result { () throws(`Object Code`.Error) in
            try `Object Code`.Graph(reading: [("x.o", [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0])])
        }
        guard case .failure(.elf(let path, _)) = result else {
            Issue.record("expected an ELF error")
            return
        }
        #expect(path == "x.o")
    }
}

extension `Object Code.Graph Tests`.Test.Unit {
    @Test
    func `what is read after a suspension belongs to the async function and to its callers`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
            ],
            branches: [(0, 3), (8, 4), (16, 0)],
            symbols: [
                .init(name: "_$s1a4lateyyYaF", isExternal: true, section: 1, value: 0),
                .init(name: "_$s1a4lateyyYaFTY1_", isExternal: false, section: 1, value: 8),
                .init(name: "_$s1a6calleryyYaF", isExternal: true, section: 1, value: 16),
                .init(name: "_swift_task_switch", isExternal: true, section: 0, value: 0),
                .init(name: "_clock_gettime", isExternal: true, section: 0, value: 0),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions.map(\.name) == ["_$s1a4lateyyYaF", "_$s1a6calleryyYaF"])
        #expect(graph.functions[0].calls.map(\.target) == [.external("_swift_task_switch"), .external("_clock_gettime")])
        #expect(
            `Object Code`.Hidden.verdicts(of: graph) == [
                .hidden([.clock], calls: [graph.functions[0].calls[1]], references: []),
                .hidden([.clock], calls: graph.functions[1].calls, references: []),
            ]
        )
        #expect(`Object Code`.Hop.verdicts(of: graph).first == .switches([graph.functions[0].calls[0]]))
    }

    @Test
    func `a jump into an own continuation is no call, and a resumed coroutine belongs to its function`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
            ],
            branches: [(0, 1), (8, 2), (16, 3)],
            symbols: [
                .init(name: "_$s1a1SV1ySivM", isExternal: true, section: 1, value: 0),
                .init(name: "_$s1a1SV1ySivM.resume.0", isExternal: false, section: 1, value: 8),
                .init(name: "_$s1a1SV1ySivM.resume.0Tm", isExternal: false, section: 1, value: 16),
                .init(name: "_getenv", isExternal: true, section: 0, value: 0),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions.map(\.name) == ["_$s1a1SV1ySivM", "_$s1a1SV1ySivM.resume.0Tm"])
        #expect(graph.functions[0].calls.map(\.target) == [.function(1)])
        #expect(graph.functions[1].calls.map(\.target) == [.external("_getenv")])
    }

    @Test
    func `an async function pointer is a call where the function allocates a frame, and only there`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [
                `Object Code.Graph Tests`.bl, 0x9000_0000, `Object Code.Graph Tests`.ret,
                0x9000_0000, `Object Code.Graph Tests`.ret,
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
            ],
            branches: [(0, 3), (20, 4)],
            pages: [(4, 5), (12, 5)],
            symbols: [
                .init(name: "_$s1a6calleryyYaF", isExternal: true, section: 1, value: 0),
                .init(name: "_$s1a5makeryyF", isExternal: true, section: 1, value: 12),
                .init(name: "_$s1a5sleepyyYaF", isExternal: false, section: 1, value: 20),
                .init(name: "_swift_task_alloc", isExternal: true, section: 0, value: 0),
                .init(name: "_clock_gettime", isExternal: true, section: 0, value: 0),
                .init(name: "_$s1a5sleepyyYaFTu", isExternal: true, section: 0, value: 0),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions[0].calls.map(\.target) == [.external("_swift_task_alloc"), .function(2)])
        #expect(graph.functions[1].calls.isEmpty)
    }

    @Test(arguments: [
        "_$ss5ClockPsE5sleep3for9tolerancey8DurationQz_AGSgtYaKFs010ContinuousA0V_Tg5",
        "_$ss5ClockPsE5sleep3for9tolerancey8DurationQz_AGSgtYaKFs010SuspendingA0V_Tg5",
    ])
    func `a specialised sleep compiled into the package reads the clock`(name: String) {
        let graph = `Object Code`.Graph(functions: [`Object Code`.Function(name: name, object: "a.o", isExternal: false, calls: [])])
        #expect(`Object Code`.Hidden.verdicts(of: graph) == [.hidden([.clock], calls: [], references: [])])
    }

    @Test(
        arguments: [
            (62, [0x49, 0x8B, 0x46, 0x08, 0xFF, 0xE0], true),
            (62, [0x41, 0xFF, 0x66, 0x08], true),
            (62, [0x49, 0x8B, 0x0E, 0xFF, 0x61, 0x08], true),
            (62, [0x49, 0x8B, 0x46, 0x08, 0x50, 0xE8, 0, 0, 0, 0, 0x58, 0xFF, 0xE0], true),
            (62, [0x49, 0x8B, 0x45, 0x10, 0xFF, 0xE0], false),
            (62, [0x41, 0xFF, 0x66, 0x10], false),
            (62, [0x49, 0x8B, 0x46, 0x08, 0x85, 0xFF, 0x74, 0x04, 0x49, 0x8B, 0x45, 0x10, 0xFF, 0xE0], false),
            (183, [0xC1, 0x06, 0x40, 0xF9, 0x20, 0x00, 0x1F, 0xD6], true),
            (183, [0xC8, 0x02, 0x40, 0xF9, 0x01, 0x05, 0x40, 0xF9, 0x20, 0x00, 0x1F, 0xD6], true),
            (183, [0x81, 0x0A, 0x40, 0xF9, 0x20, 0x00, 0x1F, 0xD6], false),
            (183, [0xC1, 0x06, 0x40, 0xF9, 0xE2, 0x03, 0x01, 0xAA, 0x21, 0x40, 0x82, 0x9A, 0x20, 0x00, 0x1F, 0xD6], true),
            (183, [0xC1, 0x06, 0x40, 0xF9, 0x21, 0x40, 0x82, 0x9A, 0x20, 0x00, 0x1F, 0xD6], false),
        ] as [(UInt64, [UInt8], Bool)]
    )
    func `only a jump through the resume pointer of the own context returns`(machine: UInt64, code: [UInt8], returns: Bool) throws {
        let bytes = `Object Code.Graph ELF Tests`.object(
            machine: machine,
            sections: [.init(name: ".text.f", flags: 6, bytes: code)],
            symbols: [.init(name: "f", info: 0x12, section: 1, size: UInt64(code.count))]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions[0].calls.map(\.target).contains(.indirect) != returns)
    }

    @Test
    func `a started task counts for hidden reads and allocation, and switches no executor of its starter`() {
        let started = `Object Code`.Call(target: .function(1), address: 0, line: nil, isSpawned: true)
        let child = ["_clock_gettime", "_swift_task_switch", "_swift_allocObject"].map { symbol in
            `Object Code`.Call(target: .external(symbol), address: 0, line: nil)
        }
        let graph = `Object Code`.Graph(functions: [
            `Object Code`.Function(name: "starter", object: "a.o", isExternal: true, calls: [started]),
            `Object Code`.Function(name: "child", object: "a.o", isExternal: false, calls: child),
        ])
        #expect(`Object Code`.Hidden.verdicts(of: graph).first == .hidden([.clock], calls: [started], references: []))
        #expect(`Object Code`.Allocation.verdicts(of: graph).first == .allocates([started]))
        #expect(`Object Code`.Hop.verdicts(of: graph).first == .clean)
    }

    @Test
    func `a task started without a frame takes the function pointer it is given as its task`() throws {
        let bytes = `Object Code.Graph Tests`.object(
            code: [
                `Object Code.Graph Tests`.bl, 0x9000_0000, `Object Code.Graph Tests`.ret,
                `Object Code.Graph Tests`.bl, `Object Code.Graph Tests`.ret,
            ],
            branches: [(0, 2), (12, 3)],
            pages: [(4, 4)],
            symbols: [
                .init(name: "_$s1a7starteryyF", isExternal: true, section: 1, value: 0),
                .init(name: "_$s1a5childyyYaF", isExternal: false, section: 1, value: 12),
                .init(name: "_swift_task_create", isExternal: true, section: 0, value: 0),
                .init(name: "_clock_gettime", isExternal: true, section: 0, value: 0),
                .init(name: "_$s1a5childyyYaFTu", isExternal: true, section: 0, value: 0),
            ]
        )
        let graph = try `Object Code`.Graph(reading: [("a.o", bytes)])
        #expect(graph.functions[0].calls.map(\.isSpawned) == [false, true])
        #expect(graph.functions[0].calls.last?.target == .function(1))
    }
}
