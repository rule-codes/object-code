import Object_Code
import Testing

@Suite
struct `Object Code.Secret.Mark Tests` {
    typealias F = `Object Code.Program Fixture`

    @Test(arguments: [
        ("mark-word x30", 2), ("mark-word x31", 1), ("mark-word x99", 1), ("mark-word x102", 1), ("mark-word x-1", 1), ("mark-word w0", 1),
        ("mark-word %rxx", 1), ("mark-word", 1), ("mark-word x0 x1", 1), ("keep-word x0", 1),
    ])
    func `a mark counts only when it names a known act and a register of the machine`(text: String, count: Int) throws {
        let lines = [F.a(0xD503_201F, mark: "mark-word x0"), F.a(0xD503_201F, mark: text), F.a(0xD65F_03C0)]
        #expect(try F.verdict([("f", lines)]).marks.count == count)
    }

    @Test
    func `released memory is no longer secret, and its release is shown`() throws {
        let lines = [
            F.a(0xD503_201F, mark: "mark-bytes x0"), F.a(0xD503_201F, mark: "release-bytes x0"), F.a(0xF940_0002), F.a(0xB500_0022), F.a(0xD65F_03C0),
            F.a(0xD65F_03C0),
        ]
        #expect(try F.verdict([("f", lines)]).findings.map(\.kind) == [.release])
    }
}
