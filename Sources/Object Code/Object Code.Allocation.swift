extension `Object Code` {
    @frozen public enum Allocation {}
}

extension `Object Code`.Allocation {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let functions = graph.functions
        var callers = [[Int]](repeating: [], count: functions.count)
        var verdicts = [Verdict](repeating: .clean, count: functions.count)
        for (index, function) in functions.enumerated() {
            for call in function.calls {
                switch call.target {
                case .function(let callee):
                    callers[callee].append(index)

                case .external(let symbol):
                    switch callee(symbol) {
                    case .allocates: verdicts[index] = .allocates([])
                    case .unknown where !verdicts[index].allocates: verdicts[index] = .unknown
                    case .unknown, .clean: break
                    }

                case .indirect where !verdicts[index].allocates:
                    verdicts[index] = .unknown

                case .indirect:
                    break
                }
            }
        }
        spread(.allocates([]), over: &verdicts, through: callers)
        spread(.unknown, over: &verdicts, through: callers)
        for index in functions.indices where verdicts[index].allocates {
            verdicts[index] = .allocates(
                functions[index].calls.filter { call in
                    switch call.target {
                    case .function(let callee): verdicts[callee].allocates
                    case .external(let symbol): callee(symbol) == .allocates
                    case .indirect: false
                    }
                }
            )
        }
        return verdicts
    }

    private static func spread(_ verdict: Verdict, over verdicts: inout [Verdict], through callers: [[Int]]) {
        var pending = verdicts.indices.filter { verdicts[$0] == verdict }
        while let function = pending.popLast() {
            for caller in callers[function] where verdicts[caller] != verdict && !verdicts[caller].allocates {
                verdicts[caller] = verdict
                pending.append(caller)
            }
        }
    }
}

extension `Object Code`.Allocation.Verdict {
    fileprivate var allocates: Bool {
        if case .allocates = self { true } else { false }
    }
}
