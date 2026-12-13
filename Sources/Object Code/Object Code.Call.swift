extension `Object Code` {
    @frozen public struct Call: Sendable, Hashable {
        public let target: Target
        public let address: UInt64
        public let line: Line?

        public init(target: Target, address: UInt64, line: Line?) {
            self.target = target
            self.address = address
            self.line = line
        }
    }
}
