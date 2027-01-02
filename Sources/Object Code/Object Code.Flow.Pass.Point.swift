extension `Object Code`.Flow.Pass {
    internal struct Point: Hashable {
        let address: UInt64
        let isThrown: Bool
    }
}

extension `Object Code`.Flow.Pass.Point: Comparable {
    static func < (left: Self, right: Self) -> Bool {
        (left.address, left.isThrown ? 1 : 0) < (right.address, right.isThrown ? 1 : 0)
    }
}
