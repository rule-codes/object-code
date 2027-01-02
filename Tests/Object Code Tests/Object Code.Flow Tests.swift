import Object_Code
import Testing

@Suite
struct `Object Code.Flow Tests` {
    static let enter = `Object Code.Program Fixture`.a(0xD100_83FF)
    static let leave = [`Object Code.Program Fixture`.a(0x9100_83FF), `Object Code.Program Fixture`.a(0xD65F_03C0)]
    static let ret = `Object Code.Program Fixture`.a(0xD65F_03C0)

    @Test
    func `a callee that branches on a secret behind its argument is found`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [Self.enter, F.a(0xF900_03E1, mark: "mark-word x1"), F.a(0x9100_03E0), F.a(0x9400_0000, names: "f")] + Self.leave
            ),
            ("f", [F.a(0xF940_0002), F.a(0xB500_0022), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
        #expect(verdict.findings.first?.function == "f")
    }

    @Test
    func `a secret behind a pointer that is itself behind the argument is followed`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [Self.enter, F.a(0xF900_03E1, mark: "mark-bytes x1"), F.a(0x9100_03E0), F.a(0x9400_0000, names: "f")] + Self.leave
            ),
            ("f", [F.a(0xF940_0002), F.a(0xF940_0043), F.a(0xB500_0023), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
        #expect(verdict.findings.first?.function == "f")
    }

    @Test(arguments: [UInt32(0x5400_0049), 0x5400_0040])
    func `a compare with the largest number bounds nothing`(branch: UInt32) throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            ("root", [F.a(0x92F0_0001, mark: "mark-word x2"), F.a(0xEB01_001F), F.a(branch), Self.ret, Self.ret])
        ])
        #expect(verdict.isClean)
    }

    @Test(arguments: ["mark-word x1", "mark-bytes x1"])
    func `an unknown function that reaches a secret through a pointer is unknown`(mark: String) throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [Self.enter, F.a(0xF900_03E1, mark: mark), F.a(0x9100_03E0), F.a(0x9400_0000, names: "given")] + Self.leave
            )
        ])
        #expect(verdict.findings.map(\.kind) == [.unknown(.call("given"))])
    }

    @Test
    func `a secret kept in global memory is secret to a callee that reads it`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    F.a(0x9000_0002, names: "g"), F.a(0xF900_0041, mark: "mark-word x1"), F.a(0xAA1F_03E1), F.a(0xAA1F_03E0),
                    F.a(0x9400_0000, names: "f"), Self.ret,
                ]
            ),
            ("f", [F.a(0x9000_0002, names: "g"), F.a(0xF940_0043), F.a(0xB500_0023), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
        #expect(verdict.escapes)
    }

    @Test
    func `memory a callee marks secret through its argument is secret after it returns`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    F.a(0xAA00_03F3, mark: "mark-word x5"), F.a(0x9400_0000, names: "f"), F.a(0xF940_0262),
                    F.a(0xB500_0022), Self.ret,
                ]
            ),
            ("f", [F.a(0xF940_0001), F.a(0xD503_201F, mark: "mark-bytes x0"), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
        #expect(verdict.findings.first?.function == "root")
    }

    @Test
    func `a pointer a callee takes from the caller's stack leads back to what the caller put there`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    Self.enter, F.a(0xF900_03E0, mark: "mark-bytes x0"), F.a(0x9400_0000, names: "f"), F.a(0xF940_0002),
                    F.a(0xB500_0022),
                ] + Self.leave
            ),
            ("f", [F.a(0xF940_03E0), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
        #expect(verdict.findings.first?.function == "root")
    }

    @Test
    func `memory a callee allocates is followed by the caller`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    F.a(0xD503_201F, mark: "mark-word x1"), F.a(0x9400_0000, names: "f"), F.a(0xF940_0002),
                    F.a(0xB500_0022), Self.ret,
                ]
            ),
            ("f", [F.a(0xAA01_03F3), F.a(0x9400_0000, names: "malloc"), F.a(0xF900_0013), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
        #expect(verdict.findings.first?.function == "root")
    }

    @Test
    func `a copy carries the secret to its destination`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    Self.enter, F.a(0xF900_03E1, mark: "mark-word x1"), F.a(0xF900_07E1), F.a(0x9100_43E0), F.a(0x9100_03E1),
                    F.a(0xD280_0202), F.a(0x9400_0000, names: "memcpy"), F.a(0xF940_0BE3), F.a(0xB500_0023),
                ] + Self.leave
            )
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
    }

    @Test
    func `a comparison of secret bytes takes time`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    Self.enter, F.a(0xF900_03E1, mark: "mark-word x1"), F.a(0x9100_03E0), F.a(0x9100_43E1), F.a(0xD280_0202),
                    F.a(0x9400_0000, names: "memcmp"),
                ] + Self.leave
            )
        ])
        #expect(verdict.findings.map(\.kind) == [.time])
    }

    @Test
    func `a jump through a register that names a symbol is a call of that symbol`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([("root", [F.a(0x9000_0003, names: "g", mark: "mark-word x0"), F.a(0xD61F_0060)])])
        #expect(verdict.findings.map(\.kind) == [.unknown(.call("g"))])
    }

    @Test
    func `a callee that jumps through a register reads every argument`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            ("root", [F.a(0xD503_201F, mark: "mark-word x1"), F.a(0x9400_0000, names: "f"), Self.ret]),
            ("f", [F.a(0xB400_0041), F.a(0xD61F_0060), Self.ret]),
        ])
        #expect(!verdict.isClean)
    }

    @Test
    func `a pointer stored at an unknown index is still passed to a callee`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "root",
                [
                    Self.enter, F.a(0x9B02_7C42, mark: "mark-bytes x0"), F.a(0xF822_6BE0), F.a(0x9100_03E0),
                    F.a(0x9400_0000, names: "f"),
                ] + Self.leave
            ),
            ("f", [F.a(0xF940_0002), F.a(0xF940_0043), F.a(0xB500_0023), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [(0x14, true), (0x18, false)])
    func `what a function throws stays apart from what it returns`(probe: Int, isClean: Bool) throws {
        typealias F = `Object Code.Program Fixture`
        let root = [
            F.a(0xD280_0015, mark: "mark-word x1"), F.a(0xAA1E_03F3), F.a(0x9400_0000, names: "f"),
            F.a(probe == 0x14 ? 0xB500_0055 : 0xB400_0055), F.a(0xB500_0020), F.a(0xAA13_03FE), Self.ret,
        ]
        let thrown = [F.a(0xB500_0082), F.a(0xAA01_03E0), F.a(0xD280_0035), F.a(0x1400_0002), F.a(0xD280_0060), Self.ret]
        #expect(try F.verdict([("root", root), ("f", thrown)]).isClean == isClean)
    }

    @Test(arguments: [(UInt8(0x75), true), (0x74, false)])
    func `a thrown value stays apart in a function that takes the error register from its frame`(branch: UInt8, isClean: Bool) throws {
        typealias F = `Object Code.Program Fixture`
        typealias L = F.Line
        let root = [
            L(bytes: [0x45, 0x31, 0xE4], mark: "mark-word %rsi"), L(bytes: [0xE8, 11, 0, 0, 0]), L(bytes: [0x4D, 0x85, 0xE4]),
            L(bytes: [branch, 5]), L(bytes: [0x48, 0x85, 0xC0]), L(bytes: [0x75, 0]), L(bytes: [0xC3]),
        ]
        let thrown = [
            L(bytes: [0x4C, 0x89, 0x64, 0x24, 0xF8]), L(bytes: [0x48, 0x85, 0xD2]), L(bytes: [0x74, 11]), L(bytes: [0x48, 0x89, 0xF0]),
            L(bytes: [0x41, 0xBC, 1, 0, 0, 0]), L(bytes: [0xEB, 10]), L(bytes: [0xB8, 3, 0, 0, 0]), L(bytes: [0x4C, 0x8B, 0x64, 0x24, 0xF8]),
            L(bytes: [0xC3]),
        ]
        let verdict = try F.verdict(machine: 62, [("root", root), ("f", thrown)])
        #expect(verdict.isClean == isClean, "\(verdict.findings)")
    }

    @Test(arguments: [(UInt32(0xF940_23E9), true), (0xF940_17E9, false)])
    func `a write without a visible bound through a pointer to the frame ends at the frame`(load: UInt32, isClean: Bool) throws {
        typealias F = `Object Code.Program Fixture`
        let root = [
            F.a(0xD101_03FF, mark: "mark-word x1"), F.a(0xF900_1BFE), F.a(0x9100_03E0), F.a(0x9400_0000, names: "f"),
            F.a(load), F.a(0xB500_0029), F.a(0x9101_03FF), Self.ret,
        ]
        let writer = [F.a(0xD280_0008), F.a(0xF828_6801), F.a(0x9100_2108), F.a(0xF940_0049), F.a(0xEB09_011F), F.a(0x54FF_FF81), Self.ret]
        let verdict = try F.verdict([("root", root), ("f", writer)])
        #expect(verdict.isClean == isClean, "\(verdict.findings)")
    }

    @Test
    func `a recursion that moves its pointer on at each call to itself ends`() throws {
        typealias F = `Object Code.Program Fixture`
        let words: [UInt32] = [
            0xB400_0222, 0xD100_83FF, 0xA900_03FE, 0xA901_07F3, 0xF900_0001, 0xF940_0042, 0xAA02_03F3, 0x9100_2000, 0x9400_0000, 0xA940_87E0, 0xF940_0FE1, 0xAA13_03E2, 0x9100_4000, 0x9400_0000,
            0xA940_03FE, 0xF940_0BF3, 0x9100_83FF, 0xD65F_03C0,
        ]
        let deep = words.map { word in F.a(word, names: word == 0x9400_0000 ? "deep" : nil) }
        let root = [F.a(0xAA1E_03F4, mark: "mark-word x1"), F.a(0x9400_0000, names: "deep"), F.a(0xAA14_03FE), Self.ret]
        #expect(try F.verdict([("root", root), ("deep", deep)]).findings.isEmpty)
    }

    @Test
    func `the low byte of a known constant stays known`() throws {
        typealias F = `Object Code.Program Fixture`
        let lines = [F.Line(bytes: [0xB8, 5, 0, 0, 0], mark: "mark-word %rdx"), F.Line(bytes: [0x84, 0xC0]), F.Line(bytes: [0xC3])]
        #expect(try F.verdict(machine: 62, [("root", lines)]).isClean)
    }

    @Test
    func `a continuation belongs to the first of two functions that share its name`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict([
            (
                "f",
                [
                    F.a(0x9000_0008, names: "fTQ0_", mark: "mark-word x23"), F.a(0xA900_22D6), F.a(0xF900_0AD7),
                    F.a(0x1400_0000, names: "swift_task_switch"),
                ]
            ),
            ("f", [Self.ret]),
            ("fTQ0_", [F.a(0xF940_0AC5), F.a(0xB500_0025), Self.ret]),
        ])
        #expect(verdict.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: `Object Code.Flow Fixture`.lines(`Object Code.Flow Fixture`.verdictsARM64))
    func `each arm64 function gives the verdict its name states`(expected: String) throws {
        let name = String(expected.prefix { $0 != ":" })
        #expect(try Self.arm64.get()[name] == expected)
    }

    @Test(arguments: `Object Code.Flow Fixture`.lines(`Object Code.Flow Fixture`.verdictsAMD64))
    func `each x86-64 function gives the verdict its name states`(expected: String) throws {
        let name = String(expected.prefix { $0 != ":" })
        #expect(try Self.amd64.get()[name] == expected)
    }

    static let arm64 = Result { try `Object Code.Flow Fixture`.summaries(of: `Object Code.Flow Fixture`.objectARM64) }
    static let amd64 = Result { try `Object Code.Flow Fixture`.summaries(of: `Object Code.Flow Fixture`.objectAMD64) }

    static let steps: [`Object Code.Program Fixture`.Line] = [
        `Object Code.Program Fixture`.a(0xD503_201F, mark: "mark-word x1"), `Object Code.Program Fixture`.a(0x9400_0000, names: "f"), ret,
    ]

    @Test(arguments: [
        (1, ["root depth?"]), (2, ["root depth?", "root depth?"]), (5, ["f branch", "root depth?"]), (6, ["f branch"]),
    ])
    func `a function that takes more steps than allowed is unknown`(steps: Int, findings: [String]) throws {
        typealias F = `Object Code.Program Fixture`
        let object = F.object([("root", Self.steps), ("f", [F.a(0xB500_0021), Self.ret])])
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: object)], steps: steps)
        #expect(verdicts.first?.findings.map { "\($0.function) \(`Object Code.Flow Fixture`.name(of: $0.kind))" } == findings)
    }

    @Test(arguments: [(100, ["f size?"]), (1_000, [])])
    func `a check that would hold more than its bound stops and names the function`(bound: Int, findings: [String]) throws {
        typealias F = `Object Code.Program Fixture`
        let object = F.object([("root", Self.steps), ("f", [Self.ret])])
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: object)], bound: bound)
        #expect(verdicts.first?.findings.map { "\($0.function) \(`Object Code.Flow Fixture`.name(of: $0.kind))" } == findings)
    }

    @Test
    func `a function outside every section is unknown`() throws {
        typealias F = `Object Code.MachO Fixture`
        let mark = [UInt8](repeating: 0, count: 8) + Array("mark-word x1".utf8) + [0]
        let object = F.object(
            [
                .init(address: 0x1000, bytes: F.words(0xD65F_03C0)),
                .init(name: "__rule_secret", segment: "__DWARF", bytes: mark, relocations: [(0, 0, 0, true)]),
            ],
            symbols: [.init(name: "_f", section: 1, value: 0x800)]
        )
        let verdict = try #require(try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: object)]).first)
        #expect(verdict.findings.map(\.kind) == [.unknown(.instruction)])
    }
}
