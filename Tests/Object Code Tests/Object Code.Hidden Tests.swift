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
        ("usleep", `Object Code`.Hidden.Act.sleep),
        ("_$sScTss5NeverORszABRs_rlE5sleep3for9tolerance5clocky8DurationQyd__YaKs5ClockRd__lFZ", .sleep),
        ("_$ss15ContinuousClockVABycfC", .clock),
        ("_$s10Foundation4DateVACycfC", .date),
        ("random", .random),
        ("_$sSi6random2inSiSnySiG_tFZ", .random),
        ("_$ss27SystemRandomNumberGeneratorV4nexts6UInt64VyF", .random),
        ("_$s10Foundation7ProcessC3runyyKF", .spawn),
        ("_connect", .connection),
        ("_listen", .listening),
        ("_waitpid", .signal),
    ])
    func `a symbol that reaches outside says what the call does`(symbol: String, expected: `Object Code`.Hidden.Act) {
        #expect(`Object Code`.Hidden.act(symbol) == expected)
    }

    @Test(arguments: [
        "_$sSa8shuffled5usingSayxGxz_tSGRzlF", "_$sScTss5NeverORszABRs_rlE5sleepyys6UInt64VYaFZTu", "_memcpy",
    ])
    func `a seeded draw, a function pointer and a plain function do nothing outside`(symbol: String) {
        #expect(`Object Code`.Hidden.act(symbol) == nil)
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

    @Test(
        arguments: [
            ("$ss9TaskLocalC3getxyF", .taskLocal),
            ("$ss9TaskLocalC12wrappedValuexvg", .taskLocal),
            ("$ss21withUnsafeCurrentTask4bodyxxSctSgKXE_tKlF", .taskLocal),
            ("$ss21withUnsafeCurrentTask4bodyxxSctSgYaKXE_tYaKlF", .taskLocal),
            ("$ss31withUnsafeCurrentTaskNonsending4bodyxxSctSgYaKYCXE_tYaKlF", .taskLocal),
            ("$sScTss5NeverORszABRs_rlE4nameSSSgvgZ", .taskLocal),
            ("$sScTss5NeverORszABRs_rlE15currentPriorityScPvgZ", .taskLocal),
            ("$sScTss5NeverORszABRs_rlE12basePriorityScPSgvgZ", .taskLocal),
            ("$sScTss5NeverORszABRs_rlE11isCancelledSbvgZ", .taskLocal),
            ("$sScTss5NeverORszABRs_rlE17checkCancellationyyKFZ", .taskLocal),
            ("$ss15ContinuousClockV3nowAB7InstantVvgZ", .clock),
            ("$ss15ContinuousClockV3nowAB7InstantVvg", .clock),
            ("$ss15ContinuousClockV7InstantV3nowADvgZ", .clock),
            ("$ss15ContinuousClockV5sleep5until9toleranceyAB7InstantV_s8DurationVSgtYaKF", .clock),
            ("$ss15SuspendingClockV3nowAB7InstantVvgZ", .clock),
            ("$ss15SuspendingClockV3nowAB7InstantVvg", .clock),
            ("$ss15SuspendingClockV7InstantV3nowADvgZ", .clock),
            ("$ss15SuspendingClockV5sleep5until9toleranceyAB7InstantV_s8DurationVSgtYaKF", .clock),
            ("$sScTss5NeverORszABRs_rlE5sleep11nanosecondsys6UInt64V_tYaKFZ", .clock),
            ("$sScTss5NeverORszABRs_rlE5sleepyys6UInt64VYaFZ", .clock),
            ("$ss27SystemRandomNumberGeneratorV4nexts6UInt64VyF", .random),
            ("$ss11CommandLineO9argumentsSaySSGvgZ", .environment),
            ("$ss11CommandLineO9argumentsSaySSGvsZ", .environment),
            ("$ss11CommandLineO9argumentsSaySSGvMZ", .environment),
            ("$ss11CommandLineO4argcs5Int32VvgZ", .environment),
            ("$ss11CommandLineO10unsafeArgvSpySpys4Int8VGSgGvgZ", .environment),
            ("$ss8readLine16strippingNewlineSSSgSb_tF", .environment),
        ] as [(String, `Object Code`.Hidden.Source)]
    )
    func `a standard library symbol that reads state is its source, on Linux and on Darwin`(
        symbol: String,
        source: `Object Code`.Hidden.Source
    ) {
        #expect(`Object Code`.Hidden.callee(symbol) == .source(source))
        #expect(`Object Code`.Hidden.callee("_" + symbol) == .source(source))
    }

    @Test(arguments: [
        "$ss15ContinuousClockV17minimumResolutions8DurationVvg",
        "$sScTss5NeverORszABRs_rlE5yieldyyYaFZ",
        "$sScTss5NeverORszABRs_rlE5sleep5until9tolerance5clocky7InstantQyd___8DurationQyd__Sgqd__tYaKs5ClockRd__lFZ",
    ])
    func `a standard library symbol that reads only what it is given is clean`(symbol: String) {
        #expect(`Object Code`.Hidden.callee(symbol) == .clean)
    }
}
