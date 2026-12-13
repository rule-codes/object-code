extension `Object Code` {
    @frozen public struct Function: Sendable, Hashable {
        public let name: String
        public let object: String
        public let isExternal: Bool
        public let calls: [Call]

        public init(name: String, object: String, isExternal: Bool, calls: [Call]) {
            self.name = name
            self.object = object
            self.isExternal = isExternal
            self.calls = calls
        }
    }
}
