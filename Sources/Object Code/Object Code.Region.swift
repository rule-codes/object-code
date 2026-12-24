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

    static func entry(_ register: Int) -> Self { Self(.entry(register)) }
    static func allocation(_ path: [UInt64]) -> Self { Self(.allocation(path)) }
    static func section(_ image: Int, _ section: Int) -> Self { Self(.section(image, section)) }
    static func symbol(_ name: String) -> Self { Self(.symbol(name)) }

    var isAllocation: Bool { if case .allocation = kind { true } else { false } }

    var isOwn: Bool { self == .frame || self == .emptyArray || isAllocation }

    var isGiven: Bool {
        switch kind {
        case .entry, .loaded: true
        default: false
        }
    }

    var isLoaded: Bool { if case .loaded = kind { true } else { false } }

    var isGlobal: Bool {
        switch kind {
        case .section, .symbol: true
        default: false
        }
    }

    func loaded(at offset: Int64) -> Self { kind.depth >= 2 ? self : Self(.loaded(self, offset)) }

    func called(from address: UInt64) -> Self {
        guard case .allocation(let path) = kind, let site = path.last else { return self }
        return .allocation([address, site])
    }
}
