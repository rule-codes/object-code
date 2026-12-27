import Object_Code
import Testing

enum `Object Code.Program Fixture` {}

extension `Object Code.Program Fixture` {
    struct Line {
        let bytes: [UInt8]
        var names: String?
        var mark: String?
    }

    static func a(_ word: UInt32, names: String? = nil, mark: String? = nil) -> Line {
        Line(bytes: `Object Code.Graph ELF Tests`.le(UInt64(word), 4), names: names, mark: mark)
    }

    static func verdict(machine: UInt64 = 183, _ functions: [(name: String, lines: [Line])]) throws -> `Object Code`.Secret.Verdict {
        let object = object(machine: machine, functions)
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: object)])
        let root = try #require(functions.first?.name)
        return try #require(verdicts.first { $0.function == root })
    }

    static func object(machine: UInt64 = 183, _ functions: [(name: String, lines: [Line])]) -> [UInt8] {
        var symbols: [`Object Code.Graph ELF Tests`.Symbol] = []
        var externals: [String] = []
        var text: [UInt8] = []
        var marks: [UInt8] = []
        var calls: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)] = []
        var places: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)] = []
        for function in functions {
            let start = text.count
            for line in function.lines {
                if let name = line.names {
                    let index: Int
                    if let local = functions.firstIndex(where: { $0.name == name }) {
                        index = local
                    } else {
                        if !externals.contains(name) { externals.append(name) }
                        index = functions.count + (externals.firstIndex(of: name) ?? 0)
                    }
                    let isCall = line.bytes.last == 0x94
                    calls.append((text.count, UInt64(index + 1), isCall ? 283 : 275, 0))
                }
                if let mark = line.mark {
                    places.append((marks.count, 1, 257, Int64(text.count)))
                    marks += [UInt8](repeating: 0, count: 8) + Array(mark.utf8) + [0]
                }
                text += line.bytes
            }
            symbols.append(.init(name: function.name, info: 0x12, section: 1, value: UInt64(start), size: UInt64(text.count - start)))
        }
        return `Object Code.Graph ELF Tests`.object(
            machine: machine,
            sections: [
                .init(name: ".text", flags: 6, bytes: text, relocations: calls),
                .init(name: ".rule.secret", bytes: marks, relocations: places),
            ],
            symbols: symbols + externals.map { .init(name: $0, info: 0x10, section: 0) }
        )
    }
}
