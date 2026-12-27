import Object_Code
import Testing

@Suite
struct `Object Code.Decoder Tests` {
    @Test(arguments: `Object Code.Decoder Tests`.arm64)
    func `an arm64 instruction carries the secret where it puts it`(
        name: String,
        body: [UInt32],
        kinds: [`Object Code`.Secret.Finding.Kind]
    ) throws {
        typealias F = `Object Code.Program Fixture`
        let lines =
            [F.a(0xD101_03FF), F.a(0xF900_03E1, mark: "mark-word x1"), F.a(0x9100_03E0)] + body.map { F.a($0) }
            + [F.a(0xB500_0022), F.a(0x9101_03FF), F.a(0xD65F_03C0)]
        #expect(try F.verdict([("root", lines)]).findings.map(\.kind) == kinds, "\(name)")
    }

    @Test(arguments: `Object Code.Decoder Tests`.amd64)
    func `an x86-64 instruction carries the secret where it puts it`(
        name: String,
        body: [[UInt8]],
        kinds: [`Object Code`.Secret.Finding.Kind]
    ) throws {
        typealias F = `Object Code.Program Fixture`
        let lines =
            [F.Line(bytes: [0x48, 0x83, 0xEC, 0x40]), F.Line(bytes: [0x48, 0x89, 0x34, 0x24], mark: "mark-word %rsi")] + body.map { F.Line(bytes: $0) }
            + [F.Line(bytes: [0x48, 0x85, 0xD2]), F.Line(bytes: [0x75, 0x00]), F.Line(bytes: [0x48, 0x83, 0xC4, 0x40]), F.Line(bytes: [0xC3])]
        #expect(try F.verdict(machine: 62, [("root", lines)]).findings.map(\.kind) == kinds, "\(name)")
    }

    @Test(arguments: `Object Code.Decoder Fixture`.casesARM64)
    func `an arm64 instruction leaves these places secret`(held: `Object Code.Decoder Fixture`.Case) throws {
        let secrets = try `Object Code.Decoder Fixture`.secrets(after: held, on: .arm64)
        #expect(secrets == held.after, "\(held.before) | \(held.testDescription)")
    }

    @Test(arguments: `Object Code.Decoder Fixture`.casesAMD64)
    func `an x86-64 instruction leaves these places secret`(held: `Object Code.Decoder Fixture`.Case) throws {
        let secrets = try `Object Code.Decoder Fixture`.secrets(after: held, on: .amd64)
        #expect(secrets == held.after, "\(held.before) | \(held.testDescription)")
    }

    @Test(arguments: `Object Code.Decoder Fixture`.casesEVEX)
    func `an AVX-512 instruction reads nothing below its scaled displacement`(held: `Object Code.Decoder Fixture`.Case) throws {
        let secrets = try `Object Code.Decoder Fixture`.secrets(after: held, on: .amd64)
        #expect(secrets == held.after, "\(held.testDescription)")
    }

    @Test
    func `a choice in a called function returns the secret it was given`() throws {
        typealias F = `Object Code.Program Fixture`
        let root = [F.a(0xAA1E_03F3, mark: "mark-word x1"), F.a(0x9400_0000, names: "choice"), F.a(0xB500_0020), F.a(0xAA13_03FE), F.a(0xD65F_03C0)]
        let choice = [F.a(0x9A82_0020), F.a(0xD65F_03C0)]
        #expect(try F.verdict([("root", root), ("choice", choice)]).findings.map(\.kind) == [.branch])
    }

    @Test
    func `an instruction cut off by the end of its function is unknown`() throws {
        typealias F = `Object Code.Program Fixture`
        let verdict = try F.verdict(machine: 62, [("root", [F.Line(bytes: [0x90], mark: "mark-word %rsi"), F.Line(bytes: [0x48, 0x8B])])])
        #expect(verdict.findings.map(\.kind) == [.unknown(.instruction)])
    }
}

extension `Object Code.Decoder Tests` {
    static let arm64: [(String, [UInt32], [`Object Code`.Secret.Finding.Kind])] = [
        ("a structure load fills the register", [0x4C40_7000, 0x9E66_0002], [.branch]),
        ("an interleaved load fills every register", [0x4CC3_0800, 0x9E66_0002], [.branch]),
        ("a load of one element keeps the secret", [0x0D40_8000, 0x9E66_0002], [.branch]),
        ("a structure store writes its registers", [0x9E67_0020, 0x9100_43E3, 0x0C9F_A060, 0xF940_0BE2], [.branch]),
        ("an atomic swap returns what memory held", [0xF824_8002], [.branch]),
        ("an atomic add returns what memory held", [0xB824_0002], [.branch]),
        ("an exclusive load reads memory", [0xC85F_7C02], [.branch]),
        ("an exclusive store writes memory", [0x9100_43E3, 0xC804_7C61, 0xF940_0062], [.branch]),
        ("an ordered store writes memory", [0x9100_43E3, 0xC89F_FC61, 0xF940_0062], [.branch]),
        ("a compare-and-swap reads memory", [0xC8A2_7C04], [.branch]),
        ("an ordered load at a distance reads memory", [0xD940_0002], [.branch]),
        ("a scalar sum is secret", [0x9E67_0021, 0x1E62_2820, 0x9E66_0002], [.branch]),
        ("a scalar division takes time", [0x9E67_0021, 0x1E22_1820, 0x9E66_0002], [.time, .branch]),
        ("a scalar root takes time", [0x9E67_0021, 0x1E61_C020, 0x9E66_0002], [.time, .branch]),
        ("a scalar choice is secret", [0x9E67_0021, 0x1E62_0C20, 0x9E66_0002], [.branch]),
        ("a comparison sets secret flags", [0x9E67_0021, 0x1E62_2020, 0x9A9F_17E2], [.branch]),
        ("a conditional comparison sets secret flags", [0x9E67_0021, 0x1E62_0420, 0x9A9F_17E2], [.branch]),
        ("an immediate clears the register", [0x9E67_0020, 0x1E6E_1000, 0x9E66_0002], []),
        ("a fixed-point conversion is secret", [0x9E42_F020, 0x9E66_0002], [.branch]),
        ("an integer conversion is secret", [0x9E62_0020, 0x9E66_0002], [.branch]),
        ("a conversion to an integer is secret", [0x9E67_0021, 0x9E78_0022], [.branch]),
        ("the high lane moves both ways", [0x9EAF_0020, 0x9EAE_0002], [.branch]),
        ("a copy to every element is secret", [0x4E04_0C20, 0x9E66_0002], [.branch]),
        ("an insert of a whole lane keeps the secret", [0x4E18_1C20, 0x4E18_3C02], [.branch]),
        ("an insert of a part keeps the secret", [0x4E0C_1C20, 0x9E66_0002], [.branch]),
        ("an extract of a part is secret", [0x9E67_0021, 0x0E07_3C22], [.branch]),
        ("a lane copy keeps the secret", [0x9E67_0021, 0x6E18_0420, 0x9EAE_0002], [.branch]),
        ("a part copy keeps the secret", [0x9E67_0021, 0x6E0C_0420, 0x9E66_0002], [.branch]),
        ("a lane spread keeps the secret", [0x9E67_0021, 0x4E08_0420, 0x9E66_0002], [.branch]),
        ("a vector immediate clears the register", [0x9E67_0020, 0x6F00_E400, 0x9E66_0002], []),
        ("a bit clear keeps what it clears", [0x9E67_0020, 0x6F00_1420, 0x9E66_0002], [.branch]),
        ("a vector move is secret", [0x9E67_0021, 0x4EA1_1C20, 0x9E66_0002], [.branch]),
        ("a register against itself is zero", [0x9E67_0021, 0x6E21_1C20, 0x9E66_0002], []),
        ("a lanewise sum is secret", [0x9E67_0021, 0x4EA2_8420, 0x9E66_0002], [.branch]),
        ("a vector division takes time", [0x9E67_0021, 0x6E22_FC20, 0x9E66_0002], [.time, .branch]),
        ("a sum across lanes is secret", [0x9E67_0021, 0x4EB1_B820, 0x9E66_0002], [.branch]),
        ("a fused product is secret", [0x9E67_0021, 0x1F42_0C20, 0x9E66_0002], [.branch]),
    ]

    static let amd64: [(String, [[UInt8]], [`Object Code`.Secret.Finding.Kind])] = [
        ("a string move copies memory", [[0x48, 0x89, 0xE6], [0x48, 0x8D, 0x7C, 0x24, 0x10], [0xA4], [0x48, 0x8B, 0x54, 0x24, 0x10]], [.branch]),
        (
            "a repeated string move copies memory", [[0x48, 0x89, 0xE6], [0x48, 0x8D, 0x7C, 0x24, 0x10], [0xB9, 0x00, 0x00, 0x00, 0x00], [0xF3, 0x48, 0xA5], [0x48, 0x8B, 0x54, 0x24, 0x10]], [.branch]
        ),
        (
            "a repeated string store writes the register",
            [[0x48, 0x8B, 0x04, 0x24], [0x48, 0x8D, 0x7C, 0x24, 0x10], [0xB9, 0x00, 0x00, 0x00, 0x00], [0xF3, 0xAA], [0x48, 0x8B, 0x54, 0x24, 0x10]], [.branch]
        ),
        ("a vector load and store keep the secret", [[0x0F, 0x10, 0x04, 0x24], [0x0F, 0x11, 0x44, 0x24, 0x10], [0x48, 0x8B, 0x54, 0x24, 0x10]], [.branch]),
        ("a vector move keeps the secret", [[0x0F, 0x10, 0x0C, 0x24], [0x0F, 0x10, 0xC1], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a lanewise sum is secret", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x0F, 0xD4, 0xC1], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a register against itself is zero", [[0x0F, 0x10, 0x0C, 0x24], [0x0F, 0x10, 0xC1], [0x66, 0x0F, 0xEF, 0xC0], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], []),
        ("a packed sum is secret", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x0F, 0xFC, 0xC1], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a shuffle is secret", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x0F, 0x70, 0xC1, 0x01], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a shift by an immediate keeps the secret", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x0F, 0x72, 0xD1, 0x03], [0x66, 0x48, 0x0F, 0x7E, 0xCA]], [.branch]),
        ("a packed division takes time", [[0x0F, 0x10, 0x0C, 0x24], [0x0F, 0x5E, 0xC1], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.time, .branch]),
        ("a packed root takes time", [[0x0F, 0x10, 0x0C, 0x24], [0x0F, 0x51, 0xC1], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.time, .branch]),
        ("a byte shuffle is secret", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x0F, 0x38, 0x00, 0xC1], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a swapped load is secret", [[0x0F, 0x38, 0xF0, 0x14, 0x24]], [.branch]),
        ("a swapped store writes memory", [[0x4C, 0x8B, 0x04, 0x24], [0x44, 0x0F, 0x38, 0xF1, 0x44, 0x24, 0x10], [0x8B, 0x54, 0x24, 0x10]], [.branch]),
        ("a checksum is secret", [[0x4C, 0x8B, 0x04, 0x24], [0xF2, 0x41, 0x0F, 0x38, 0xF1, 0xD0]], [.branch]),
        ("a lane extract is secret", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x48, 0x0F, 0x3A, 0x16, 0xCA, 0x01]], [.branch]),
        ("a lane insert is secret", [[0x4C, 0x8B, 0x04, 0x24], [0x66, 0x49, 0x0F, 0x3A, 0x22, 0xC0, 0x01], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a vector test sets secret flags", [[0x0F, 0x10, 0x0C, 0x24], [0x66, 0x0F, 0x38, 0x17, 0xC1], [0x0F, 0x94, 0xC2]], [.branch]),
        ("an and-not is secret", [[0x4C, 0x8B, 0x04, 0x24], [0xC4, 0xC2, 0xF8, 0xF2, 0xD0]], [.branch]),
        ("a wide product is secret", [[0x4C, 0x8B, 0x04, 0x24], [0xC4, 0xC2, 0xB3, 0xF6, 0xD0]], [.branch]),
        ("a lowest-bit reset is secret", [[0x4C, 0x8B, 0x04, 0x24], [0xC4, 0xC2, 0xE8, 0xF3, 0xC8]], [.branch]),
        ("a wide vector sum is secret", [[0xC5, 0xFC, 0x10, 0x0C, 0x24], [0xC5, 0xF4, 0x58, 0xC2], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.branch]),
        ("a wide vector division takes time", [[0xC5, 0xFC, 0x10, 0x0C, 0x24], [0xC5, 0xF4, 0x5E, 0xC2], [0x66, 0x48, 0x0F, 0x7E, 0xC2]], [.time, .branch]),
        ("a wide vector store writes memory", [[0xC5, 0xFC, 0x10, 0x0C, 0x24], [0xC5, 0xFE, 0x7F, 0x4C, 0x24, 0x20], [0x48, 0x8B, 0x54, 0x24, 0x20]], [.branch]),
        ("a wide lane move keeps the secret", [[0xC5, 0xFC, 0x10, 0x0C, 0x24], [0xC4, 0xE1, 0xF9, 0x7E, 0xCA]], [.branch]),
        ("a mask of the lanes is secret", [[0xC5, 0xFC, 0x10, 0x0C, 0x24], [0xC5, 0xFD, 0xD7, 0xD1]], [.branch]),
        ("an instruction without operands changes nothing", [[0x4C, 0x8B, 0x04, 0x24], [0x4C, 0x89, 0xC2], [0xC5, 0xF8, 0x77]], [.branch]),
    ]
}
