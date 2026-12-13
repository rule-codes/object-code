import Object_Code
import Testing

enum `Object Code.Allocation.Callee Tests` {}

extension `Object Code.Allocation.Callee Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
    }
}

extension `Object Code.Allocation.Callee Tests`.Test.Unit {
    @Test(arguments: [
        ("_malloc", `Object Code`.Allocation.Callee.allocates),
        ("_swift_allocObject", .allocates),
        ("__Znwm", .allocates),
        ("_$sSa15reserveCapacityyySiF", .allocates),
        ("_$sSS6appendyySSF", .allocates),
        ("_$ss11_StringGutsV4growyySiF", .allocates),
        ("_$sSp8allocate8capacitySpyxGSi_tFZ", .allocates),
        ("_$sSp10deallocateyyF", .clean),
        ("_swift_retain", .clean),
        ("_memcpy", .clean),
        ("_sinf", .clean),
        ("_$ss6HasherV9_finalizeSiyF", .clean),
        ("_swift_once", .unknown),
        ("_$sSF8infinityxvgZTj", .unknown),
        ("_$sSTsE8contains5whereS2b7ElementQzKXE_tKF", .unknown),
        ("_$ss22KeyedEncodingContainerV6encode_6forKeyySi_xtKF", .unknown),
        ("_$s6Darwin5fcntlys5Int32VAD_ADtF", .unknown),
        ("_frobnicate", .unknown),
        ("malloc", .allocates),
    ])
    func `a symbol outside the graph is classified by its name`(symbol: String, expected: `Object Code`.Allocation.Callee) {
        #expect(`Object Code`.Allocation.callee(symbol) == expected)
    }
}
