extension `Object Code` {
    public enum Allocation {}
}

extension `Object Code`.Allocation {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let marking = `Object Code`.Graph.Marking<Marks>(graph)
        return zip(graph.functions.lazy.map({ $0.calls }), marking.marks).map { calls, mark in
            if mark.contains(.allocates) {
                return .allocates(calls.filter { marking.mark(of: $0).contains(.allocates) })
            }
            return mark.contains(.unknown) ? .unknown : .clean
        }
    }
}
