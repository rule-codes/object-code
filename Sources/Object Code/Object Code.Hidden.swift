extension `Object Code` {
    public enum Hidden {}
}

extension `Object Code`.Hidden {
    public static func verdicts(of graph: `Object Code`.Graph) -> [Verdict] {
        let marking = `Object Code`.Graph.Marking<Marks>(graph)
        return zip(graph.functions, marking.marks).map { function, mark in
            if mark.isHidden {
                return .hidden(
                    mark.sources,
                    calls: function.calls.filter { marking.mark(of: $0).isHidden },
                    references: function.references.filter { isStorage($0.symbol) }
                )
            }
            return mark.contains(.unknown) ? .unknown : .clean
        }
    }
}
