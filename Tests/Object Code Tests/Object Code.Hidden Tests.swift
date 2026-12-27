import Object_Code
import Testing

enum `Object Code.Hidden Tests` {}

extension `Object Code.Hidden Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
    }
}

extension `Object Code.Hidden Tests`.Test.Unit {
    @Test(arguments: [
        ("_swift_task_localValueGet", `Object Code`.Hidden.Callee.source(.taskLocal)),
        ("_swift_once", .source(.global)),
        ("_clock_gettime", .source(.clock)),
        ("_swift_stdlib_random", .source(.random)),
        ("_getenv", .source(.environment)),
        ("_open", .source(.files)),
        ("_connect", .source(.network)),
        ("_posix_spawn", .source(.processes)),
        ("_$s10Foundation4DateVACycfC", .source(.clock)),
        ("_read", .clean),
        ("_swift_retain", .clean),
        ("_$sSa6appendyyxnF", .clean),
        ("_$sSF8infinityxvgZTj", .unknown),
        ("_swift_getAtKeyPath", .unknown),
        ("_$s6Darwin5fcntlys5Int32VAD_ADtF", .unknown),
    ])
    func `a symbol outside the graph is classified by its name`(symbol: String, expected: `Object Code`.Hidden.Callee) {
        #expect(`Object Code`.Hidden.callee(symbol) == expected)
    }

    @Test(arguments: [
        ("_$s6Module7counterSivp", true),
        ("_$s6Module5StoreV6sharedACvpZ", true),
        ("_$s6Module7counterSivau", false),
        ("_$s6Module7counter_Wz", false),
        ("__swift_stdlib_Hashing_parameters", false),
    ])
    func `a reference reads global state only when it names Swift variable storage`(symbol: String, expected: Bool) {
        #expect(`Object Code`.Hidden.isStorage(symbol) == expected)
    }

    @Test
    func `a source spreads to callers, with the calls that reach it`() {
        func call(_ target: `Object Code`.Call.Target, at address: UInt64) -> `Object Code`.Call {
            `Object Code`.Call(target: target, address: address, line: nil)
        }
        let local = call(.external("_swift_task_localValueGet"), at: 1)
        let clock = call(.external("_clock_gettime"), at: 2)
        let toReader = call(.function(0), at: 3)
        let toStorage = call(.function(5), at: 6)
        let storage = `Object Code`.Reference(symbol: "_$s6Module7counterSivp", address: 7, line: nil)
        let graph = `Object Code`.Graph(functions: [
            `Object Code`.Function(name: "reader", object: "a.o", isExternal: false, calls: [local]),
            `Object Code`.Function(name: "caller", object: "a.o", isExternal: false, calls: [clock, toReader]),
            `Object Code`.Function(name: "opaque", object: "a.o", isExternal: false, calls: [call(.indirect, at: 4)]),
            `Object Code`.Function(name: "plain", object: "a.o", isExternal: false, calls: [call(.external("_memcpy"), at: 5)]),
            `Object Code`.Function(name: "counter", object: "a.o", isExternal: false, calls: [toStorage]),
            `Object Code`.Function(name: "global", object: "a.o", isExternal: false, calls: [], references: [storage]),
        ])
        #expect(
            `Object Code`.Hidden.verdicts(of: graph) == [
                .hidden([.taskLocal], calls: [local], references: []),
                .hidden([.taskLocal, .clock], calls: [clock, toReader], references: []),
                .unknown,
                .clean,
                .hidden([.global], calls: [toStorage], references: []),
                .hidden([.global], calls: [], references: [storage]),
            ]
        )
    }

    @Test
    func `the unknown spreads through every caller, and a source outranks it`() {
        typealias Tests = `Object Code.Allocation Tests`
        let graph = Tests.graph([
            [.external("_swift_getAtKeyPath")], [.function(0)], [.function(1)], [.external("_getenv"), .indirect], [.function(3), .function(2)],
            [.function(4)],
        ])
        #expect(
            `Object Code`.Hidden.verdicts(of: graph) == [
                .unknown, .unknown, .unknown, .hidden([.environment], calls: [Tests.call(.external("_getenv"))], references: []),
                .hidden([.environment], calls: [Tests.call(.function(3))], references: []),
                .hidden([.environment], calls: [Tests.call(.function(4))], references: []),
            ]
        )
    }

    @Test(arguments: [
        ("_swift_task_localValueGet", `Object Code`.Hidden.Source.taskLocal), ("_swift_once", .global), ("_clock_gettime", .clock),
        ("_getentropy", .random), ("_getenv", .environment), ("_open", .files), ("_connect", .network), ("_posix_spawn", .processes),
    ])
    func `a verdict names the source that the call reads`(symbol: String, source: `Object Code`.Hidden.Source) {
        typealias Tests = `Object Code.Allocation Tests`
        let verdicts = `Object Code`.Hidden.verdicts(of: Tests.graph([[.external(symbol)]]))
        #expect(verdicts == [.hidden([source], calls: [Tests.call(.external(symbol))], references: [])])
    }
}
