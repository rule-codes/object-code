extension `Object Code` {
    @frozen public struct Call: Sendable, Hashable {
        public let target: Target
        public let address: UInt64
        public let line: Line?
        public let isSpawned: Bool
        public let isPassed: Bool

        public init(target: Target, address: UInt64, line: Line?, isSpawned: Bool = false, isPassed: Bool = false) {
            self.target = target
            self.address = address
            self.line = line
            self.isSpawned = isSpawned
            self.isPassed = isPassed
        }
    }
}
