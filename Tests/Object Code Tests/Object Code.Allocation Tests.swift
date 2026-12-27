import Object_Code
import Testing

@Suite
struct `Object Code.Allocation Tests` {
    static func call(_ target: `Object Code`.Call.Target) -> `Object Code`.Call { `Object Code`.Call(target: target, address: 1, line: nil) }

    static func graph(_ targets: [[`Object Code`.Call.Target]]) -> `Object Code`.Graph {
        `Object Code`.Graph(
            functions: targets.map { `Object Code`.Function(name: "f", object: "a.o", isExternal: false, calls: $0.map(Self.call)) }
        )
    }

    @Test
    func `an allocation and the unknown spread through every caller, and an allocation outranks the unknown`() {
        let graph = Self.graph([
            [.external("_malloc")], [.function(0), .indirect], [.function(1)], [.external("_frobnicate")], [.function(3)], [.function(4), .function(2)],
            [.function(4)],
        ])
        #expect(
            `Object Code`.Allocation.verdicts(of: graph) == [
                .allocates([Self.call(.external("_malloc"))]), .allocates([Self.call(.function(0))]), .allocates([Self.call(.function(1))]),
                .unknown, .unknown, .allocates([Self.call(.function(2))]), .unknown,
            ]
        )
    }

    @Test(arguments: [-1, 2, Int.max, Int.min])
    func `a call of a function the graph does not have is unknown, to its callers too`(index: Int) {
        let graph = Self.graph([[.function(index)], [.function(0)]])
        #expect(`Object Code`.Allocation.verdicts(of: graph) == [.unknown, .unknown])
        #expect(`Object Code`.Hop.verdicts(of: graph) == [.unknown, .unknown])
        #expect(`Object Code`.Hidden.verdicts(of: graph) == [.unknown, .unknown])
    }

    @Test(arguments: [-1, 2])
    func `a call of a function the graph does not have is no call that allocates, switches or reads hidden state`(index: Int) {
        let known: [`Object Code`.Call.Target] = [.external("_malloc"), .external("_swift_task_switch"), .external("_getenv")]
        let graph = Self.graph([known + [.function(index)], []])
        #expect(`Object Code`.Allocation.verdicts(of: graph) == [.allocates([Self.call(known[0])]), .clean])
        #expect(`Object Code`.Hop.verdicts(of: graph) == [.switches([Self.call(known[1])]), .clean])
        #expect(`Object Code`.Hidden.verdicts(of: graph) == [.hidden([.environment], calls: [Self.call(known[2])], references: []), .clean])
    }
}
