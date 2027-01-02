extension `Object Code` {
    public enum Hop {}
}

extension `Object Code`.Hop {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let marking = `Object Code`.Graph.Marking<Marks>(graph)
        return zip(graph.functions.lazy.map({ $0.calls }), marking.marks).map { calls, mark in
            if mark.contains(.switches) {
                return .switches(calls.filter { marking.mark(of: $0).contains(.switches) })
            }
            if mark.contains(.spawns) {
                return .spawns(calls.filter { marking.mark(of: $0).contains(.spawns) })
            }
            return mark.contains(.unknown) ? .unknown : .clean
        }
    }
}
