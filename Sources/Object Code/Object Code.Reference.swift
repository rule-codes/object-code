extension `Object Code` {
    @frozen public struct Reference: Sendable, Hashable {
        public let symbol: String
        public let address: UInt64
        public let line: Line?

        public init(symbol: String, address: UInt64, line: Line?) {
            self.symbol = symbol
            self.address = address
            self.line = line
        }
    }
}
