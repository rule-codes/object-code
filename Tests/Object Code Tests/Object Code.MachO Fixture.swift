import Object_Code
import Testing

enum `Object Code.MachO Fixture` {}

extension `Object Code.MachO Fixture` {
    typealias Relocation = (offset: UInt32, symbol: UInt32, type: UInt32, isExternal: Bool)

    struct Section {
        var name = "__text"
        var segment = "__TEXT"
        var address: UInt64 = 0
        var bytes: [UInt8] = []
        var size: Int?
        var relocations: [Relocation] = []
    }

    struct Symbol {
        let name: String
        var section: UInt8 = 0
        var value: UInt64 = 0
        var isExternal = true
    }

    static func le(_ value: UInt64, _ width: Int) -> [UInt8] { `Object Code.Graph ELF Tests`.le(value, width) }

    static func words(_ words: UInt32...) -> [UInt8] { words.flatMap { le(UInt64($0), 4) } }

    static func object(_ sections: [Section], symbols: [Symbol]) -> [UInt8] {
        func name(_ text: String) -> [UInt8] { Array(text.utf8) + [UInt8](repeating: 0, count: 16 - text.utf8.count) }
        let commands = 72 + 80 * sections.count + 24
        var headers: [UInt8] = []
        var body: [UInt8] = []
        for section in sections {
            headers += name(section.name) + name(section.segment) + le(section.address, 8)
            headers += le(UInt64(section.size ?? section.bytes.count), 8) + le(UInt64(32 + commands + body.count), 4) + le(0, 4)
            body += section.bytes
            headers += le(UInt64(32 + commands + body.count), 4) + le(UInt64(section.relocations.count), 4) + le(0, 8) + le(0, 8)
            for relocation in section.relocations {
                let packed = relocation.symbol | (relocation.isExternal ? 1 << 27 : 0) | relocation.type << 28
                body += le(UInt64(relocation.offset), 4) + le(UInt64(packed), 4)
            }
        }
        var table: [UInt8] = []
        var names: [UInt8] = [0]
        for symbol in symbols {
            let type: UInt8 = (symbol.section == 0 ? 0 : 0x0E) | (symbol.isExternal ? 1 : 0)
            table += le(UInt64(names.count), 4) + [type, symbol.section] + le(0, 2) + le(symbol.value, 8)
            names += Array(symbol.name.utf8) + [0]
        }
        let start = 32 + commands + body.count
        var bytes = le(0xFEED_FACF, 4) + le(0x0100_000C, 4) + le(0, 4) + le(1, 4) + le(2, 4) + le(UInt64(commands), 4) + le(0, 8)
        bytes += le(0x19, 4) + le(UInt64(72 + 80 * sections.count), 4) + name("") + [UInt8](repeating: 0, count: 32) + le(7, 4) + le(7, 4)
        bytes += le(UInt64(sections.count), 4) + le(0, 4) + headers
        bytes += le(2, 4) + le(24, 4) + le(UInt64(start), 4) + le(UInt64(symbols.count), 4)
        bytes += le(UInt64(start + table.count), 4) + le(UInt64(names.count), 4)
        return bytes + body + table + names
    }

    static func graph(_ sections: [Section], symbols: [Symbol]) throws -> `Object Code`.Graph {
        try `Object Code`.Graph(reading: [(label: "f.o", bytes: object(sections, symbols: symbols))])
    }
}
