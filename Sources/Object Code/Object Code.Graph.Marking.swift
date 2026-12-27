import Standard_Library_Extensions

extension `Object Code`.Graph {
    internal struct Marking<Held: Mark> {
        private var inherited: [Held]
        private var passed: [Held]
    }
}

extension `Object Code`.Graph.Marking {
    init(_ graph: `Object Code`.Graph) {
        let functions = graph.functions
        var callers = [[(index: Int, isSpawned: Bool)]](repeating: [], count: functions.count)
        passed = [Held](repeating: [], count: functions.count)
        inherited = []
        inherited = functions.indices.map { caller in
            var mark = Held(of: functions[caller])
            for call in functions[caller].calls where !call.isPassed {
                switch call.target {
                case .function(let callee):
                    if callee >= 0, callee < callers.count { callers[callee].append((caller, call.isSpawned)) } else { mark.formUnion(.unknown) }

                case .external(let symbol): mark.formUnion(Held(calling: symbol))
                case .indirect: mark.formUnion(.unknown)
                }
            }
            return mark
        }
        spread(through: callers)
        for (caller, function) in functions.enumerated() {
            for call in function.calls where call.isPassed {
                passed[caller].formUnion(mark(of: call))
            }
        }
    }

    func mark(of call: `Object Code`.Call) -> Held {
        let held: Held =
            switch call.target {
            case .function(let callee): inherited.element(at: callee) ?? .unknown
            case .external(let symbol): Held(calling: symbol)
            case .indirect: .unknown
            }
        return call.isSpawned ? held.ofSpawned : held
    }

    private mutating func spread(through callers: [[(index: Int, isSpawned: Bool)]]) {
        var pending: [Int] = []
        for (function, mark) in inherited.enumerated() where !mark.isEmpty && !callers[function].isEmpty {
            pending.append(function)
        }
        while let function = pending.popLast() {
            let held = inherited[function]
            for caller in callers[function] {
                let carried = caller.isSpawned ? held.ofSpawned : held
                guard !inherited[caller.index].isSuperset(of: carried) else { continue }
                inherited[caller.index].formUnion(carried)
                pending.append(caller.index)
            }
        }
    }
}

extension `Object Code`.Graph.Marking {
    var marks: [Held] { zip(inherited, passed).map { $0.union($1) } }
}
