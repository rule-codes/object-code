extension `Object Code`.Secret {
    @frozen public struct Finding: Sendable, Hashable {
        public let kind: Kind
        public let function: String
        public let address: UInt64
        public let line: `Object Code`.Line?

        public init(kind: Kind, function: String, address: UInt64, line: `Object Code`.Line?) {
            self.kind = kind
            self.function = function
            self.address = address
            self.line = line
        }
    }
}
