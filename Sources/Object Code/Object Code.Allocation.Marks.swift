extension `Object Code`.Allocation {
    internal struct Marks: `Object Code`.Graph.Mark {
        let rawValue: UInt8
    }
}

extension `Object Code`.Allocation.Marks {
    static let allocates = Self(rawValue: 1 << 0)
    static let unknown = Self(rawValue: 1 << 1)

    init(calling symbol: String) {
        self =
            switch `Object Code`.Allocation.callee(symbol) {
            case .allocates: .allocates
            case .unknown: .unknown
            case .clean: []
            }
    }
}
