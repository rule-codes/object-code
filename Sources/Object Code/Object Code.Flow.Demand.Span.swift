extension `Object Code`.Flow.Demand {
    internal struct Span: Hashable {
        let from: Int64
        let until: Int64
    }
}

extension `Object Code`.Flow.Demand.Span {
    var width: Int64 { until &- from }
}
