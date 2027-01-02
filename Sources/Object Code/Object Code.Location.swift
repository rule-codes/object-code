extension `Object Code` {
    internal struct Location: Sendable, Hashable {
        let index: Int

        private init(index: Int) {
            self.index = index
        }
    }
}

extension `Object Code`.Location {
    static let flags = Self(index: 96)
    static let zero = Self(index: 97)
    static let scratch = Self(index: 98)
    static let other = Self(index: 99)
    static let left = Self(index: 100)
    static let right = Self(index: 101)
    static let all = (0..<110).map(Self.init(index:))

    var isGeneral: Bool { index < 32 }

    static func general(_ register: Int) -> Self { Self(index: register & 31) }
    static func low(_ register: Int) -> Self { Self(index: 32 &+ (register & 31)) }
    static func high(_ register: Int) -> Self { Self(index: 64 &+ (register & 31)) }
    static func mask(_ register: Int) -> Self { Self(index: 102 &+ (register & 7)) }
}
