extension `Object Code` {
    @frozen public enum Hop {}
}

extension `Object Code`.Hop {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let functions = graph.functions
        var callers = [[Int]](repeating: [], count: functions.count)
        var marks = [Marks](repeating: [], count: functions.count)
        for (index, function) in functions.enumerated() {
            for call in function.calls {
                switch call.target {
                case .function(let callee):
                    callers[callee].append(index)

                case .external(let symbol):
                    switch callee(symbol) {
                    case .switches: marks[index].insert(.switches)
                    case .spawns: marks[index].insert(.spawns)
                    case .unknown: marks[index].insert(.unknown)
                    case .clean: break
                    }

                case .indirect:
                    marks[index].insert(.unknown)
                }
            }
        }
        spread(&marks, through: callers)
        return functions.indices.map { index in
            let calls = functions[index].calls
            if marks[index].contains(.switches) {
                return .switches(calls.filter { reaches($0, .switches, marks) })
            }
            if marks[index].contains(.spawns) {
                return .spawns(calls.filter { reaches($0, .spawns, marks) })
            }
            return marks[index].contains(.unknown) ? .unknown : .clean
        }
    }

    private static func reaches(_ call: `Object Code`.Call, _ kind: Callee, _ marks: [Marks]) -> Bool {
        switch call.target {
        case .function(let callee): marks[callee].contains(kind == .switches ? .switches : .spawns)
        case .external(let symbol): callee(symbol) == kind
        case .indirect: false
        }
    }

    private static func spread(_ marks: inout [Marks], through callers: [[Int]]) {
        var pending = marks.indices.filter { !marks[$0].isEmpty }
        while let function = pending.popLast() {
            let carried = marks[function]
            for caller in callers[function] where !marks[caller].isSuperset(of: carried) {
                marks[caller].formUnion(carried)
                pending.append(caller)
            }
        }
    }
}

extension `Object Code`.Hop {
    fileprivate struct Marks: OptionSet {
        let rawValue: UInt8
    }
}

extension `Object Code`.Hop.Marks {
    static let switches = Self(rawValue: 1 << 0)
    static let spawns = Self(rawValue: 1 << 1)
    static let unknown = Self(rawValue: 1 << 2)
}
