extension `Object Code` {
    @frozen public enum Hidden {}
}

extension `Object Code`.Hidden {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let functions = graph.functions
        var callers = [[Int]](repeating: [], count: functions.count)
        var sources = [Set<Source>](repeating: [], count: functions.count)
        var verdicts = [Verdict](repeating: .clean, count: functions.count)
        for (index, function) in functions.enumerated() {
            for call in function.calls {
                switch call.target {
                case .function(let callee):
                    callers[callee].append(index)

                case .external(let symbol):
                    switch callee(symbol) {
                    case .source(let source): sources[index].insert(source)
                    case .unknown: verdicts[index] = .unknown
                    case .clean: break
                    }

                case .indirect:
                    verdicts[index] = .unknown
                }
            }
            if function.references.contains(where: { isStorage($0.symbol) }) {
                sources[index].insert(.global)
            }
        }
        spread(&sources, through: callers)
        spread(&verdicts, through: callers)
        for index in functions.indices where !sources[index].isEmpty {
            let function = functions[index]
            verdicts[index] = .hidden(
                sources[index],
                calls: function.calls.filter { call in
                    switch call.target {
                    case .function(let callee): !sources[callee].isEmpty
                    case .external(let symbol): if case .source = callee(symbol) { true } else { false }
                    case .indirect: false
                    }
                },
                references: function.references.filter { isStorage($0.symbol) }
            )
        }
        return verdicts
    }

    private static func spread(_ sources: inout [Set<Source>], through callers: [[Int]]) {
        var pending = sources.indices.filter { !sources[$0].isEmpty }
        while let function = pending.popLast() {
            let carried = sources[function]
            for caller in callers[function] where !sources[caller].isSuperset(of: carried) {
                sources[caller].formUnion(carried)
                pending.append(caller)
            }
        }
    }

    private static func spread(_ verdicts: inout [Verdict], through callers: [[Int]]) {
        var pending = verdicts.indices.filter { verdicts[$0] == .unknown }
        while let function = pending.popLast() {
            for caller in callers[function] where verdicts[caller] != .unknown {
                verdicts[caller] = .unknown
                pending.append(caller)
            }
        }
    }
}
