import Object_Code
import Testing

enum `Object Code.Decoder Fixture` {}

extension `Object Code.Decoder Fixture` {
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let code: String
        let before: String
        let after: String
        let relocations: [(offset: Int, symbol: String, type: UInt64, addend: Int64)]

        init(
            _ description: String,
            _ code: String,
            before: String,
            after: String,
            relocations: [(offset: Int, symbol: String, type: UInt64, addend: Int64)] = []
        ) {
            testDescription = description
            self.code = code
            self.before = before
            self.after = after
            self.relocations = relocations
        }
    }

    enum Machine: UInt64 {
        case amd64 = 62
        case arm64 = 183
    }

    static let start = 0x200
    static let slots = 0..<8
    static let amd64 = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"]

    static func bytes(_ code: String) -> [UInt8] { code.split(separator: " ").compactMap { UInt8($0, radix: 16) } }

    static func word(_ word: UInt32) -> [UInt8] { `Object Code.Graph ELF Tests`.le(UInt64(word), 4) }

    static func secrets(after held: Case, on machine: Machine) throws -> String {
        typealias ELF = `Object Code.Graph ELF Tests`
        let isARM = machine == .arm64
        var text = isARM ? word(0xAA01_03E0) + word(0xD65F_03C0) : [0x48, 0x89, 0xF0, 0xC3]
        func pad(to count: Int) {
            while text.count < count { text += isARM ? word(0xD503_201F) : [0x90] }
        }
        var marks: [UInt8] = []
        var places: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)] = []
        func mark(_ register: String) {
            places.append((marks.count, 1, 257, Int64(text.count)))
            marks += [UInt8](repeating: 0, count: 8) + Array("mark-word \(isARM ? "" : "%")\(register)".utf8) + [0]
        }
        pad(to: start / 2)
        text += isARM ? word(0xD102_03FF) : [0x48, 0x81, 0xEC, 0x80, 0, 0, 0]
        let names = held.before.split(separator: " ").map(String.init)
        for name in names {
            guard let move = isARM ? moveARM64(into: name) : moveAMD64(into: name) else { continue }
            mark(isARM ? "x16" : "r11")
            text += move
        }
        for name in names where isARM ? name.hasPrefix("x") : amd64.contains(name) {
            mark(name)
            pad(to: text.count + 1)
        }
        pad(to: start)
        let code = bytes(held.code)
        text += code
        var probes: [(name: String, end: Int)] = []
        for (name, bytes) in isARM ? probesARM64 : probesAMD64 {
            text += bytes
            probes.append((name, text.count))
        }
        text += isARM ? word(0xD65F_03C0) : [0xC3]
        var symbols: [ELF.Symbol] = [
            .init(name: "other", info: 0x12, section: 1, size: isARM ? 8 : 4),
            .init(name: "root", info: 0x12, section: 1, value: UInt64(start / 2), size: UInt64(text.count - start / 2)),
        ]
        var relocations: [(offset: Int, symbol: UInt64, type: UInt64, addend: Int64)] = []
        for relocation in held.relocations {
            if !symbols.contains(where: { $0.name == relocation.symbol }) { symbols.append(.init(name: relocation.symbol, info: 0x10, section: 0)) }
            let symbol = try #require(symbols.firstIndex { $0.name == relocation.symbol })
            relocations.append((start + relocation.offset, UInt64(symbol + 1), relocation.type, relocation.addend))
        }
        let object = ELF.object(
            machine: machine.rawValue,
            sections: [
                .init(name: ".text", flags: 6, bytes: text, relocations: relocations),
                .init(name: ".rule.secret", bytes: marks, relocations: places),
            ],
            symbols: symbols
        )
        let verdict = try #require(try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: object)]).first { $0.function == "root" })
        let base: UInt64 = 0x1000
        var from = base + UInt64(start + code.count)
        var found = Set(verdict.findings.filter { $0.address < from }.map { name(of: $0.kind) }).sorted()
        for (name, end) in probes {
            let until = base + UInt64(end)
            if verdict.findings.contains(where: { $0.kind == .branch && $0.address >= from && $0.address < until }) { found.append(name) }
            from = until
        }
        return found.joined(separator: " ")
    }

    static func name(of kind: `Object Code`.Secret.Finding.Kind) -> String {
        switch kind {
        case .branch: "!branch"
        case .address: "!address"
        case .time: "!time"
        case .trap: "!trap"
        case .release: "!release"
        case .unknown(.call(let name)): "!call(\(name))"
        case .unknown(let unknown): "!\(unknown)"
        }
    }
}

extension `Object Code.Decoder Fixture` {
    static func slot(_ name: String) -> UInt32? { name.hasPrefix("m") ? UInt32(name.dropFirst()) : nil }

    static func lane(_ name: String) -> (register: UInt32, isHigh: Bool)? {
        guard name.hasPrefix("v"), let register = UInt32(name.dropFirst().dropLast(2)) else { return nil }
        return (register, name.hasSuffix(".h"))
    }

    static func moveARM64(into name: String) -> [UInt8]? {
        let clear = word(0xD280_0010)
        if let slot = slot(name) { return word(0xF900_03F0 | slot << 10) + clear }
        guard let lane = lane(name) else { return nil }
        return word((lane.isHigh ? 0x9EAF_0200 : 0x9E67_0200) | lane.register) + clear
    }

    static let probesARM64: [(name: String, bytes: [UInt8])] = {
        var probes = [(name: "flags", bytes: word(0x5400_0021))]
        for register in UInt32(0)..<31 { probes.append(("x\(register)", word(0xB500_0020 | register))) }
        for register: UInt32 in [0, 1, 2, 3, 4, 31] {
            probes.append(("v\(register).l", word(0x9E66_0010 | register << 5) + word(0xB500_0030)))
            probes.append(("v\(register).h", word(0x9EAE_0010 | register << 5) + word(0xB500_0030)))
        }
        for slot in slots { probes.append(("m\(slot)", word(0xF940_03F0 | UInt32(slot) << 10) + word(0xB500_0030))) }
        return probes
    }()

    static func moveAMD64(into name: String) -> [UInt8]? {
        let clear: [UInt8] = [0x41, 0xBB, 0, 0, 0, 0]
        if let slot = slot(name) { return [0x4C, 0x89, 0x5C, 0x24, UInt8(slot * 8)] + clear }
        guard let lane = lane(name) else { return nil }
        let into = UInt8(lane.register & 7) << 3
        let rex: UInt8 = lane.register > 7 ? 4 : 0
        guard lane.isHigh else { return [0x66, 0x49 | rex, 0x0F, 0x6E, 0xC3 | into] + clear }
        return [0x66, 0x4D, 0x0F, 0x6E, 0xF3, 0x66, 0x41 | rex, 0x0F, 0x6C, 0xC6 | into, 0x66, 0x45, 0x0F, 0xEF, 0xF6] + clear
    }

    static let probesAMD64: [(name: String, bytes: [UInt8])] = {
        var probes: [(name: String, bytes: [UInt8])] = [("flags", [0x75, 0x00])]
        for (register, name) in amd64.enumerated() where name != "rsp" {
            let low = UInt8(register & 7)
            probes.append((name, [register > 7 ? 0x4D : 0x48, 0x85, 0xC0 | low << 3 | low, 0x75, 0x00]))
        }
        for register: UInt8 in [0, 1, 2, 3, 8, 9, 15] {
            let (low, isNew) = (register & 7, register > 7)
            let read: [UInt8] = [0x66, isNew ? 0x4D : 0x49, 0x0F, 0x7E, 0xC3 | low << 3, 0x4D, 0x85, 0xDB, 0x75, 0x00]
            probes.append(("v\(register).l", read))
            probes.append(("v\(register).h", [0x66] + (isNew ? [0x45] : []) + [0x0F, 0x6D, 0xC0 | low << 3 | low] + read))
        }
        for slot in slots { probes.append(("m\(slot)", [0x4C, 0x8B, 0x5C, 0x24, UInt8(slot * 8), 0x4D, 0x85, 0xDB, 0x75, 0x00])) }
        return probes
    }()
}
