extension `Object Code` {
    @frozen public enum Allocation {}
}

extension `Object Code`.Allocation {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let functions = graph.functions
        var callers = [[Int]](repeating: [], count: functions.count)
        var allocates = [Bool](repeating: false, count: functions.count)
        var unknown = [Bool](repeating: false, count: functions.count)
        for (index, function) in functions.enumerated() {
            for call in function.calls {
                switch call.target {
                case .function(let callee):
                    callers[callee].append(index)

                case .external(let symbol):
                    switch callee(symbol) {
                    case .allocates: allocates[index] = true
                    case .unknown: unknown[index] = true
                    case .clean: break
                    }

                case .indirect:
                    unknown[index] = true
                }
            }
        }
        spread(&allocates, through: callers)
        spread(&unknown, through: callers)
        return functions.indices.map { index in
            if allocates[index] {
                return .allocates(
                    functions[index].calls.filter { call in
                        switch call.target {
                        case .function(let callee): allocates[callee]
                        case .external(let symbol): callee(symbol) == .allocates
                        case .indirect: false
                        }
                    }
                )
            }
            return unknown[index] ? .unknown : .clean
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
