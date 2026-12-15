extension `Object Code` {
    @frozen public enum Hidden {}
}

extension `Object Code`.Hidden {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let functions = graph.functions
        var callers = [[Int]](repeating: [], count: functions.count)
        var sources = [Set<Source>](repeating: [], count: functions.count)
        var unknown = [Bool](repeating: false, count: functions.count)
        for (index, function) in functions.enumerated() {
            for call in function.calls {
                switch call.target {
                case .function(let callee):
                    callers[callee].append(index)

                case .external(let symbol):
                    switch callee(symbol) {
                    case .source(let source): sources[index].insert(source)
                    case .unknown: unknown[index] = true
                    case .clean: break
                    }

                case .indirect:
                    unknown[index] = true
                }
            }
            if function.references.contains(where: { isStorage($0.symbol) }) {
                sources[index].insert(.global)
            }
        }
        spread(&sources, through: callers)
        spread(&unknown, through: callers)
        return functions.indices.map { index in
            guard !sources[index].isEmpty else { return unknown[index] ? .unknown : .clean }
            let function = functions[index]
            return .hidden(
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

    private static func spread(_ marked: inout [Bool], through callers: [[Int]]) {
        var pending = marked.indices.filter { marked[$0] }
        while let function = pending.popLast() {
            for caller in callers[function] where !marked[caller] {
                marked[caller] = true
                pending.append(caller)
            }
        }
    }
}
