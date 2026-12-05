extension Object.Code {
    /// Which functions can reach a call that allocates memory on the heap.
    ///
    /// A function **allocates** when one of its calls reaches an allocation: a call to an entry point that the table
    /// names as allocating, or to a function of the graph that allocates. It is **unknown** when it does not, but
    /// one of its calls reaches code the graph cannot see: a branch through a register, a protocol dispatch thunk, a
    /// function of a module outside the graph, or a C function the table does not name. Otherwise **no allocation
    /// call is found**. The verdict is an upper bound on the calls a run makes: a call on a path that never runs, or
    /// a growth that finds room, is still a call that can allocate.
    public enum Allocation {}
}

extension Object.Code.Allocation {
    /// The verdict of every function of `graph`, in the order of `graph.functions`.
    public static func verdicts(of graph: Object.Code.Graph) -> [Verdict] {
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
