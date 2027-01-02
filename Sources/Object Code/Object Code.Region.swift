extension `Object Code` {
    internal struct Region: Sendable {
        let kind: Kind
        private let hashed: Int

        init(_ kind: Kind) {
            self.kind = kind
            hashed = kind.hashValue
        }
    }
}

extension `Object Code`.Region: Hashable {
    static func == (left: Self, right: Self) -> Bool { left.hashed == right.hashed && left.kind == right.kind }

    func hash(into hasher: inout Hasher) { hasher.combine(hashed) }
}

extension `Object Code`.Region {
    static let frame = Self(.frame)
    static let emptyArray = Self(.symbol("_swiftEmptyArrayStorage"))

    static func entry(_ location: `Object Code`.Location) -> Self { Self(.entry(location)) }
    static func allocation(_ site: UInt64, from caller: UInt64? = nil) -> Self { Self(.allocation(site, from: caller)) }
    static func section(_ image: Int, at start: UInt64?) -> Self { Self(.section(image, at: start)) }
    static func code(_ image: Int, at start: UInt64?) -> Self { Self(.code(image, at: start)) }
    static func symbol(_ name: String) -> Self { Self(.symbol(name)) }

    var isAllocation: Bool { if case .allocation = kind { true } else { false } }

    var isOwn: Bool { self == .frame || self == .emptyArray || isAllocation }

    var isWritable: Bool { if case .code = kind { false } else { self != .emptyArray } }

    var isContext: Bool { self == Self.entry(.general(14)) || self == Self.entry(.general(22)) }

    var isStack: Bool { self == .frame || isContext }

    var isGiven: Bool {
        switch kind {
        case .entry, .loaded: true
        default: false
        }
    }

    var isLoaded: Bool { if case .loaded = kind { true } else { false } }

    var isGlobal: Bool {
        switch kind {
        case .section, .code, .symbol: true
        default: false
        }
    }

    var isDeepest: Bool { kind.depth == 2 }

    func loaded(at offset: Int64) -> Self { isDeepest ? self : Self(.loaded(self, offset)) }
}
