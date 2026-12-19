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

    static func object(machine: UInt64 = 62) -> [UInt8] {
        let arm = machine == 183
        let code: [UInt8] =
            arm
            ? [0, 0, 0, 0x94, 8, 0, 0, 0x90, 0, 0, 0x3F, 0xD6, 0xC0, 0x03, 0x5F, 0xD6]
            : [0xE8, 0, 0, 0, 0, 0x48, 0x8B, 0x05, 0, 0, 0, 0, 0xFF, 0xD0, 0xC3]
        let size = code.count
        let calls: UInt64 = arm ? 283 : 4
        let reference: UInt64 = arm ? 275 : 2
        let offsets: (UInt64, UInt64) = arm ? (0, 4) : (1, 8)
        let addend = UInt64(bitPattern: arm ? 0 : -4)
        let names: [UInt8] = Array("\0.text.f\0.rela.text.f\0.bss\0.symtab\0.strtab\0.shstrtab\0".utf8)
        let strings: [UInt8] = Array("\0f\0swift_once\0$s4Test7counterSivp\0".utf8)
        let text = 64
        let rela = text + 16
        let symtab = rela + 48
        let strtab = symtab + 4 * 24
        let shstrtab = strtab + strings.count
        let table = shstrtab + names.count
        var bytes: [UInt8] = [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0] + [UInt8](repeating: 0, count: 8)
        bytes += le(1, 2) + le(machine, 2) + le(1, 4) + le(0, 8) + le(0, 8) + le(UInt64(table), 8)
        bytes += le(0, 4) + le(64, 2) + le(0, 2) + le(0, 2) + le(64, 2) + le(7, 2) + le(6, 2)
        bytes += code + (arm ? [] : [0])
        bytes += le(offsets.0, 8) + le(2 << 32 | calls, 8) + le(addend, 8)
        bytes += le(offsets.1, 8) + le(3 << 32 | reference, 8) + le(addend, 8)
        bytes += [UInt8](repeating: 0, count: 24)
        bytes += le(1, 4) + [0x12, 0] + le(1, 2) + le(0, 8) + le(UInt64(size), 8)
        bytes += le(3, 4) + [0x10, 0] + le(0, 2) + le(0, 8) + le(0, 8)
        bytes += le(14, 4) + [0x11, 0] + le(3, 2) + le(0, 8) + le(8, 8)
        bytes += strings + names
        func header(_ name: Int, _ type: UInt64, _ flags: UInt64, _ offset: Int, _ size: Int, _ link: UInt64, _ info: UInt64, _ entry: UInt64) {
            bytes += le(UInt64(name), 4) + le(type, 4) + le(flags, 8) + le(0, 8) + le(UInt64(offset), 8) + le(UInt64(size), 8)
            bytes += le(link, 4) + le(info, 4) + le(1, 8) + le(entry, 8)
        }
        bytes += [UInt8](repeating: 0, count: 64)
        header(1, 1, 6, text, size, 0, 0, 0)
        header(9, 4, 0, rela, 48, 4, 1, 24)
        header(22, 8, 3, 0, 8, 0, 0, 0)
        header(27, 2, 0, symtab, 96, 5, 1, 24)
        header(35, 3, 0, strtab, strings.count, 0, 0, 0)
        header(43, 3, 0, shstrtab, names.count, 0, 0, 0)
        return bytes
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

extension `Object Code.Graph ELF Tests`.Test.`Edge Case` {
    @Test
    func `an ELF object of another machine is refused`() {
        #expect(throws: `Object Code`.Error.machine(path: "f.o", 40)) {
            try `Object Code`.Graph(reading: [(label: "f.o", bytes: `Object Code.Graph ELF Tests`.object(machine: 40))])
        }
    }
}
