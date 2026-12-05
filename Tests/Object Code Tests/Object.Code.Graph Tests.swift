import Object_Code
import Testing

enum `Object.Code.Graph Tests` {}

extension `Object.Code.Graph Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
        @Suite struct `Edge Case` {}
    }
}

extension `Object.Code.Graph Tests` {
    struct Symbol {
        let name: String
        let isExternal: Bool
        /// 1 for `__text`, 0 for undefined.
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

    /// An arm64 object file: `__text` of `code`, its `ARM64_RELOC_BRANCH26` relocations as (offset, symbol index),
    /// the symbols, and `__debug_line` when `lines` is given.
    static func object(code: [UInt32], branches: [(offset: UInt32, symbol: UInt32)], symbols: [Symbol], lines: [UInt8] = []) -> [UInt8] {
        let sections = lines.isEmpty ? 1 : 2
        let commands = 72 + 80 * sections + 24
        let text = 32 + commands
        let textBytes = code.flatMap { le(UInt64($0), 4) }
        let debug = text + textBytes.count
        let relocations = debug + lines.count
        let table = relocations + 8 * branches.count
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
        bytes += le(UInt64(relocations), 4) + le(UInt64(branches.count), 4) + le(0x8000_0400, 4) + le(0, 12)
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

    /// A version 4 line program over `__text`: line 10 at 0, line 0 at 4, and the end of the sequence at 12.
    static var lines: [UInt8] {
        let tables = Array("src".utf8) + [0, 0] + Array("a.swift".utf8) + [0, 1, 0, 0, 0]
        let header: [UInt8] = [4, 1, 1, 0xFB, 14, 13, 0, 1, 1, 1, 1, 0, 0, 0, 1, 0, 0, 1] + tables
        let program: [UInt8] = [0, 9, 2] + le(0, 8) + [3, 9, 1] + [2, 1, 3, 0x76, 1] + [2, 2, 0, 1, 1]
        let body = le(4, 2) + le(UInt64(header.count), 4) + header + program
        return le(UInt64(body.count), 4) + body
    }

    /// `_f` calls `_g` and `_malloc`; `_g` calls through a register; `_h` calls `_g`; `_k` returns; `_l` calls `_k`.
    static var graph: Object.Code.Graph {
        get throws(Object.Code.Error) {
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
            return try Object.Code.Graph(reading: [("first.o", first), ("second.o", second)])
        }
    }
}

extension `Object.Code.Graph Tests`.Test.Unit {
    @Test
    func `functions are read from both objects and calls resolve across them`() throws {
        let graph = try `Object.Code.Graph Tests`.graph
        #expect(graph.functions.map(\.name) == ["_f", "_h", "_private", "_g", "_k", "_l"])
        #expect(graph.functions.map(\.object) == ["first.o", "first.o", "first.o", "second.o", "second.o", "second.o"])
        #expect(graph.functions[0].calls.map(\.target) == [.function(3), .external("_malloc")])
        #expect(graph.functions[1].calls.map(\.target) == [.function(3)])
        #expect(graph.functions[3].calls.map(\.target) == [.indirect])
        #expect(graph.functions[5].calls.map(\.target) == [.function(4)])
    }

    @Test
    func `a call takes its line, or the line before it when the compiler gave it none`() throws {
        let graph = try `Object.Code.Graph Tests`.graph
        let line = Object.Code.Line(file: "src/a.swift", line: 10, column: 0)
        #expect(graph.functions[0].calls.map(\.line) == [line, line])
        #expect(graph.functions[3].calls.map(\.line) == [nil])
    }

    @Test
    func `the verdicts follow the calls`() throws {
        let graph = try `Object.Code.Graph Tests`.graph
        let verdicts = Object.Code.Allocation.verdicts(of: graph)
        #expect(verdicts[0] == .allocates([graph.functions[0].calls[1]]))
        #expect(verdicts[1] == .unknown)
        #expect(verdicts[2] == .clean)
        #expect(verdicts[3] == .unknown)
        #expect(verdicts[4] == .clean)
        #expect(verdicts[5] == .clean)
    }
}

extension `Object.Code.Graph Tests`.Test.`Edge Case` {
    @Test
    func `a local symbol resolves within its own object only`() throws {
        let caller = `Object.Code.Graph Tests`.object(
            code: [`Object.Code.Graph Tests`.bl, `Object.Code.Graph Tests`.ret, `Object.Code.Graph Tests`.ret],
            branches: [(0, 1)],
            symbols: [
                .init(name: "_a", isExternal: true, section: 1, value: 0),
                .init(name: "_helper", isExternal: false, section: 1, value: 8),
            ]
        )
        let other = `Object.Code.Graph Tests`.object(
            code: [`Object.Code.Graph Tests`.blr, `Object.Code.Graph Tests`.ret],
            branches: [],
            symbols: [.init(name: "_helper", isExternal: false, section: 1, value: 0)]
        )
        let graph = try Object.Code.Graph(reading: [("other.o", other), ("caller.o", caller)])
        #expect(graph.functions[1].calls.map(\.target) == [.function(2)])
        #expect(Object.Code.Allocation.verdicts(of: graph)[1] == .clean)
    }

    @Test
    func `a file that is not Mach-O is refused with its path`() {
        let result = Result { () throws(Object.Code.Error) in
            try Object.Code.Graph(reading: [("x.o", [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0])])
        }
        guard case .failure(.machO(let path, _)) = result else {
            Issue.record("expected a Mach-O error")
            return
        }
        #expect(path == "x.o")
    }
}
