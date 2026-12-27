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
}
