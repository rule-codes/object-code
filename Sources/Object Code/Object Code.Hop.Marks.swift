extension `Object Code`.Hop {
    internal struct Marks: `Object Code`.Graph.Mark {
        let rawValue: UInt8
    }
}

extension `Object Code`.Hop.Marks {
    static let switches = Self(rawValue: 1 << 0)
    static let spawns = Self(rawValue: 1 << 1)
    static let unknown = Self(rawValue: 1 << 2)

    var ofSpawned: Self { [] }

    init(calling symbol: String) {
        self =
            switch `Object Code`.Hop.callee(symbol) {
            case .switches: .switches
            case .spawns: .spawns
            case .unknown: .unknown
            case .clean: []
            }
    }
}
