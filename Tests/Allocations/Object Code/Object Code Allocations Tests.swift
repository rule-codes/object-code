#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import Object_Code
    import Testing

    extension Allocations {
        static let function = `Object Code`.Function(
            name: "a",
            object: "a",
            isExternal: true,
            calls: [`Object Code`.Call(target: .indirect, address: 1, line: nil)]
        )

        static let graph = `Object Code`.Graph(functions: [function])

        @Test
        func `Object Code.Allocation.verdicts(of:) keeps callers, pending work and verdicts`() {
            Self.record("Object Code.Allocation.verdicts(of:)", expected: 3) {
                Benchmark.consume(`Object Code`.Allocation.verdicts(of: Self.graph))
            }
        }

        @Test
        func `Object Code.Hidden.verdicts(of:) keeps callers, sources, pending work and verdicts`() {
            Self.record("Object Code.Hidden.verdicts(of:)", expected: 4) {
                Benchmark.consume(`Object Code`.Hidden.verdicts(of: Self.graph))
            }
        }

        @Test
        func `Object Code.Hop.verdicts(of:) keeps callers, marks, pending work and verdicts`() {
            Self.record("Object Code.Hop.verdicts(of:)", expected: 4) {
                Benchmark.consume(`Object Code`.Hop.verdicts(of: Self.graph))
            }
        }

        @Test
        func `Object Code.Graph.init(reading:) reserves its units before it reads them`() {
            Self.record("Object Code.Graph.init(reading:)", expected: 1) {
                do throws(`Object Code`.Error) {
                    Benchmark.consume(try `Object Code`.Graph(reading: [(label: "a", bytes: [1, 2, 3])]))
                } catch {}
            }
        }
    }
#endif
