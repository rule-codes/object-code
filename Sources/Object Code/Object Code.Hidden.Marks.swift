extension `Object Code`.Hidden {
    internal struct Marks: `Object Code`.Graph.Mark {
        let rawValue: UInt16
    }
}

extension `Object Code`.Hidden.Marks {
    static let unknown = Self(rawValue: 1 << 0)

    init(_ source: `Object Code`.Hidden.Source) {
        self =
            switch source {
            case .taskLocal: Self(rawValue: 1 << 1)
            case .global: Self(rawValue: 1 << 2)
            case .clock: Self(rawValue: 1 << 3)
            case .random: Self(rawValue: 1 << 4)
            case .environment: Self(rawValue: 1 << 5)
            case .files: Self(rawValue: 1 << 6)
            case .network: Self(rawValue: 1 << 7)
            case .processes: Self(rawValue: 1 << 8)
            }
    }

    init(of function: `Object Code`.Function) {
        self = function.references.contains { `Object Code`.Hidden.isStorage($0.symbol) } ? Self(.global) : []
        if case .source(let source) = `Object Code`.Hidden.callee(function.name) { formUnion(Self(source)) }
    }

    init(calling symbol: String) {
        self =
            switch `Object Code`.Hidden.callee(symbol) {
            case .source(let source): Self(source)
            case .unknown: .unknown
            case .clean: []
            }
    }

    var isHidden: Bool { !subtracting(.unknown).isEmpty }

    var sources: Set<`Object Code`.Hidden.Source> {
        Set(`Object Code`.Hidden.Source.allCases.lazy.filter { contains(Self($0)) })
    }
}
