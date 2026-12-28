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
        passed = []
        inherited = []
        inherited = functions.enumerated().map { caller, function in
            var mark = Held(of: function)
            for call in function.calls where !call.isPassed {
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
        passed = functions.map { function in
            var held: Held = []
            for call in function.calls where call.isPassed {
                held.formUnion(mark(of: call))
            }
            return held
        }
    }

    func mark(of call: `Object Code`.Call) -> Held {
        let held: Held =
            switch call.target {
            case .function(let callee): callee >= 0 && callee < inherited.count ? inherited[callee] : .unknown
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
