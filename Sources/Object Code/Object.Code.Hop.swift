extension Object.Code {
    @frozen public enum Hop {}
}

extension Object.Code.Hop {
    public static func verdicts(of graph: Object.Code.Graph) -> [Verdict] {
        let functions = graph.functions
        var callers = [[Int]](repeating: [], count: functions.count)
        var switches = [Bool](repeating: false, count: functions.count)
        var spawns = [Bool](repeating: false, count: functions.count)
        var unknown = [Bool](repeating: false, count: functions.count)
        for (index, function) in functions.enumerated() {
            for call in function.calls {
                switch call.target {
                case .function(let callee):
                    callers[callee].append(index)

                case .external(let symbol):
                    switch callee(symbol) {
                    case .switches: switches[index] = true
                    case .spawns: spawns[index] = true
                    case .unknown: unknown[index] = true
                    case .clean: break
                    }

                case .indirect:
                    unknown[index] = true
                }
            }
        }
        spread(&switches, through: callers)
        spread(&spawns, through: callers)
        spread(&unknown, through: callers)
        return functions.indices.map { index in
            let calls = functions[index].calls
            if switches[index] {
                return .switches(calls.filter { reaches($0, .switches, switches) })
            }
            if spawns[index] {
                return .spawns(calls.filter { reaches($0, .spawns, spawns) })
            }
            return unknown[index] ? .unknown : .clean
        }
    }

    private static func reaches(_ call: Object.Code.Call, _ kind: Callee, _ marked: [Bool]) -> Bool {
        switch call.target {
        case .function(let callee): marked[callee]
        case .external(let symbol): callee(symbol) == kind
        case .indirect: false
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
