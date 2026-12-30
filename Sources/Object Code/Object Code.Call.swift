import Product_Macro

extension `Object Code` {
    @Memberwise
    @frozen public struct Call: Sendable, Hashable {
        public let target: Target
        public let address: UInt64
        public let line: Line?
        @Default(false)
        public let isSpawned: Bool
        @Default(false)
        public let isPassed: Bool
    }
}
