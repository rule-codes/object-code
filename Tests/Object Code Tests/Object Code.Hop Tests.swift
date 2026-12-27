import Object_Code
import Testing

enum `Object Code.Hop Tests` {}

extension `Object Code.Hop Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
    }
}

extension `Object Code.Hop Tests`.Test.Unit {
    @Test(arguments: [
        ("_swift_task_switch", `Object Code`.Hop.Callee.switches),
        ("_swift_task_create", .spawns),
        ("_swift_asyncLet_begin", .spawns),
        ("_swift_retain", .clean),
        ("_swift_once", .unknown),
        ("_read", .clean),
        ("_$sSa6appendyyxnF", .clean),
        ("_$sSTsE8contains5whereS2b7ElementQzKXE_tKF", .unknown),
        ("_$sSF8infinityxvgZTj", .unknown),
        ("_$s6Darwin5fcntlys5Int32VAD_ADtF", .unknown),
        ("swift_task_switch", .switches),
    ])
    func `a symbol outside the graph is classified by its name`(symbol: String, expected: `Object Code`.Hop.Callee) {
        #expect(`Object Code`.Hop.callee(symbol) == expected)
    }

    @Test
    func `a switch spreads to callers, and outranks a spawn`() {
        func call(_ target: `Object Code`.Call.Target, at address: UInt64) -> `Object Code`.Call {
            `Object Code`.Call(target: target, address: address, line: nil)
        }
        let hop = call(.external("_swift_task_switch"), at: 1)
        let spawn = call(.external("_swift_task_create"), at: 2)
        let toHopper = call(.function(0), at: 3)
        let graph = `Object Code`.Graph(functions: [
            `Object Code`.Function(name: "hopper", object: "a.o", isExternal: false, calls: [hop]),
            `Object Code`.Function(name: "caller", object: "a.o", isExternal: false, calls: [spawn, toHopper]),
            `Object Code`.Function(name: "spawner", object: "a.o", isExternal: false, calls: [spawn]),
            `Object Code`.Function(name: "opaque", object: "a.o", isExternal: false, calls: [call(.indirect, at: 4)]),
            `Object Code`.Function(name: "plain", object: "a.o", isExternal: false, calls: [call(.external("_memcpy"), at: 5)]),
        ])
        #expect(
            `Object Code`.Hop.verdicts(of: graph) == [
                .switches([hop]), .switches([toHopper]), .spawns([spawn]), .unknown, .clean,
            ]
        )
    }

    @Test
    func `a spawn and the unknown spread through every caller`() {
        typealias Tests = `Object Code.Allocation Tests`
        let graph = Tests.graph([
            [.external("_swift_task_create")], [.function(0), .indirect], [.function(1)], [.external("_swift_once")], [.function(3)], [.function(4)],
        ])
        #expect(
            `Object Code`.Hop.verdicts(of: graph) == [
                .spawns([Tests.call(.external("_swift_task_create"))]), .spawns([Tests.call(.function(0))]), .spawns([Tests.call(.function(1))]),
                .unknown, .unknown, .unknown,
            ]
        )
    }
}
