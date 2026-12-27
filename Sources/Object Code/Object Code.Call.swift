extension `Object Code` {
    @frozen public struct Call: Sendable, Hashable {
        public let target: Target
        public let address: UInt64
        public let line: Line?
        public let isSpawned: Bool

        public init(target: Target, address: UInt64, line: Line?, isSpawned: Bool = false) {
            self.target = target
            self.address = address
            self.line = line
            self.isSpawned = isSpawned
        }
    }
}
