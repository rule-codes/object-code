extension Object.Code {
    /// Which functions can change executor or start a task.
    ///
    /// A function **switches** when one of its calls reaches `swift_task_switch`, the runtime's change of executor:
    /// a call to it, or to a function of the graph that switches. It **spawns** when it does not switch, but one of
    /// its calls reaches `swift_task_create` or the start of an `async let`. It is **unknown** when it does neither,
    /// but one of its calls reaches code the graph cannot see: a branch through a register, a protocol dispatch
    /// thunk, a standard library call that takes a closure, or a Swift function of a module outside the graph.
    /// Otherwise **no hop is found**. The verdict is an upper bound on what a run does: a switch to the executor a
    /// task is already on runs without a hop, and a call on a path that never runs is still a call.
    public enum Hop {}
}

extension Object.Code.Hop {
    /// The verdict of every function of `graph`, in the order of `graph.functions`.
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

    /// Whether `call` reaches what `marked` marks: a marked function of the graph, or an outside symbol of `kind`.
    private static func reaches(_ call: Object.Code.Call, _ kind: Callee, _ marked: [Bool]) -> Bool {
        switch call.target {
        case .function(let callee): marked[callee]
        case .external(let symbol): callee(symbol) == kind
        case .indirect: false
        }
    }

    /// Marks every caller, transitively, of a marked function.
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
