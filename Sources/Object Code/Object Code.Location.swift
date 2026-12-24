extension `Object Code` {
    internal struct Location: Hashable {
        let index: Int
    }
}

extension `Object Code`.Location {
    static let flags = Self(index: 96)
    static let zero = Self(index: 97)
    static let scratch = Self(index: 98)
    static let other = Self(index: 99)
    static let left = Self(index: 100)
    static let right = Self(index: 101)
    static let count = 102

    static func general(_ index: Int) -> Self { Self(index: index) }
    static func low(_ index: Int) -> Self { Self(index: 32 + index) }
    static func high(_ index: Int) -> Self { Self(index: 64 + index) }
}
