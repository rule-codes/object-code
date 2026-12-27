import Standard_Library_Extensions

extension `Object Code`.Graph {
    internal struct Marking<Held: Mark> {
        private(set) var marks: [Held]
    }
}

extension `Object Code`.Graph.Marking {
    init(_ graph: `Object Code`.Graph) {
        let functions = graph.functions
        var callers = [[(index: Int, isSpawned: Bool)]](repeating: [], count: functions.count)
        marks = functions.indices.map { caller in
            var mark = Held(of: functions[caller])
            for call in functions[caller].calls {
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
    }

    func mark(of call: `Object Code`.Call) -> Held {
        let held: Held =
            switch call.target {
            case .function(let callee): marks.element(at: callee) ?? .unknown
            case .external(let symbol): Held(calling: symbol)
            case .indirect: .unknown
            }
        return call.isSpawned ? held.ofSpawned : held
    }

    private mutating func spread(through callers: [[(index: Int, isSpawned: Bool)]]) {
        var pending: [Int] = []
        for (function, mark) in marks.enumerated() where !mark.isEmpty && !callers[function].isEmpty {
            pending.append(function)
        }
        while let function = pending.popLast() {
            let held = marks[function]
            for caller in callers[function] {
                let carried = caller.isSpawned ? held.ofSpawned : held
                guard !marks[caller.index].isSuperset(of: carried) else { continue }
                marks[caller.index].formUnion(carried)
                pending.append(caller.index)
            }
        }
    }
}
